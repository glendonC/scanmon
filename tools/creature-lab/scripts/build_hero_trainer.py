#!/usr/bin/env python3
"""
Scanmon Hero Trainer Avatar - Bespoke Stylized Blender 5.2.3 LTS Sculptor & QA Harness
=======================================================================================
Builds the Playable Custom Human Hero Trainer Avatar (`hero_trainer.glb`):
  - Exact height: 1.720 m, feet cleanly grounded at y = 0.000 m (±5 mm in glTF Y-up)
  - Orientation: Blender (+X left, -Y forward, +Z up) -> glTF (+X left, +Y up, +Z forward)
  - Total exported triangle budget: <= 7,000 tris across ALL modular submeshes, < 2.0 MB GLB
  - ZERO raw unshaped primitives: sculpted stylized anime/editorial human head with expressive
    contoured cornea eyes + catchlights, sculpted brow/nose/lips/jaw/ears, smooth rounded
    athletic shoulders & sculpted hands, tapered urban trousers, chunky street sneakers, and
    iconic crossbody Leica M-style optical scanner (`Mesh_Scanner_Body`, `Mesh_Scanner_Lens`,
    `Mesh_Scanner_Strap`) hugging the torso cleanly
  - 5 modular Hair/Headgear submeshes skinned to `Head`:
      Hair_Beanie, Hair_Cap, Hair_Bob, Hair_Waves, Hair_Ponytail
  - 5 modular Jacket/Outfit silhouettes skinned smoothly to torso/arms:
      Outfit_Parka, Outfit_Bomber, Outfit_Trench, Outfit_TechVest, Outfit_Varsity
  - Clean distinct material names for Godot runtime `StandardMaterial3D` tinting:
      Mat_Trainer_Skin, Mat_Trainer_Hair, Mat_Trainer_Jacket_Primary, Mat_Trainer_Jacket_Accent,
      Mat_Trainer_Pants, Mat_Trainer_Shoes, Mat_Trainer_ShoeSole, Mat_Trainer_Eyes,
      Mat_Scanner_Body, Mat_Scanner_Accent, Mat_Scanner_Lens, Mat_Scanner_Amber
  - 22-bone humanoid skeleton (`Root`..`Hand_R_Socket`, `Scanner_Root`) with 7 real NLA clips:
      Idle, Walk, Sprint, Toss_Deploy, Command_Point, Camera_Aim, Cheer
  - Renders 1024x1024 2x2 EEVEE turnaround (`trainer_turnaround.png`: 3/4 Front, Profile, Back,
    Close-up of Head + Leica Scanner with `Hair_Waves` + `Outfit_Parka` visible)
  - True round-trip re-import QA verification (`trainer_qa_report.json`) + byte-identical copy
    to `client/godot-app/assets/creatures/trainer/hero_trainer.glb`.

Usage:
  /opt/homebrew/bin/blender --background --python-exit-code 1 \
      --python tools/creature-lab/scripts/build_hero_trainer.py
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import shutil
import struct
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree


# ---------------------------------------------------------------------------
# Contracts & Required Asset Manifest
# ---------------------------------------------------------------------------

REPO_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_OUT_DIR = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "trainer"
DEFAULT_GODOT_GLB = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "trainer" / "hero_trainer.glb"

REQUIRED_BONES: Tuple[str, ...] = (
    "Root",
    "Pelvis",
    "Spine",
    "Chest",
    "Neck",
    "Head",
    "Shoulder_L",
    "Shoulder_R",
    "UpperArm_L",
    "UpperArm_R",
    "LowerArm_L",
    "LowerArm_R",
    "Hand_L",
    "Hand_R",
    "UpperLeg_L",
    "UpperLeg_R",
    "LowerLeg_L",
    "LowerLeg_R",
    "Foot_L",
    "Foot_R",
    "Scanner_Root",
    "Hand_R_Socket",
)

REQUIRED_ANIMATIONS: Tuple[str, ...] = (
    "Idle",
    "Walk",
    "Sprint",
    "Toss_Deploy",
    "Command_Point",
    "Camera_Aim",
    "Cheer",
)

REQUIRED_HAIR_MESHES: Tuple[str, ...] = (
    "Hair_Beanie",
    "Hair_Cap",
    "Hair_Bob",
    "Hair_Waves",
    "Hair_Ponytail",
)

REQUIRED_OUTFIT_MESHES: Tuple[str, ...] = (
    "Outfit_Parka",
    "Outfit_Bomber",
    "Outfit_Trench",
    "Outfit_TechVest",
    "Outfit_Varsity",
)

REQUIRED_SCANNER_MESHES: Tuple[str, ...] = (
    "Mesh_Scanner_Body",
    "Mesh_Scanner_Lens",
    "Mesh_Scanner_Strap",
)

REQUIRED_MATERIALS: Tuple[str, ...] = (
    "Mat_Trainer_Skin",
    "Mat_Trainer_Hair",
    "Mat_Trainer_Jacket_Primary",
    "Mat_Trainer_Jacket_Accent",
    "Mat_Trainer_Pants",
    "Mat_Trainer_Shoes",
    "Mat_Trainer_Eyes",
    "Mat_Scanner_Body",
    "Mat_Scanner_Accent",
    "Mat_Scanner_Lens",
)

MAX_TOTAL_TRIS = 7000
MAX_GLB_BYTES = 2 * 1024 * 1024  # 2.0 MB
TARGET_HEIGHT_M = 1.720
MIN_HEIGHT_M = 1.650
MAX_HEIGHT_M = 1.800
GROUND_TOL_M = 0.005

# Canonical Scanner Rest Transform (Blender coords: +X left, -Y forward, +Z up)
# Rests snugly against right-front lower chest/jacket with natural crossbody drape!
SCANNER_POS = Vector((-0.098, -0.154, 1.072))
SCANNER_ROT_DEG = (-4.0, -11.0, 18.0)


# ---------------------------------------------------------------------------
# Math & Color Utilities
# ---------------------------------------------------------------------------

def clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if abs(edge1 - edge0) < 1e-9:
        return 0.0
    t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def srgb_ch_to_linear(c: float) -> float:
    c = clamp(c, 0.0, 1.0)
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def srgb_to_linear(rgb: Tuple[float, float, float]) -> Tuple[float, float, float]:
    return (srgb_ch_to_linear(rgb[0]), srgb_ch_to_linear(rgb[1]), srgb_ch_to_linear(rgb[2]))


def seg_dist_t(p: Vector, a: Vector, b: Vector) -> Tuple[float, float]:
    ab = b - a
    lsq = ab.length_squared
    if lsq < 1e-12:
        return (p - a).length, 0.0
    t = clamp((p - a).dot(ab) / lsq, 0.0, 1.0)
    proj = a + ab * t
    return (p - proj).length, t


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def sample_catmull_rom(ctrl_pts: Sequence[Vector], samples_per_seg: int = 2) -> List[Vector]:
    """Smooth Catmull-Rom curve subdivision for natural straps & hair locks."""
    pts = list(ctrl_pts)
    if len(pts) < 3 or samples_per_seg <= 1:
        return pts
    out: List[Vector] = []
    n = len(pts)
    for i in range(n - 1):
        p0 = pts[max(0, i - 1)]
        p1 = pts[i]
        p2 = pts[i + 1]
        p3 = pts[min(n - 1, i + 2)]
        for s in range(samples_per_seg):
            t = s / samples_per_seg
            t2 = t * t
            t3 = t2 * t
            v = 0.5 * (
                (2.0 * p1)
                + (-p0 + p2) * t
                + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
            )
            out.append(v)
    out.append(pts[-1])
    return out


# ---------------------------------------------------------------------------
# Stylized Eye Texture & Rich Editorial Runtime-Tintable Materials
# ---------------------------------------------------------------------------

def create_trainer_eye_image(name: str = "Tex_Trainer_Eyes", size: int = 256) -> bpy.types.Image:
    """
    Packed 256x256 expressive stylized anime/editorial human eye texture:
    - Clean warm-white sclera with soft upper-lid shadow & bold crisp dark lash line
    - Deep rich espresso-amber iris with golden-warm lower crescent glow & crisp limbal ring
    - Deep pupil + bold dual crisp white catchlights for lively hero personality!
    """
    img = bpy.data.images.new(name=name, width=size, height=size, alpha=True)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    u = (xx + 0.5) / size
    v = (yy + 0.5) / size

    r = np.full((size, size), 0.97, dtype=np.float32)
    g = np.full((size, size), 0.96, dtype=np.float32)
    b = np.full((size, size), 0.95, dtype=np.float32)
    a = np.ones((size, size), dtype=np.float32)

    iris_inner = (0.52, 0.28, 0.12)   # luminous golden-chestnut inner glow (polish)
    iris_outer = (0.10, 0.055, 0.042) # rich deep espresso outer rim

    for cx, cy in ((0.25, 0.54), (0.75, 0.54)):
        dx = (u - cx) / 0.185
        dy = (v - cy) / 0.195
        dist = np.sqrt(dx * dx + dy * dy)
        ang = np.arctan2(dy, dx)

        # Soft upper-eyelid shadow across upper sclera
        lid_shade = np.clip((dy - 0.25) / 0.55, 0.0, 1.0)
        in_eye = dist < 1.28
        r = np.where(in_eye, r * (1.0 - 0.26 * lid_shade), r)
        g = np.where(in_eye, g * (1.0 - 0.24 * lid_shade), g)
        b = np.where(in_eye, b * (1.0 - 0.18 * lid_shade), b)

        # Bold crisp dark upper lash edge
        lash_arc = np.clip((dy - 0.68) / 0.14, 0.0, 1.0) * np.clip((1.16 - np.abs(dx)) / 0.24, 0.0, 1.0)
        r = r * (1.0 - lash_arc) + 0.035 * lash_arc
        g = g * (1.0 - lash_arc) + 0.028 * lash_arc
        b = b * (1.0 - lash_arc) + 0.032 * lash_arc

        # Lively expressive slightly tall anime/editorial iris
        iris_d = np.sqrt((dx / 0.78) ** 2 + ((dy + 0.02) / 0.84) ** 2)
        iris_mask = np.clip((1.0 - iris_d) / 0.05, 0.0, 1.0)
        t_rad = np.clip(iris_d, 0.0, 1.0)

        fibers = 0.055 * np.sin(ang * 14.0) * (1.0 - t_rad * 0.6)
        lower_glow = np.clip((-dy + 0.18) / 0.72, 0.0, 1.0) * (1.0 - t_rad * 0.42)

        ir_r = iris_inner[0] * (1.0 - t_rad) + iris_outer[0] * t_rad + 0.34 * lower_glow + fibers
        ir_g = iris_inner[1] * (1.0 - t_rad) + iris_outer[1] * t_rad + 0.21 * lower_glow + fibers * 0.7
        ir_b = iris_inner[2] * (1.0 - t_rad) + iris_outer[2] * t_rad + 0.08 * lower_glow + fibers * 0.5

        # Crisp dark limbal ring + soulful upper-iris shadow
        limbal = np.clip((iris_d - 0.76) / 0.20, 0.0, 1.0)
        top_dark = np.clip((dy - 0.15) / 0.52, 0.0, 1.0)
        shade = (1.0 - 0.72 * limbal) * (1.0 - 0.44 * top_dark)
        ir_r *= shade
        ir_g *= shade
        ir_b *= shade

        r = r * (1.0 - iris_mask) + np.clip(ir_r, 0.0, 1.0) * iris_mask
        g = g * (1.0 - iris_mask) + np.clip(ir_g, 0.0, 1.0) * iris_mask
        b = b * (1.0 - iris_mask) + np.clip(ir_b, 0.0, 1.0) * iris_mask

        # Crisp deep pupil
        pupil_d = np.sqrt((dx / 0.36) ** 2 + ((dy + 0.01) / 0.40) ** 2)
        pupil_mask = np.clip((1.0 - pupil_d) / 0.08, 0.0, 1.0)
        r = r * (1.0 - pupil_mask) + 0.020 * pupil_mask
        g = g * (1.0 - pupil_mask) + 0.018 * pupil_mask
        b = b * (1.0 - pupil_mask) + 0.026 * pupil_mask

        # Crisp dual stylized studio catchlights
        hl1 = np.sqrt(((dx + 0.24) / 0.24) ** 2 + ((dy - 0.24) / 0.23) ** 2)
        hl1_m = np.clip((1.0 - hl1) / 0.15, 0.0, 1.0)
        hl2 = np.sqrt(((dx - 0.23) / 0.12) ** 2 + ((dy + 0.25) / 0.12) ** 2)
        hl2_m = np.clip((1.0 - hl2) / 0.20, 0.0, 1.0) * 0.90
        hl = np.clip(hl1_m + hl2_m, 0.0, 1.0)

        r = r * (1.0 - hl) + 1.0 * hl
        g = g * (1.0 - hl) + 1.0 * hl
        b = b * (1.0 - hl) + 1.0 * hl

    rgba = np.stack([r, g, b, a], axis=-1).ravel()
    img.pixels.foreach_set(rgba)
    img.pack()
    return img


def make_stylized_mat(
    name: str,
    srgb: Tuple[float, float, float],
    roughness: float = 0.65,
    metallic: float = 0.0,
    coat: float = 0.0,
    emission_srgb: Optional[Tuple[float, float, float]] = None,
    emission_strength: float = 0.0,
    use_vcol_ao: bool = True,
) -> bpy.types.Material:
    """
    Create a clean PBR stylized material using accurate sRGB -> Linear conversion!
    Exports exact `baseColorFactor`, `metallicFactor`, `roughnessFactor` into glTF 2.0,
    and multiplies subtle neutral-warm Cavity AO (`COLOR_0` in [0.80..1.00]) cleanly in BOTH
    Blender EEVEE and Godot StandardMaterial3D even after runtime `albedo_color` tinting!
    """
    lin = srgb_to_linear(srgb)
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.28 if metallic < 0.2 else 0.62
    if "Coat Weight" in bsdf.inputs and coat > 1e-4:
        bsdf.inputs["Coat Weight"].default_value = coat
        bsdf.inputs["Coat Roughness"].default_value = 0.06
    if emission_srgb is not None and emission_strength > 1e-4:
        elin = srgb_to_linear(emission_srgb)
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (*elin, 1.0)
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = emission_strength

    if use_vcol_ao:
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1.0
        mix.inputs[6].default_value = (*lin, 1.0)
        attr = nt.nodes.new("ShaderNodeAttribute")
        attr.attribute_name = "Color"
        nt.links.new(attr.outputs["Color"], mix.inputs[7])
        nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    else:
        bsdf.inputs["Base Color"].default_value = (*lin, 1.0)

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def make_eye_mat(name: str, eye_img: bpy.types.Image) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.05
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.90
        bsdf.inputs["Coat Roughness"].default_value = 0.03
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = 0.14

    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = eye_img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if "Emission Color" in bsdf.inputs:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def build_material_palette() -> Dict[str, bpy.types.Material]:
    """
    Rich, warm Tokyo/NYC/London editorial palette (authored in sRGB, converted accurately to Linear!).
    """
    eye_img = create_trainer_eye_image("Tex_Trainer_Eyes", size=256)
    return {
        # Warm healthy sunlit peach-tan skin (zero pale grey cast!)
        "Mat_Trainer_Skin": make_stylized_mat("Mat_Trainer_Skin", (0.91, 0.72, 0.59), roughness=0.60),
        # Rich deep warm espresso-chestnut hair
        "Mat_Trainer_Hair": make_stylized_mat("Mat_Trainer_Hair", (0.24, 0.15, 0.11), roughness=0.44),
        # Rich editorial forest-teal field parka
        "Mat_Trainer_Jacket_Primary": make_stylized_mat("Mat_Trainer_Jacket_Primary", (0.18, 0.42, 0.36), roughness=0.72),
        # Warm oatmeal cream lining / placket / base long-sleeve tee
        "Mat_Trainer_Jacket_Accent": make_stylized_mat("Mat_Trainer_Jacket_Accent", (0.92, 0.87, 0.77), roughness=0.76),
        # Deep tailored charcoal-indigo urban trousers
        "Mat_Trainer_Pants": make_stylized_mat("Mat_Trainer_Pants", (0.19, 0.22, 0.29), roughness=0.78),
        # Vibrant terracotta-rust street sneakers
        "Mat_Trainer_Shoes": make_stylized_mat("Mat_Trainer_Shoes", (0.78, 0.33, 0.20), roughness=0.54),
        # Crisp warm-white vulcanized sneaker midsole & collar
        "Mat_Trainer_ShoeSole": make_stylized_mat("Mat_Trainer_ShoeSole", (0.94, 0.92, 0.88), roughness=0.66),
        # Expressive contoured cornea eyes
        "Mat_Trainer_Eyes": make_eye_mat("Mat_Trainer_Eyes", eye_img),
        # Iconic Leica M Brushed Silver Chrome, Matte Black Vulcanite Grip, Sapphire Glass & Amber Sensor!
        "Mat_Scanner_Body": make_stylized_mat("Mat_Scanner_Body", (0.86, 0.86, 0.88), roughness=0.22, metallic=0.84),
        "Mat_Scanner_Accent": make_stylized_mat("Mat_Scanner_Accent", (0.14, 0.13, 0.13), roughness=0.55, metallic=0.06),
        "Mat_Scanner_Lens": make_stylized_mat("Mat_Scanner_Lens", (0.05, 0.10, 0.20), roughness=0.04, metallic=0.20, coat=0.95, use_vcol_ao=False),
        "Mat_Scanner_Amber": make_stylized_mat(
            "Mat_Scanner_Amber",
            (1.00, 0.68, 0.18),
            roughness=0.12,
            metallic=0.10,
            emission_srgb=(1.00, 0.68, 0.16),
            emission_strength=1.9,
            use_vcol_ao=False,
        ),
    }


# ---------------------------------------------------------------------------
# Sculpted Parametric BMesh Engine (ZERO Raw Primitives - 100% Manifold!)
# ---------------------------------------------------------------------------

def add_z_loft(
    bm: bmesh.types.BMesh,
    rings_spec: Sequence[Tuple[float, float, float, float, float, float, float, int]],
    n_seg: int,
    mat_idx: int,
    tag_layer=None,
    tag_id: int = 0,
    cap_bottom: bool = True,
    cap_top: bool = True,
    cap_bottom_bulge: float = 0.0,
    cap_top_bulge: float = 0.0,
    squircle: float = 0.0,
    x_offset: float = 0.0,
) -> List[List[bmesh.types.BMVert]]:
    """
    Watertight manifold Z-stacked contoured loft.
    Each ring: (z, cy, rx, ry_front, ry_back, pinch_front, taper_back_x, mat_or_neg1).
    """
    rings: List[List[bmesh.types.BMVert]] = []
    ring_mats: List[int] = []
    for spec in rings_spec:
        z, cy, rx, ry_f, ry_b, pinch_f, taper_bx, rmat = spec
        ring: List[bmesh.types.BMVert] = []
        for k in range(n_seg):
            ang = 2.0 * math.pi * k / n_seg
            sa = math.sin(ang)  # +X
            ca = math.cos(ang)  # -Y (front when ca > 0)
            if abs(squircle) > 1e-4:
                p = 2.0 + squircle
                denom = (abs(sa) ** p + abs(ca) ** p) ** (1.0 / p)
                if denom > 1e-6:
                    sa /= denom
                    ca /= denom
            ry = ry_f if ca >= 0.0 else ry_b
            rx_eff = rx * (1.0 - taper_bx * max(0.0, -ca))
            y_pinch = pinch_f * max(0.0, ca) ** 2
            v = bm.verts.new((x_offset + sa * rx_eff, cy - ca * ry - y_pinch, z))
            if tag_layer is not None:
                v[tag_layer] = tag_id
            ring.append(v)
        rings.append(ring)
        ring_mats.append(mat_idx if rmat < 0 else rmat)

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        m = ring_mats[i]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = m
            f.smooth = True

    if cap_bottom and len(rings) >= 2:
        r0 = rings[0]
        c_pos = sum((v.co for v in r0), Vector((0, 0, 0))) / n_seg
        c_pos.z -= cap_bottom_bulge
        cv = bm.verts.new(c_pos)
        if tag_layer is not None:
            cv[tag_layer] = tag_id
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((r0[kn], r0[k], cv))
            f.material_index = ring_mats[0]
            f.smooth = True

    if cap_top and len(rings) >= 2:
        rt = rings[-1]
        c_pos = sum((v.co for v in rt), Vector((0, 0, 0))) / n_seg
        c_pos.z += cap_top_bulge
        cv = bm.verts.new(c_pos)
        if tag_layer is not None:
            cv[tag_layer] = tag_id
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((rt[k], rt[kn], cv))
            f.material_index = ring_mats[-1]
            f.smooth = True

    return rings


def add_curved_tube(
    bm: bmesh.types.BMesh,
    centers: Sequence[Vector],
    radii: Sequence[Tuple[float, float]],
    n_seg: int,
    mat_idx: int,
    tag_layer=None,
    tag_id: int = 0,
    cap_start: bool = True,
    cap_end: bool = True,
    ref_up: Optional[Vector] = None,
    squircle: float = 0.0,
    per_ring_mats: Optional[Sequence[int]] = None,
    smooth: bool = True,
    end_tip_len: float = 0.5,
) -> List[List[bmesh.types.BMVert]]:
    """Parallel-transport (Bishop-frame) watertight sculpted spline tube."""
    n_pts = len(centers)
    assert n_pts >= 2 and len(radii) == n_pts

    tangents: List[Vector] = []
    for i in range(n_pts):
        if i == 0:
            t = centers[1] - centers[0]
        elif i == n_pts - 1:
            t = centers[-1] - centers[-2]
        else:
            t = centers[i + 1] - centers[i - 1]
        tangents.append(t.normalized() if t.length > 1e-8 else Vector((0, 0, 1)))

    t0 = tangents[0]
    if ref_up is not None and abs(t0.dot(ref_up.normalized())) < 0.96:
        b_ax = ref_up.normalized()
        n_ax = b_ax.cross(t0).normalized()
        b_ax = t0.cross(n_ax).normalized()
    else:
        cand = Vector((0, -1, 0)) if abs(t0.y) < 0.9 else Vector((1, 0, 0))
        n_ax = t0.cross(cand).normalized()
        b_ax = t0.cross(n_ax).normalized()

    frames: List[Tuple[Vector, Vector]] = [(n_ax, b_ax)]
    for i in range(1, n_pts):
        prev_t, cur_t = tangents[i - 1], tangents[i]
        rot_axis = prev_t.cross(cur_t)
        sin_a = rot_axis.length
        cos_a = clamp(prev_t.dot(cur_t), -1.0, 1.0)
        if sin_a > 1e-6:
            q = Matrix.Rotation(math.atan2(sin_a, cos_a), 3, rot_axis.normalized())
            n_ax = (q @ n_ax).normalized()
            b_ax = cur_t.cross(n_ax).normalized()
        frames.append((n_ax, b_ax))

    rings: List[List[bmesh.types.BMVert]] = []
    for i in range(n_pts):
        c = centers[i]
        rn, rb = radii[i]
        na, ba = frames[i]
        ring: List[bmesh.types.BMVert] = []
        for k in range(n_seg):
            ang = 2.0 * math.pi * k / n_seg
            ca, sa = math.cos(ang), math.sin(ang)
            if abs(squircle) > 1e-4:
                p = 2.0 + squircle
                denom = (abs(ca) ** p + abs(sa) ** p) ** (1.0 / p)
                if denom > 1e-6:
                    ca /= denom
                    sa /= denom
            v = bm.verts.new(c + na * (ca * rn) + ba * (sa * rb))
            if tag_layer is not None:
                v[tag_layer] = tag_id
            ring.append(v)
        rings.append(ring)

    for i in range(n_pts - 1):
        r0, r1 = rings[i], rings[i + 1]
        m = per_ring_mats[i] if per_ring_mats is not None else mat_idx
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = m
            f.smooth = smooth

    if cap_start:
        r0 = rings[0]
        tip = centers[0] - tangents[0] * (min(radii[0]) * 0.45)
        cv = bm.verts.new(tip)
        if tag_layer is not None:
            cv[tag_layer] = tag_id
        m0 = per_ring_mats[0] if per_ring_mats is not None else mat_idx
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((r0[kn], r0[k], cv))
            f.material_index = m0
            f.smooth = smooth

    if cap_end:
        rt = rings[-1]
        tip = centers[-1] + tangents[-1] * (max(radii[-1]) * end_tip_len)
        cv = bm.verts.new(tip)
        if tag_layer is not None:
            cv[tag_layer] = tag_id
        mt = per_ring_mats[-1] if per_ring_mats is not None else mat_idx
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((rt[k], rt[kn], cv))
            f.material_index = mt
            f.smooth = smooth

    return rings


def add_hair_blade_lock(
    bm: bmesh.types.BMesh,
    centers: Sequence[Vector],
    widths: Sequence[float],
    depths: Sequence[float],
    mat_idx: int,
    head_center: Vector = Vector((0.0, 0.005, 1.575)),
) -> None:
    """
    Sculpted stylized anime/editorial hair strand with diamond-ribbon cross-section
    (flat & wide hugging the skull with a crisp central ridge and razor-tapered tip -
    ZERO sausage/tube look!). Only 4 verts per cross-section = ultra-efficient & crisp!
    """
    n_pts = len(centers)
    assert n_pts >= 3
    rings: List[List[bmesh.types.BMVert]] = []
    tangents: List[Vector] = []
    for i in range(n_pts):
        if i == 0:
            t = centers[1] - centers[0]
        elif i == n_pts - 1:
            t = centers[-1] - centers[-2]
        else:
            t = centers[i + 1] - centers[i - 1]
        tangents.append(t.normalized() if t.length > 1e-8 else Vector((0, 0, -1)))

    for i in range(n_pts):
        c = centers[i]
        t = tangents[i]
        out_dir = (c - head_center)
        out_dir = out_dir - t * out_dir.dot(t)
        if out_dir.length < 1e-5:
            out_dir = Vector((0, -1, 0))
        out_dir.normalize()
        side_dir = t.cross(out_dir).normalized()
        w = widths[i]
        d = depths[i]
        # 4-point diamond ribbon: outer crest, right edge, inner back, left edge
        pts = [
            c + out_dir * (d * 0.72),
            c + side_dir * w - out_dir * (d * 0.15),
            c - out_dir * (d * 0.55),
            c - side_dir * w - out_dir * (d * 0.15),
        ]
        rings.append([bm.verts.new(p) for p in pts])

    for i in range(n_pts - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mat_idx
            f.smooth = True

    # Root cap & razor-tapered tip point!
    c0 = bm.verts.new(centers[0] - tangents[0] * 0.006)
    ct = bm.verts.new(centers[-1] + tangents[-1] * max(widths[-1] * 1.35, 0.014))
    for k in range(4):
        kn = (k + 1) % 4
        f0 = bm.faces.new((rings[0][kn], rings[0][k], c0))
        f0.material_index = mat_idx
        f0.smooth = True
        ft = bm.faces.new((rings[-1][k], rings[-1][kn], ct))
        ft.material_index = mat_idx
        ft.smooth = True


def add_body_ribbon(
    bm: bmesh.types.BMesh,
    centers: Sequence[Vector],
    width: float,
    thickness: float,
    mat_idx: int,
    torso_axis_xy: Tuple[float, float] = (0.0, 0.0),
) -> None:
    """
    Sculpted flat woven/leather strap ribbon whose flat face always hugs the torso surface cleanly!
    4-vertex rectangular cross-section = crisp flat strap with ZERO twisting kinks.
    """
    n_pts = len(centers)
    tangents: List[Vector] = []
    for i in range(n_pts):
        if i == 0:
            t = centers[1] - centers[0]
        elif i == n_pts - 1:
            t = centers[-1] - centers[-2]
        else:
            t = centers[i + 1] - centers[i - 1]
        tangents.append(t.normalized() if t.length > 1e-8 else Vector((0, 0, 1)))

    rings: List[List[bmesh.types.BMVert]] = []
    prev_side: Optional[Vector] = None
    for i in range(n_pts):
        c = centers[i]
        t = tangents[i]
        # Outward surface normal points smoothly away from torso centerline (and upward at shoulder crest)
        out_v = Vector((c.x - torso_axis_xy[0], c.y - torso_axis_xy[1], max(0.0, (c.z - 1.31) * 2.2)))
        out_v = out_v - t * out_v.dot(t)
        if out_v.length < 1e-4:
            out_v = Vector((0, -1, 0)) - t * t.dot(Vector((0, -1, 0)))
        out_v.normalize()
        side_v = t.cross(out_v)
        if side_v.length < 1e-4:
            side_v = prev_side if prev_side is not None else Vector((0, 0, 1))
        else:
            side_v.normalize()
        if prev_side is not None and side_v.dot(prev_side) < 0.0:
            side_v = -side_v
            out_v = side_v.cross(t).normalized()
        prev_side = side_v
        # Clean taper into both Leica strap lugs (ZERO corner overshoot!)
        end_t = min(i, n_pts - 1 - i)
        w_scale = 0.34 if end_t == 0 else (0.58 if end_t == 1 else (0.80 if end_t == 2 else 1.0))
        hw = width * w_scale * 0.5
        ht = thickness * 0.5
        pts = [
            c + out_v * ht + side_v * hw,
            c + out_v * ht - side_v * hw,
            c - out_v * ht - side_v * hw,
            c - out_v * ht + side_v * hw,
        ]
        rings.append([bm.verts.new(p) for p in pts])

    for i in range(n_pts - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mat_idx
            f.smooth = True

    for idx_r, flip in ((0, True), (-1, False)):
        r = rings[idx_r]
        verts_f = (r[3], r[2], r[1], r[0]) if flip else (r[0], r[1], r[2], r[3])
        f = bm.faces.new(verts_f)
        f.material_index = mat_idx
        f.smooth = False


def add_sculpted_box(
    bm: bmesh.types.BMesh,
    center: Vector,
    size_xyz: Tuple[float, float, float],
    bevel: float,
    mat_idx: int,
    rot_mat: Optional[Matrix] = None,
    tag_layer=None,
    tag_id: int = 0,
    smooth: bool = True,
    simple_bevel: bool = False,
) -> List[bmesh.types.BMVert]:
    """Watertight chamfered architectural shell (pockets, belt buckle, viewfinder, hot-shoe)."""
    hx, hy, hz = size_xyz[0] * 0.5, size_xyz[1] * 0.5, size_xyz[2] * 0.5
    b = min(bevel, hx * 0.42, hy * 0.42, hz * 0.42)
    if simple_bevel:
        # Lean 12-tri tapered architectural block (super budget-friendly for small pockets/windows!)
        z_levels = [
            (-hz, hx - b * 0.45, hy - b * 0.45),
            ( hz, hx - b * 0.45, hy - b * 0.45),
        ]
        rings: List[List[bmesh.types.BMVert]] = []
        for zl, rx, ry in z_levels:
            pts_2d = [(-rx, -ry), (rx, -ry), (rx, ry), (-rx, ry)]
            ring = []
            for px, py in pts_2d:
                local = Vector((px, py, zl))
                pos = center + (rot_mat @ local if rot_mat is not None else local)
                v = bm.verts.new(pos)
                if tag_layer is not None:
                    v[tag_layer] = tag_id
                ring.append(v)
            rings.append(ring)
        r0, r1 = rings[0], rings[1]
        for k in range(4):
            kn = (k + 1) % 4
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mat_idx
            f.smooth = smooth
        fb = bm.faces.new((r0[3], r0[2], r0[1], r0[0]))
        fb.material_index = mat_idx
        fb.smooth = smooth
        ft = bm.faces.new((r1[0], r1[1], r1[2], r1[3]))
        ft.material_index = mat_idx
        ft.smooth = smooth
        return r0 + r1

    z_levels = [
        (-hz, hx - b, hy - b),
        (-hz + b, hx, hy),
        (hz - b, hx, hy),
        (hz, hx - b, hy - b),
    ]
    rings = []
    for zl, rx, ry in z_levels:
        pts_2d = [(-rx, -ry), (rx, -ry), (rx, ry), (-rx, ry)]
        ring = []
        for px, py in pts_2d:
            local = Vector((px, py, zl))
            pos = center + (rot_mat @ local if rot_mat is not None else local)
            v = bm.verts.new(pos)
            if tag_layer is not None:
                v[tag_layer] = tag_id
            ring.append(v)
        rings.append(ring)

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mat_idx
            f.smooth = smooth
    fb = bm.faces.new((rings[0][3], rings[0][2], rings[0][1], rings[0][0]))
    fb.material_index = mat_idx
    fb.smooth = smooth
    ft = bm.faces.new((rings[-1][0], rings[-1][1], rings[-1][2], rings[-1][3]))
    ft.material_index = mat_idx
    ft.smooth = smooth
    return [v for r in rings for v in r]


def add_stadium_stack(
    bm: bmesh.types.BMesh,
    center: Vector,
    rot_mat: Matrix,
    levels: Sequence[Tuple[float, float, float, int]],
    half_straight: float,
    end_segs: int = 4,
    smooth: bool = False,
) -> None:
    """Watertight rounded-end stadium/racetrack prism stack (authentic Leica M body!)."""
    rings: List[List[bmesh.types.BMVert]] = []
    mats: List[int] = []
    for zl, r_end, wx, midx in levels:
        pts: List[Tuple[float, float]] = []
        hs = half_straight + wx
        for i in range(end_segs + 1):
            a = -0.5 * math.pi + math.pi * (i / end_segs)
            pts.append((hs + r_end * math.cos(a), r_end * math.sin(a)))
        for i in range(end_segs + 1):
            a = 0.5 * math.pi + math.pi * (i / end_segs)
            pts.append((-hs + r_end * math.cos(a), r_end * math.sin(a)))
        ring = [bm.verts.new(center + (rot_mat @ Vector((px, py, zl)))) for px, py in pts]
        rings.append(ring)
        mats.append(midx)

    n = len(rings[0])
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(n):
            kn = (k + 1) % n
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mats[i]
            f.smooth = smooth

    for idx_r, flip in ((0, True), (-1, False)):
        r = rings[idx_r]
        c_pos = sum((v.co for v in r), Vector((0, 0, 0))) / n
        cv = bm.verts.new(c_pos)
        for k in range(n):
            kn = (k + 1) % n
            verts_f = (r[kn], r[k], cv) if flip else (r[k], r[kn], cv)
            f = bm.faces.new(verts_f)
            f.material_index = mats[idx_r]
            f.smooth = smooth


def add_lathe_stack(
    bm: bmesh.types.BMesh,
    origin: Vector,
    rot_mat: Matrix,
    axis_profiles: Sequence[Tuple[float, float, int]],
    n_seg: int = 12,
    cap_start_offset: float = 0.0,
    cap_end_offset: float = 0.0,
    smooth: bool = True,
) -> None:
    """Watertight machined lathe stack along local -Y (optical axis) in `rot_mat` frame."""
    rings: List[List[bmesh.types.BMVert]] = []
    mats: List[int] = []
    for yl, rad, midx in axis_profiles:
        ring = []
        for k in range(n_seg):
            ang = 2.0 * math.pi * k / n_seg
            local = Vector((math.cos(ang) * rad, yl, math.sin(ang) * rad))
            ring.append(bm.verts.new(origin + (rot_mat @ local)))
        rings.append(ring)
        mats.append(midx)

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mats[i]
            f.smooth = smooth

    c0 = origin + (rot_mat @ Vector((0.0, axis_profiles[0][0] + cap_start_offset, 0.0)))
    cv0 = bm.verts.new(c0)
    ce = origin + (rot_mat @ Vector((0.0, axis_profiles[-1][0] + cap_end_offset, 0.0)))
    cve = bm.verts.new(ce)
    for k in range(n_seg):
        kn = (k + 1) % n_seg
        f0 = bm.faces.new((rings[0][kn], rings[0][k], cv0))
        f0.material_index = mats[0]
        f0.smooth = smooth
        fe = bm.faces.new((rings[-1][k], rings[-1][kn], cve))
        fe.material_index = mats[-1]
        fe.smooth = smooth


# ---------------------------------------------------------------------------
# Finalizing Mesh Helpers: Outward Normals, UV0, Subtle Neutral Cavity AO
# ---------------------------------------------------------------------------

def finalize_mesh_object(
    name: str,
    bm: bmesh.types.BMesh,
    materials: Sequence[bpy.types.Material],
    bake_ao: bool = True,
    ao_min: float = 0.80,
    ao_samples: int = 24,
    ao_dist: float = 0.20,
    auto_uv: bool = True,
) -> bpy.types.Object:
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()

    tiny = [f for f in bm.faces if f.calc_area() < 1e-8]
    if tiny:
        bmesh.ops.delete(bm, geom=tiny, context="FACES_ONLY")
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    # Assert pre-export geometric manifoldness right here!
    non_man = sum(1 for e in bm.edges if not e.is_manifold)
    if non_man > 0:
        raise RuntimeError(f"Pre-export mesh '{name}' has {non_man} non-manifold edges!")

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()

    for mat in materials:
        mesh.materials.append(mat)

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)

    if auto_uv:
        if not mesh.uv_layers:
            mesh.uv_layers.new(name="UVMap")
        mesh.uv_layers.active_index = 0
        uv_data = mesh.uv_layers.active.data
        polys = mesh.polygons
        verts = mesh.vertices
        bmin = Vector((min(v.co.x for v in verts), min(v.co.y for v in verts), min(v.co.z for v in verts)))
        bmax = Vector((max(v.co.x for v in verts), max(v.co.y for v in verts), max(v.co.z for v in verts)))
        span = max(bmax.x - bmin.x, bmax.y - bmin.y, bmax.z - bmin.z, 1e-4)
        for p in polys:
            n = p.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for li in p.loop_indices:
                co = verts[mesh.loops[li].vertex_index].co
                if az >= ax and az >= ay:
                    u_v, v_v = (co.x - bmin.x) / span, (co.y - bmin.y) / span
                elif ax >= ay and ax >= az:
                    u_v, v_v = (co.y - bmin.y) / span, (co.z - bmin.z) / span
                else:
                    u_v, v_v = (co.x - bmin.x) / span, (co.z - bmin.z) / span
                uv_data[li].uv = (clamp(0.02 + u_v * 0.96, 0.01, 0.99), clamp(0.02 + v_v * 0.96, 0.01, 0.99))

    if bake_ao:
        bake_neutral_cavity_ao(mesh, ao_min=ao_min, ao_samples=ao_samples, ao_dist=ao_dist)

    return obj


def bake_neutral_cavity_ao(
    mesh: bpy.types.Mesh,
    ao_min: float = 0.80,
    ao_samples: int = 24,
    ao_dist: float = 0.20,
) -> None:
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    bm.normal_update()

    bvh = BVHTree.FromBMesh(bm)
    golden = math.pi * (3.0 - math.sqrt(5.0))
    hemi_dirs: List[Vector] = []
    for i in range(ao_samples):
        z = 0.10 + 0.88 * ((i + 0.5) / ao_samples)
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden * i
        hemi_dirs.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))

    n_verts = len(bm.verts)
    ao_vals = np.ones(n_verts, dtype=np.float32)

    for idx, v in enumerate(bm.verts):
        n = v.normal.normalized()
        if n.length < 1e-5:
            continue
        ref = Vector((0.0, 0.0, 1.0)) if abs(n.z) < 0.9 else Vector((1.0, 0.0, 0.0))
        t1 = n.cross(ref).normalized()
        t2 = n.cross(t1).normalized()
        origin = v.co + n * 0.0018
        occ = 0.0
        for d in hemi_dirs:
            rdir = (t1 * d.x + t2 * d.y + n * d.z).normalized()
            hit_loc, _hn, _hi, hdist = bvh.ray_cast(origin, rdir, ao_dist)
            if hit_loc is not None and hdist is not None:
                occ += 1.0 - (hdist / ao_dist)
        raw_ao = clamp(1.0 - (occ / ao_samples) * 1.15, 0.0, 1.0)
        ao_vals[idx] = lerp(ao_min, 1.0, raw_ao)

    bm.free()

    adj: List[List[int]] = [[] for _ in range(n_verts)]
    for e in mesh.edges:
        a, b = e.vertices[0], e.vertices[1]
        adj[a].append(b)
        adj[b].append(a)
    smooth_ao = ao_vals.copy()
    for i in range(n_verts):
        if adj[i]:
            smooth_ao[i] = ao_vals[i] * 0.65 + float(ao_vals[adj[i]].mean()) * 0.35

    while len(mesh.color_attributes) > 0:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    col_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = col_attr
    mesh.color_attributes.render_color_index = 0

    loop_vids = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", loop_vids)
    lv = smooth_ao[loop_vids]
    rgba = np.empty((len(loop_vids), 4), dtype=np.float32)
    rgba[:, 0] = lv
    rgba[:, 1] = np.clip(lv * 0.992 + 0.008, 0.0, 1.0)
    rgba[:, 2] = np.clip(lv * 0.985 + 0.015, 0.0, 1.0)
    rgba[:, 3] = 1.0
    col_attr.data.foreach_set("color", rgba.ravel())


# ---------------------------------------------------------------------------
# 1. Sculpted Stylized Hero Body (`Body_Base` + `Mesh_Eyes`)
# ---------------------------------------------------------------------------

def build_body_base_and_eyes(
    mats: Dict[str, bpy.types.Material],
) -> Tuple[bpy.types.Object, bpy.types.Object, Dict[int, str]]:
    """
    Build the appealing stylized anime/editorial Hero Trainer base (`Body_Base`) and
    recessed expressive cornea eyes (`Mesh_Eyes`):
      - Youthful, charismatic stylized head with sculpted nose bridge & tip, soft cheeks,
        defined warm smile lip contour, clean tapered chin, ears, eyebrows & upper lashes!
      - Smooth athletic fitted long-sleeve base torso/arms + articulated hands w/ thumbs
      - Seamless tailored urban trousers w/ clean hip/waistband & cuffed streetwear hem
      - Chunky sculpted urban sneakers flat-grounded at exact z = 0.000 m!
    """
    mat_list = [
        mats["Mat_Trainer_Skin"],            # 0
        mats["Mat_Trainer_Jacket_Accent"],   # 1 (fitted long-sleeve mock-neck base shirt)
        mats["Mat_Trainer_Pants"],           # 2
        mats["Mat_Trainer_Shoes"],           # 3
        mats["Mat_Trainer_ShoeSole"],        # 4
        mats["Mat_Trainer_Hair"],            # 5 (sculpted expressive eyebrows + upper lash arcs)
    ]
    MAT_SKIN, MAT_SHIRT, MAT_PANTS, MAT_SHOES, MAT_SOLE, MAT_BROW = 0, 1, 2, 3, 4, 5

    bm = bmesh.new()
    tag_layer = bm.verts.layers.int.new("part_tag")
    TAG_HEAD, TAG_NECK, TAG_TORSO = 1, 2, 3
    TAG_ARM_L, TAG_ARM_R, TAG_HAND_L, TAG_HAND_R = 4, 5, 6, 7
    TAG_LEG_L, TAG_LEG_R, TAG_FOOT_L, TAG_FOOT_R = 8, 9, 10, 11

    tag_map = {
        TAG_HEAD: "head", TAG_NECK: "neck", TAG_TORSO: "torso",
        TAG_ARM_L: "arm_l", TAG_ARM_R: "arm_r", TAG_HAND_L: "hand_l", TAG_HAND_R: "hand_r",
        TAG_LEG_L: "leg_l", TAG_LEG_R: "leg_r", TAG_FOOT_L: "foot_l", TAG_FOOT_R: "foot_r",
    }

    # --- A. Sculpted Stylized Anime/Editorial Head (16-seg x 10-ring!) ---
    # Youthful slightly fuller-cheeked, soft-chin proportions (chin 1.454 -> skull crown 1.690)
    head_rings_spec = [
        (1.454, -0.024, 0.028, 0.056, 0.022, 0.004, 0.14, MAT_SKIN),  # soft defined chin
        (1.474, -0.013, 0.058, 0.078, 0.054, 0.002, 0.12, MAT_SKIN),  # clean tapered jawline
        (1.500, -0.006, 0.079, 0.090, 0.078, 0.000, 0.08, MAT_SKIN),  # mouth / youthful cheeks
        (1.528, -0.002, 0.091, 0.096, 0.095, 0.000, 0.05, MAT_SKIN),  # nose tip / warm malar cheeks
        (1.556,  0.001, 0.096, 0.097, 0.106, 0.000, 0.02, MAT_SKIN),  # lower eye / cheek plane
        (1.582,  0.002, 0.098, 0.098, 0.112, 0.000, 0.01, MAT_SKIN),  # eye / brow plane
        (1.612,  0.004, 0.097, 0.095, 0.113, 0.000, 0.01, MAT_SKIN),  # forehead / occiput
        (1.646,  0.006, 0.088, 0.084, 0.104, 0.000, 0.02, MAT_SKIN),  # upper forehead
        (1.674,  0.007, 0.064, 0.062, 0.076, 0.000, 0.02, MAT_SKIN),  # crown slope
        (1.688,  0.007, 0.032, 0.032, 0.040, 0.000, 0.02, MAT_SKIN),  # crown top
    ]
    head_rings = add_z_loft(
        bm, head_rings_spec, n_seg=16, mat_idx=MAT_SKIN,
        tag_layer=tag_layer, tag_id=TAG_HEAD,
        cap_bottom=True, cap_top=True, cap_bottom_bulge=0.003, cap_top_bulge=0.003,
        squircle=0.14,
    )

    eye_l_pos = Vector((0.036, -0.093, 1.568))
    for ring in head_rings:
        for v in ring:
            p = v.co
            if p.y < -0.02:
                # 1. Concave eye sockets (recessed cleanly so eyes sit flush, ZERO bug eyes!)
                for side in (1.0, -1.0):
                    ec = Vector((eye_l_pos.x * side, eye_l_pos.y, eye_l_pos.z))
                    dx = (p.x - ec.x) / 0.028
                    dz = (p.z - ec.z) / 0.022
                    d2 = dx * dx + dz * dz
                    if d2 < 1.35:
                        p.y += math.exp(-d2 * 2.0) * 0.0135

                # 2. Expressive subtle brow ridge above orbits
                brow_x = clamp((abs(p.x) - 0.008) / 0.056, 0.0, 1.0)
                brow_z = (p.z - (1.596 - 0.004 * brow_x)) / 0.013
                brow_w = math.exp(-brow_z * brow_z * 2.2) * (1.0 - smoothstep(0.056, 0.078, abs(p.x)))
                p.y -= brow_w * 0.005

                # 3. Crisp sculpted stylized nose (clear profile & 3/4 silhouette!)
                if abs(p.x) < 0.028 and 1.514 < p.z < 1.588:
                    nx = abs(p.x) / 0.0135
                    if p.z >= 1.534:
                        nz = (p.z - 1.534) / 0.048
                        n_prof = (1.0 - smoothstep(0.0, 1.0, nz)) * 0.88 + 0.12 * math.exp(-((p.z - 1.564) / 0.018) ** 2)
                    else:
                        nz = (1.534 - p.z) / 0.016
                        n_prof = max(0.0, 1.0 - smoothstep(0.0, 1.0, nz))
                    p.y -= math.exp(-nx * nx * 2.4) * n_prof * 0.024

                # 4. Warm confident sculpted stylized smile & lip contour
                if abs(p.x) < 0.034 and 1.478 < p.z < 1.518:
                    mx = abs(p.x) / 0.024
                    mx_mask = max(0.0, 1.0 - mx * mx)
                    smile_z = 1.498 + 0.0050 * (mx * mx)
                    dz_m = p.z - smile_z
                    upper_lip = math.exp(-((dz_m - 0.0055) / 0.0048) ** 2) * 0.0052
                    lip_crease = -math.exp(-(dz_m / 0.0032) ** 2) * 0.0045
                    lower_lip = math.exp(-((dz_m + 0.0068) / 0.0058) ** 2) * 0.0058
                    p.y -= (upper_lip + lip_crease + lower_lip) * mx_mask

    # Crisp sculpted stylized nose tip ridge (subtle sculptural wedge so nose reads in EVERY angle!)
    nose_pts = [
        Vector((0.0, -0.097, 1.568)),
        Vector((0.0, -0.107, 1.546)),
        Vector((0.0, -0.114, 1.533)),
        Vector((0.0, -0.099, 1.525)),
    ]
    add_curved_tube(
        bm, nose_pts, [(0.0065, 0.006), (0.0085, 0.008), (0.0092, 0.0078), (0.0065, 0.0055)],
        n_seg=5, mat_idx=MAT_SKIN, tag_layer=tag_layer, tag_id=TAG_HEAD,
        cap_start=True, cap_end=True, ref_up=Vector((0, -1, 0)),
    )

    # Subtle confident warm smile line tucked softly into the sculpted lip crease
    smile_pts = [
        Vector((-0.017, -0.0915, 1.5005)),
        Vector((-0.008, -0.0955, 1.4975)),
        Vector(( 0.000, -0.0965, 1.4970)),
        Vector(( 0.008, -0.0955, 1.4975)),
        Vector(( 0.017, -0.0915, 1.5005)),
    ]
    add_curved_tube(
        bm, smile_pts, [(0.0010, 0.0011), (0.0014, 0.0013), (0.0015, 0.0013), (0.0014, 0.0013), (0.0010, 0.0011)],
        n_seg=4, mat_idx=MAT_BROW, tag_layer=tag_layer, tag_id=TAG_HEAD,
        cap_start=True, cap_end=True, ref_up=Vector((0, -1, 0)),
    )

    # Sculpted Ears (L & R)
    for side in (1.0, -1.0):
        ear_pts = [
            Vector((0.090 * side, 0.004, 1.522)),
            Vector((0.102 * side, 0.010, 1.544)),
            Vector((0.104 * side, 0.014, 1.568)),
            Vector((0.092 * side, 0.007, 1.576)),
        ]
        add_curved_tube(
            bm, ear_pts, [(0.0065, 0.0085), (0.0090, 0.014), (0.0085, 0.013), (0.0060, 0.0085)],
            n_seg=5, mat_idx=MAT_SKIN, tag_layer=tag_layer, tag_id=TAG_HEAD,
            cap_start=True, cap_end=True, ref_up=Vector((side, 0, 0)),
        )

    # Expressive Eyebrows & Sleek Upper Eyelash Arcs (`Mat_Trainer_Hair`)
    for side in (1.0, -1.0):
        brow_pts = [
            Vector((0.016 * side, -0.098, 1.594)),
            Vector((0.034 * side, -0.100, 1.600)),
            Vector((0.052 * side, -0.090, 1.597)),
            Vector((0.062 * side, -0.080, 1.590)),
        ]
        add_curved_tube(
            bm, brow_pts, [(0.0026, 0.0032), (0.0038, 0.0038), (0.0034, 0.0032), (0.0018, 0.0020)],
            n_seg=4, mat_idx=MAT_BROW, tag_layer=tag_layer, tag_id=TAG_HEAD,
            cap_start=True, cap_end=True, ref_up=Vector((0, -1, 0)),
        )
        lash_pts = [
            Vector((0.018 * side, -0.096, 1.570)),
            Vector((0.036 * side, -0.102, 1.580)),
            Vector((0.053 * side, -0.092, 1.576)),
            Vector((0.058 * side, -0.086, 1.570)),
        ]
        add_curved_tube(
            bm, lash_pts, [(0.0016, 0.0020), (0.0028, 0.0026), (0.0026, 0.0024), (0.0015, 0.0016)],
            n_seg=4, mat_idx=MAT_BROW, tag_layer=tag_layer, tag_id=TAG_HEAD,
            cap_start=True, cap_end=True, ref_up=Vector((0, -1, 0)),
        )

    # --- B. Neck ---
    neck_spec = [
        (1.372, 0.005, 0.056, 0.054, 0.054, 0.0, 0.0, MAT_SKIN),
        (1.412, 0.003, 0.045, 0.046, 0.048, 0.0, 0.0, MAT_SKIN),
        (1.466, 0.000, 0.048, 0.050, 0.052, 0.0, 0.0, MAT_SKIN),
    ]
    add_z_loft(bm, neck_spec, n_seg=8, mat_idx=MAT_SKIN, tag_layer=tag_layer, tag_id=TAG_NECK)

    # --- C. Fitted Athletic Long-Sleeve Mock-Neck Base Torso (`Mat_Trainer_Jacket_Accent`) ---
    torso_spec = [
        (0.890,  0.004, 0.138, 0.092, 0.100, 0.0, 0.04, MAT_SHIRT),
        (0.965,  0.002, 0.130, 0.088, 0.092, 0.0, 0.04, MAT_SHIRT),
        (1.095, -0.001, 0.144, 0.098, 0.096, 0.0, 0.03, MAT_SHIRT),
        (1.235, -0.003, 0.164, 0.102, 0.098, 0.0, 0.03, MAT_SHIRT),
        (1.325,  0.001, 0.148, 0.088, 0.086, 0.0, 0.03, MAT_SHIRT),
        (1.378,  0.003, 0.076, 0.066, 0.068, 0.0, 0.00, MAT_SHIRT),
        (1.406,  0.003, 0.058, 0.056, 0.058, 0.0, 0.00, MAT_SHIRT),
    ]
    add_z_loft(bm, torso_spec, n_seg=10, mat_idx=MAT_SHIRT, tag_layer=tag_layer, tag_id=TAG_TORSO, squircle=0.16)

    # --- D. Fitted Base Arms + Sculpted Wrists & Articulated Hands w/ Thumbs ---
    for side, arm_tag, hand_tag in ((1.0, TAG_ARM_L, TAG_HAND_L), (-1.0, TAG_ARM_R, TAG_HAND_R)):
        # Slim athletic fitted base sleeve cleanly inside all 4 sleeved jackets (ZERO poke-through!)
        arm_pts = [
            Vector((0.124 * side,  0.001, 1.312)),
            Vector((0.168 * side,  0.002, 1.288)),
            Vector((0.196 * side,  0.006, 1.210)),
            Vector((0.214 * side,  0.010, 1.110)),
            Vector((0.232 * side, -0.005, 1.000)),
            Vector((0.244 * side, -0.019, 0.908)),
            Vector((0.248 * side, -0.022, 0.876)),
        ]
        arm_rads = [
            (0.036, 0.036), (0.037, 0.036), (0.035, 0.035),
            (0.033, 0.033), (0.030, 0.029), (0.025, 0.024), (0.022, 0.020),
        ]
        add_curved_tube(
            bm, arm_pts, arm_rads, n_seg=7, mat_idx=MAT_SHIRT,
            tag_layer=tag_layer, tag_id=arm_tag,
            ref_up=Vector((0, -1, 0)),
            per_ring_mats=[MAT_SHIRT, MAT_SHIRT, MAT_SHIRT, MAT_SHIRT, MAT_SHIRT, MAT_SKIN],
        )

        # Sculpted stylized athletic hand (palm + gently curved finger contour + opposable thumb!)
        hand_pts = [
            Vector((0.248 * side, -0.022, 0.878)),
            Vector((0.252 * side, -0.025, 0.838)),
            Vector((0.248 * side, -0.032, 0.796)),
            Vector((0.236 * side, -0.040, 0.752)),
        ]
        add_curved_tube(
            bm, hand_pts, [(0.021, 0.018), (0.031, 0.015), (0.028, 0.013), (0.015, 0.008)],
            n_seg=6, mat_idx=MAT_SKIN, tag_layer=tag_layer, tag_id=hand_tag,
            ref_up=Vector((side, 0, 0)), squircle=0.35,
        )
        thumb_pts = [
            Vector((0.242 * side, -0.036, 0.852)),
            Vector((0.230 * side, -0.056, 0.820)),
            Vector((0.224 * side, -0.062, 0.796)),
        ]
        add_curved_tube(
            bm, thumb_pts, [(0.011, 0.010), (0.0095, 0.009), (0.007, 0.007)],
            n_seg=5, mat_idx=MAT_SKIN, tag_layer=tag_layer, tag_id=hand_tag,
            ref_up=Vector((0, -1, 0)),
        )

    # --- E. Seamless Tailored Tapered Urban Trousers (`Mat_Trainer_Pants`) ---
    # Smooth contoured athletic hip/pelvis flowing organically into the upper thighs (ZERO boxy crotch step!)
    pelvis_spec = [
        (0.790,  0.003, 0.118, 0.088, 0.096, 0.0, 0.04, MAT_PANTS),  # tapered crotch curve
        (0.840,  0.004, 0.156, 0.104, 0.112, 0.0, 0.03, MAT_PANTS),  # full seat/hip drape
        (0.905,  0.004, 0.150, 0.099, 0.106, 0.0, 0.03, MAT_PANTS),  # hip belt line
        (0.960,  0.003, 0.138, 0.092, 0.096, 0.0, 0.03, MAT_PANTS),  # crisp waistband
    ]
    add_z_loft(
        bm, pelvis_spec, n_seg=10, mat_idx=MAT_PANTS,
        tag_layer=tag_layer, tag_id=TAG_TORSO,
        cap_bottom=True, cap_top=True, cap_bottom_bulge=0.022, squircle=0.16,
    )

    for side, leg_tag in ((1.0, TAG_LEG_L), (-1.0, TAG_LEG_R)):
        leg_spec = [
            (0.090,  0.008, 0.043, 0.044, 0.045, 0.0, 0.00, MAT_SKIN),   # ankle tuck inside shoe
            (0.114,  0.006, 0.054, 0.056, 0.056, 0.0, 0.00, MAT_PANTS),  # crisp streetwear trouser cuff
            (0.240,  0.006, 0.064, 0.066, 0.069, 0.0, 0.02, MAT_PANTS),  # tapered calf
            (0.455, -0.004, 0.068, 0.071, 0.072, 0.0, 0.02, MAT_PANTS),  # knee break
            (0.665, -0.001, 0.081, 0.088, 0.092, 0.0, 0.02, MAT_PANTS),  # relaxed athletic thigh
            (0.815,  0.003, 0.090, 0.096, 0.100, 0.0, 0.02, MAT_PANTS),  # seamless upper thigh merge
            (0.895,  0.004, 0.080, 0.088, 0.092, 0.0, 0.02, MAT_PANTS),  # hip tuck
        ]
        add_z_loft(
            bm, leg_spec, n_seg=9, mat_idx=MAT_PANTS,
            tag_layer=tag_layer, tag_id=leg_tag, squircle=0.12, x_offset=0.082 * side,
        )

    # --- F. Chunky Stylized Urban Street Sneakers (z = 0.000 m exact flat sole!) ---
    for side, foot_tag in ((1.0, TAG_FOOT_L), (-1.0, TAG_FOOT_R)):
        fx = 0.088 * side
        # Chunky modern vulcanized street midsole (z = 0.000 .. 0.036 m)
        sole_spec = [
            (0.000, -0.045, 0.049, 0.118, 0.082, 0.005, 0.08, MAT_SOLE),
            (0.016, -0.046, 0.054, 0.125, 0.086, 0.005, 0.08, MAT_SOLE),
            (0.036, -0.044, 0.052, 0.120, 0.083, 0.004, 0.08, MAT_SOLE),
        ]
        add_z_loft(bm, sole_spec, n_seg=10, mat_idx=MAT_SOLE, tag_layer=tag_layer, tag_id=foot_tag, squircle=0.34, x_offset=fx)
        # Sculpted sneaker upper + padded ankle collar
        upper_spec = [
            (0.034, -0.042, 0.050, 0.116, 0.080, 0.003, 0.08, MAT_SHOES),
            (0.062, -0.030, 0.048, 0.096, 0.074, 0.002, 0.08, MAT_SHOES),
            (0.092, -0.006, 0.047, 0.064, 0.062, 0.000, 0.05, MAT_SHOES),
            (0.116,  0.006, 0.048, 0.052, 0.052, 0.000, 0.02, MAT_SOLE),  # crisp white sneaker collar!
        ]
        add_z_loft(bm, upper_spec, n_seg=9, mat_idx=MAT_SHOES, tag_layer=tag_layer, tag_id=foot_tag, squircle=0.22, x_offset=fx)
        # Crisp white lace-tongue accent panel on front vamp
        add_sculpted_box(
            bm, center=Vector((fx, -0.072, 0.082)), size_xyz=(0.036, 0.056, 0.026),
            bevel=0.006, mat_idx=MAT_SOLE, rot_mat=Matrix.Rotation(math.radians(34.0), 3, "X"),
            tag_layer=tag_layer, tag_id=foot_tag, simple_bevel=True,
        )
        # Sculpted heel counter stabilizer & woven heel pull-tab (flagship sneaker craft)
        add_sculpted_box(
            bm, center=Vector((fx, 0.046, 0.056)), size_xyz=(0.062, 0.022, 0.042),
            bevel=0.004, mat_idx=MAT_SOLE, rot_mat=Matrix.Rotation(math.radians(-10.0), 3, "X"),
            tag_layer=tag_layer, tag_id=foot_tag, simple_bevel=True,
        )
        add_sculpted_box(
            bm, center=Vector((fx, 0.054, 0.108)), size_xyz=(0.018, 0.018, 0.030),
            bevel=0.003, mat_idx=MAT_SHOES, rot_mat=Matrix.Rotation(math.radians(-22.0), 3, "X"),
            tag_layer=tag_layer, tag_id=foot_tag, simple_bevel=True,
        )

    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.verts.ensure_lookup_table()
    vert_tags = {v.index: tag_map.get(v[tag_layer], "torso") for v in bm.verts}

    body_obj = finalize_mesh_object(
        "Body_Base", bm, mat_list,
        bake_ao=True, ao_min=0.82, ao_samples=24, ao_dist=0.20, auto_uv=True,
    )
    eye_obj = build_trainer_eyes(mats["Mat_Trainer_Eyes"], eye_l_pos)
    return body_obj, eye_obj, vert_tags


def build_trainer_eyes(eye_mat: bpy.types.Material, eye_center_l: Vector) -> bpy.types.Object:
    """Watertight contoured cornea lenses sitting cleanly inside recessed orbits."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    side_layer = bm.verts.layers.int.new("eye_side")
    ldx = bm.verts.layers.float.new("ldx")
    ldy = bm.verts.layers.float.new("ldy")
    ldz = bm.verts.layers.float.new("ldz")

    rx, ry, rz = 0.0195, 0.0145, 0.0165
    yaw_rad = math.radians(12.0)
    pitch_rad = math.radians(-2.0)

    for side in (1, -1):
        center = Vector((eye_center_l.x * side, eye_center_l.y + 0.001, eye_center_l.z))
        rot = Euler((pitch_rad, 0.0, yaw_rad * side), "XYZ").to_matrix().to_4x4()
        ret = bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=5, radius=1.0)
        for v in ret["verts"]:
            d = v.co.normalized()
            v[side_layer] = side
            v[ldx], v[ldy], v[ldz] = d.x, d.y, d.z
            ry_eff = ry if d.y <= 0.0 else ry * 0.38
            z_off = 0.08 * (d.x * side) * rz
            v.co = center + (rot @ Vector((d.x * rx, d.y * ry_eff, d.z * rz + z_off)))

    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

    for f in bm.faces:
        side = f.verts[0][side_layer]
        avg_ldy = sum(v[ldy] for v in f.verts) / len(f.verts)
        is_front = avg_ldy <= 0.0
        cx = 0.25 if side > 0 else 0.75
        cy = 0.54 if is_front else 0.12
        rad = 0.185 if is_front else 0.09
        for loop in f.loops:
            v = loop.vert
            x, y, z = v[ldx], v[ldy], v[ldz]
            t = clamp(((y + 1.0) if is_front else (1.0 - y)) * 0.5, 0.0, 1.0)
            r_xy = math.hypot(x, z)
            r_target = math.sqrt(clamp(2.0 * t, 0.0, 1.0))
            sc = (r_target / r_xy) if r_xy > 1e-5 else 0.0
            loop[uv_layer].uv = (clamp(cx + x * sc * rad, 0.01, 0.99), clamp(cy + z * sc * rad, 0.01, 0.99))

    mesh = bpy.data.meshes.new("Mesh_Eyes")
    bm.to_mesh(mesh)
    bm.free()

    mesh.materials.append(eye_mat)
    for p in mesh.polygons:
        p.use_smooth = True

    col_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = col_attr
    mesh.color_attributes.render_color_index = 0
    col_attr.data.foreach_set("color", np.ones(len(mesh.loops) * 4, dtype=np.float32))

    eye_obj = bpy.data.objects.new("Mesh_Eyes", mesh)
    bpy.context.scene.collection.objects.link(eye_obj)
    return eye_obj


# ---------------------------------------------------------------------------
# 2. Iconic Crossbody Leica-Style Optical Scanner (3 Named Meshes)
# ---------------------------------------------------------------------------

def build_leica_scanner(
    mats: Dict[str, bpy.types.Material],
) -> Tuple[bpy.types.Object, bpy.types.Object, bpy.types.Object]:
    """
    Authentic Leica M-style optical scanner hanging snugly on a smooth flat crossbody strap:
      - `Mesh_Scanner_Body`: stadium rangefinder body, stepped silver top deck, vulcanite wrap,
                             hot-shoe, shutter dial & button, rewind dial, optical viewfinder,
                             glowing amber rangefinder window, metallic strap lugs
      - `Mesh_Scanner_Lens`: multi-stepped machined lens barrel, knurled grip ring, sapphire glass
      - `Mesh_Scanner_Strap`: smooth body-hugging flat leather strap curving seamlessly over the
                              left shoulder across chest & back into both camera lugs!
    """
    cam_rot = Euler(tuple(math.radians(a) for a in SCANNER_ROT_DEG), "XYZ").to_matrix()
    cam_pos = SCANNER_POS.copy()

    # --- A. Mesh_Scanner_Body (~350 tris) ---
    body_mats = [
        mats["Mat_Scanner_Body"],    # 0
        mats["Mat_Scanner_Accent"],  # 1
        mats["Mat_Scanner_Lens"],    # 2
        mats["Mat_Scanner_Amber"],   # 3
    ]
    bm_body = bmesh.new()

    add_stadium_stack(
        bm_body,
        center=cam_pos,
        rot_mat=cam_rot,
        half_straight=0.060,
        end_segs=4,
        levels=[
            (-0.047, 0.019, -0.002, 0),  # bottom baseplate bevel
            (-0.043, 0.022,  0.000, 0),  # metallic bottom plate
            (-0.035, 0.022,  0.000, 1),  # vulcanite leatherette wrap
            ( 0.020, 0.022,  0.000, 1),  # vulcanite top
            ( 0.022, 0.0225, 0.0005, 0), # stepped metallic top deck
            ( 0.044, 0.0225, 0.0005, 0), # top plate wall
            ( 0.047, 0.0195, -0.002, 0), # top deck chamfer
        ],
        smooth=False,
    )

    # Top deck hot-shoe mount
    add_sculpted_box(
        bm_body, center=cam_pos + (cam_rot @ Vector((0.0, 0.0, 0.051))),
        size_xyz=(0.040, 0.024, 0.009), bevel=0.002, mat_idx=0, rot_mat=cam_rot, smooth=False, simple_bevel=True,
    )
    # Shutter speed dial, raised shutter release button, and left ISO/rewind dial
    dial_rot = cam_rot @ Matrix.Rotation(math.radians(-90.0), 3, "X")
    add_lathe_stack(
        bm_body, origin=cam_pos + (cam_rot @ Vector((-0.037, -0.002, 0.046))), rot_mat=dial_rot, n_seg=8,
        axis_profiles=[(0.0, 0.0115, 0), (-0.007, 0.0115, 1), (-0.009, 0.010, 0)], smooth=False,
    )
    add_lathe_stack(
        bm_body, origin=cam_pos + (cam_rot @ Vector((-0.061, -0.003, 0.046))), rot_mat=dial_rot, n_seg=6,
        axis_profiles=[(0.0, 0.0075, 0), (-0.008, 0.0068, 0), (-0.013, 0.0046, 3)], smooth=False,
    )
    add_lathe_stack(
        bm_body, origin=cam_pos + (cam_rot @ Vector((0.054, -0.001, 0.046))), rot_mat=dial_rot, n_seg=8,
        axis_profiles=[(0.0, 0.011, 0), (-0.009, 0.010, 1)], smooth=False,
    )

    # Front optical viewfinder, glowing amber Scanmon rangefinder window, and Leica emblem dot
    add_sculpted_box(
        bm_body, center=cam_pos + (cam_rot @ Vector((0.046, -0.0225, 0.033))),
        size_xyz=(0.025, 0.0055, 0.016), bevel=0.001, mat_idx=2, rot_mat=cam_rot, smooth=False, simple_bevel=True,
    )
    add_sculpted_box(
        bm_body, center=cam_pos + (cam_rot @ Vector((0.010, -0.0230, 0.033))),
        size_xyz=(0.030, 0.0060, 0.014), bevel=0.001, mat_idx=3, rot_mat=cam_rot, smooth=False, simple_bevel=True,
    )
    add_sculpted_box(
        bm_body, center=cam_pos + (cam_rot @ Vector((-0.050, -0.0225, 0.033))),
        size_xyz=(0.011, 0.005, 0.011), bevel=0.002, mat_idx=3, rot_mat=cam_rot, smooth=False, simple_bevel=True,
    )
    # Metallic strap lugs
    for sx in (1.0, -1.0):
        add_sculpted_box(
            bm_body, center=cam_pos + (cam_rot @ Vector((0.084 * sx, 0.0, 0.025))),
            size_xyz=(0.010, 0.011, 0.013), bevel=0.002, mat_idx=0, rot_mat=cam_rot, smooth=False, simple_bevel=True,
        )

    scanner_body_obj = finalize_mesh_object(
        "Mesh_Scanner_Body", bm_body, body_mats,
        bake_ao=True, ao_min=0.84, ao_samples=18, ao_dist=0.10, auto_uv=True,
    )

    # --- B. Mesh_Scanner_Lens (~220 tris) ---
    lens_mats = [mats["Mat_Scanner_Body"], mats["Mat_Scanner_Accent"], mats["Mat_Scanner_Lens"]]
    bm_lens = bmesh.new()
    lens_origin = cam_pos + (cam_rot @ Vector((-0.004, -0.020, -0.007)))
    add_lathe_stack(
        bm_lens,
        origin=lens_origin,
        rot_mat=cam_rot,
        n_seg=14,
        axis_profiles=[
            ( 0.000, 0.0385, 0),  # chrome bayonet mount
            (-0.009, 0.0385, 0),  # silver mount step
            (-0.012, 0.0355, 1),  # matte black focus barrel
            (-0.026, 0.0365, 1),  # knurled focus grip
            (-0.029, 0.0340, 0),  # machined silver aperture ring
            (-0.038, 0.0330, 1),  # dark front bezel wall
            (-0.045, 0.0295, 1),  # lens hood lip
            (-0.038, 0.0240, 2),  # recessed sapphire optical glass rim
        ],
        cap_start_offset=0.002,
        cap_end_offset=-0.003,
        smooth=True,
    )
    scanner_lens_obj = finalize_mesh_object(
        "Mesh_Scanner_Lens", bm_lens, lens_mats,
        bake_ao=True, ao_min=0.84, ao_samples=18, ao_dist=0.08, auto_uv=True,
    )

    # --- C. Mesh_Scanner_Strap (Smooth Body-Hugging Flat Leather Ribbon, ~140 tris!) ---
    bm_strap = bmesh.new()
    lug_l = cam_pos + (cam_rot @ Vector(( 0.083, 0.002, 0.022)))
    lug_r = cam_pos + (cam_rot @ Vector((-0.083, 0.004, 0.018)))

    # Hugs the jacket contour smoothly within 5-10 mm across front chest, left shoulder, back & right hip
    # curving gently & flush right into both metallic Leica strap lugs!
    strap_ctrl = [
        lug_l,
        Vector(( 0.022, -0.145, 1.170)),  # front chest hugging jacket contour cleanly
        Vector(( 0.090, -0.130, 1.288)),  # upper-left front chest
        Vector(( 0.132, -0.056, 1.370)),  # left shoulder front crest (cleanly outside parka hood!)
        Vector(( 0.132,  0.044, 1.366)),  # left shoulder rear crest
        Vector(( 0.072,  0.132, 1.275)),  # upper-left back hugging jacket
        Vector((-0.036,  0.136, 1.185)),  # mid back diagonal
        Vector((-0.142,  0.114, 1.095)),  # lower-right back
        Vector((-0.184,  0.014, 1.064)),  # right waist side (hugs torso inside right arm!)
        Vector((-0.182, -0.092, 1.064)),  # right front-side flush glide into right lug
        lug_r,
    ]
    strap_smooth = sample_catmull_rom(strap_ctrl, samples_per_seg=2)
    add_body_ribbon(bm_strap, strap_smooth, width=0.024, thickness=0.0052, mat_idx=0)

    scanner_strap_obj = finalize_mesh_object(
        "Mesh_Scanner_Strap", bm_strap, [mats["Mat_Scanner_Accent"]],
        bake_ao=True, ao_min=0.84, ao_samples=16, ao_dist=0.12, auto_uv=True,
    )

    return scanner_body_obj, scanner_lens_obj, scanner_strap_obj


# ---------------------------------------------------------------------------
# 3. Five Modular Hair / Headgear Submeshes (Skinned 100% to `Head`)
# ---------------------------------------------------------------------------

def _add_skull_hair_cap(
    bm: bmesh.types.BMesh,
    mat_idx: int,
    z_top: float = 1.718,
    volume: float = 0.013,
    back_drop: float = 1.490,
    n_seg: int = 12,
    wave_amp: float = 0.0,
    wave_freq: int = 6,
) -> None:
    """Clean sculpted hair crown base wrapping cranium smoothly with watertight cap."""
    rings: List[List[bmesh.types.BMVert]] = []
    levels = [
        (0.00, 0.097 + volume * 0.7, 0.082, 0.116 + volume * 1.0, 1.622, back_drop,         0.012),
        (0.28, 0.106 + volume * 1.0, 0.100, 0.123 + volume * 1.1, 1.634, back_drop + 0.068, 0.009),
        (0.58, 0.106 + volume * 1.1, 0.108, 0.122 + volume * 1.0, 1.662, back_drop + 0.132, 0.007),
        (0.84, 0.088 + volume * 0.8, 0.092, 0.102 + volume * 0.8, z_top - 0.020, z_top - 0.026, 0.006),
    ]
    for t, rx, ry_f, ry_b, zf, zb, cy in levels:
        ring = []
        for k in range(n_seg):
            ang = 2.0 * math.pi * k / n_seg
            sa, ca = math.sin(ang), math.cos(ang)
            ry = ry_f if ca >= 0.0 else ry_b
            front_w = 0.5 * (ca + 1.0)
            z = lerp(zb, zf, smoothstep(0.16, 0.84, front_w))
            w_mod = 1.0 + wave_amp * math.sin(ang * wave_freq + t * 3.5) * (1.0 - t * 0.65)
            ring.append(bm.verts.new((sa * rx * w_mod, cy - ca * ry * w_mod, z)))
        rings.append(ring)

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = mat_idx
            f.smooth = True

    c_bot = bm.verts.new((0.0, 0.010, 1.565))
    c_top = bm.verts.new((0.0, 0.007, z_top))
    for k in range(n_seg):
        kn = (k + 1) % n_seg
        f1 = bm.faces.new((rings[0][kn], rings[0][k], c_bot))
        f1.material_index = mat_idx
        f1.smooth = True
        f2 = bm.faces.new((rings[-1][k], rings[-1][kn], c_top))
        f2.material_index = mat_idx
        f2.smooth = True


def build_all_hair_meshes(mats: Dict[str, bpy.types.Material]) -> Dict[str, bpy.types.Object]:
    hair_mats = [mats["Mat_Trainer_Hair"], mats["Mat_Trainer_Jacket_Accent"]]
    out: Dict[str, bpy.types.Object] = {}

    # ------------------------------------------------------------------
    # 1. Hair_Waves (Featured - Stylized Layered Blade-Ribbon Messy Waves!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    _add_skull_hair_cap(bm, mat_idx=0, z_top=1.720, volume=0.015, back_drop=1.486, n_seg=12, wave_amp=0.045, wave_freq=6)

    # Stylized flat-ribbon tapered wave locks framing forehead, temples, cheeks & nape (ZERO tube look!)
    wave_blades = [
        # Swept left forehead fringe lock (roots tucked smoothly INSIDE hair crown!)
        (
            [Vector((-0.018, -0.056, 1.688)), Vector((0.020, -0.106, 1.662)), Vector((0.058, -0.104, 1.616)), Vector((0.072, -0.092, 1.588))],
            [0.032, 0.034, 0.024, 0.008], [0.016, 0.017, 0.014, 0.006],
        ),
        # Center-right dynamic anime brow sweep
        (
            [Vector((0.008, -0.052, 1.690)), Vector((-0.028, -0.109, 1.660)), Vector((-0.058, -0.103, 1.614)), Vector((-0.064, -0.092, 1.586))],
            [0.030, 0.032, 0.022, 0.008], [0.015, 0.016, 0.013, 0.006],
        ),
        # Center brow wispy hero accent tuft
        (
            [Vector((-0.003, -0.050, 1.692)), Vector((-0.010, -0.108, 1.664)), Vector((0.002, -0.114, 1.622)), Vector((0.010, -0.106, 1.596))],
            [0.022, 0.024, 0.016, 0.006], [0.013, 0.015, 0.011, 0.005],
        ),
        # Left cheek-framing layered wave
        (
            [Vector((0.070, -0.035, 1.668)), Vector((0.108, -0.050, 1.606)), Vector((0.112, -0.038, 1.544)), Vector((0.092, -0.028, 1.494))],
            [0.032, 0.034, 0.025, 0.008], [0.018, 0.019, 0.014, 0.006],
        ),
        # Right cheek-framing layered wave
        (
            [Vector((-0.070, -0.035, 1.668)), Vector((-0.108, -0.050, 1.606)), Vector((-0.112, -0.038, 1.544)), Vector((-0.092, -0.028, 1.494))],
            [0.032, 0.034, 0.025, 0.008], [0.018, 0.019, 0.014, 0.006],
        ),
        # Left & right back-side textured wave sweeps
        (
            [Vector((0.084, 0.042, 1.638)), Vector((0.110, 0.062, 1.564)), Vector((0.094, 0.072, 1.498)), Vector((0.072, 0.064, 1.462))],
            [0.034, 0.036, 0.026, 0.009], [0.018, 0.018, 0.014, 0.006],
        ),
        (
            [Vector((-0.084, 0.042, 1.638)), Vector((-0.110, 0.062, 1.564)), Vector((-0.094, 0.072, 1.498)), Vector((-0.072, 0.064, 1.462))],
            [0.034, 0.036, 0.026, 0.009], [0.018, 0.018, 0.014, 0.006],
        ),
        # Center nape layered wave tail
        (
            [Vector((0.000, 0.092, 1.604)), Vector((0.000, 0.122, 1.535)), Vector((0.006, 0.106, 1.476)), Vector((0.000, 0.084, 1.452))],
            [0.044, 0.046, 0.030, 0.010], [0.020, 0.020, 0.014, 0.006],
        ),
    ]
    for pts, ws, ds in wave_blades:
        add_hair_blade_lock(bm, pts, ws, ds, mat_idx=0)

    out["Hair_Waves"] = finalize_mesh_object(
        "Hair_Waves", bm, hair_mats, bake_ao=True, ao_min=0.78, ao_samples=18, ao_dist=0.14,
    )

    # ------------------------------------------------------------------
    # 2. Hair_Beanie (Ribbed Urban Fisherman Beanie + Blade Side Tufts!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    b_rot = Euler((math.radians(-15.0), 0.0, 0.0), "XYZ").to_matrix()
    b_origin = Vector((0.0, 0.010, 1.616))
    beanie_levels = [
        (-0.010, 0.097, 0.106, 0),
        (-0.006, 0.114, 0.123, 0),
        ( 0.022, 0.116, 0.125, 0),
        ( 0.036, 0.108, 0.116, 1),  # crisp accent knit rib band
        ( 0.044, 0.102, 0.111, 0),
        ( 0.080, 0.088, 0.097, 0),
        ( 0.099, 0.036, 0.040, 0),
    ]
    n_b = 14
    b_rings, b_mats = [], []
    for zl, rx, ry, mi in beanie_levels:
        ring = []
        for k in range(n_b):
            ang = 2.0 * math.pi * k / n_b
            rib = 1.0 + 0.022 * math.cos(ang * 7.0)
            local = Vector((math.sin(ang) * rx * rib, -math.cos(ang) * ry * rib, zl))
            ring.append(bm.verts.new(b_origin + (b_rot @ local)))
        b_rings.append(ring)
        b_mats.append(mi)

    for i in range(len(b_rings) - 1):
        r0, r1 = b_rings[i], b_rings[i + 1]
        for k in range(n_b):
            kn = (k + 1) % n_b
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = b_mats[i]
            f.smooth = True

    c_bot = bm.verts.new(b_origin + (b_rot @ Vector((0, 0, 0.004))))
    c_top = bm.verts.new(b_origin + (b_rot @ Vector((0, 0, 0.102))))
    for k in range(n_b):
        kn = (k + 1) % n_b
        bm.faces.new((b_rings[0][kn], b_rings[0][k], c_bot)).material_index = 0
        bm.faces.new((b_rings[-1][k], b_rings[-1][kn], c_top)).material_index = 0

    add_sculpted_box(
        bm, center=b_origin + (b_rot @ Vector((0.056, -0.112, 0.012))),
        size_xyz=(0.024, 0.008, 0.016), bevel=0.002, mat_idx=1,
        rot_mat=b_rot @ Matrix.Rotation(math.radians(-26.0), 3, "Z"), simple_bevel=True,
    )
    for side in (1.0, -1.0):
        add_hair_blade_lock(
            bm,
            [Vector((0.088 * side, -0.044, 1.614)), Vector((0.104 * side, -0.052, 1.568)), Vector((0.092 * side, -0.038, 1.516))],
            [0.024, 0.024, 0.008], [0.014, 0.014, 0.006], mat_idx=0,
        )
        add_hair_blade_lock(
            bm,
            [Vector((0.064 * side, 0.072, 1.578)), Vector((0.072 * side, 0.090, 1.518)), Vector((0.054 * side, 0.080, 1.472))],
            [0.032, 0.030, 0.010], [0.016, 0.015, 0.006], mat_idx=0,
        )

    out["Hair_Beanie"] = finalize_mesh_object(
        "Hair_Beanie", bm, hair_mats, bake_ao=True, ao_min=0.80, ao_samples=16, ao_dist=0.14,
    )

    # ------------------------------------------------------------------
    # 3. Hair_Cap (Structured 6-Panel Street Cap + Curved Brim + Back Hair!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    cap_rot = Euler((math.radians(-6.0), 0.0, 0.0), "XYZ").to_matrix()
    cap_origin = Vector((0.0, 0.006, 1.610))
    cap_levels = [
        (-0.004, 0.098, 0.108, 0),
        ( 0.005, 0.108, 0.118, 0),
        ( 0.046, 0.106, 0.118, 0),
        ( 0.084, 0.086, 0.098, 0),
        ( 0.106, 0.022, 0.024, 1),
    ]
    n_c = 12
    c_rings, c_mats = [], []
    for zl, rx, ry, mi in cap_levels:
        ring = []
        for k in range(n_c):
            ang = 2.0 * math.pi * k / n_c
            panel = 1.0 + 0.014 * abs(math.cos(ang * 3.0))
            local = Vector((math.sin(ang) * rx * panel, -math.cos(ang) * ry * panel, zl))
            ring.append(bm.verts.new(cap_origin + (cap_rot @ local)))
        c_rings.append(ring)
        c_mats.append(mi)

    for i in range(len(c_rings) - 1):
        r0, r1 = c_rings[i], c_rings[i + 1]
        for k in range(n_c):
            kn = (k + 1) % n_c
            f = bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = c_mats[i]
            f.smooth = True

    cb = bm.verts.new(cap_origin + (cap_rot @ Vector((0, 0, 0.005))))
    ct = bm.verts.new(cap_origin + (cap_rot @ Vector((0, 0, 0.110))))
    for k in range(n_c):
        kn = (k + 1) % n_c
        bm.faces.new((c_rings[0][kn], c_rings[0][k], cb)).material_index = 0
        bm.faces.new((c_rings[-1][k], c_rings[-1][kn], ct)).material_index = 1

    # Structured curved visor brim (5 spans across width, super clean!)
    brim_rows = []
    for y_out, width_s, z_drop, thick in [
        (-0.096, 0.098,  0.008, 0.006),
        (-0.146, 0.094,  0.002, 0.0055),
        (-0.184, 0.072, -0.007, 0.0045),
    ]:
        rt, rb = [], []
        for s_i in range(5):
            u = (s_i / 4.0) * 2.0 - 1.0
            arch = -0.015 * (u * u)
            yc = y_out + 0.022 * (u * u)
            rt.append(bm.verts.new(cap_origin + (cap_rot @ Vector((u * width_s, yc, z_drop + arch + thick)))))
            rb.append(bm.verts.new(cap_origin + (cap_rot @ Vector((u * width_s, yc, z_drop + arch)))))
        brim_rows.append((rt, rb))

    for r_i in range(len(brim_rows) - 1):
        t0, b0 = brim_rows[r_i]
        t1, b1 = brim_rows[r_i + 1]
        for s_i in range(4):
            f1 = bm.faces.new((t0[s_i], t0[s_i + 1], t1[s_i + 1], t1[s_i]))
            f1.material_index = 0
            f1.smooth = True
            f2 = bm.faces.new((b1[s_i], b1[s_i + 1], b0[s_i + 1], b0[s_i]))
            f2.material_index = 1
            f2.smooth = True
        for s_idx, flip in ((0, True), (4, False)):
            vs = (t0[s_idx], t1[s_idx], b1[s_idx], b0[s_idx])
            bm.faces.new(tuple(reversed(vs)) if flip else vs).material_index = 0
    for r_idx, flip in ((0, True), (-1, False)):
        tr, br = brim_rows[r_idx]
        for s_i in range(4):
            vs = (tr[s_i], br[s_i], br[s_i + 1], tr[s_i + 1])
            bm.faces.new(tuple(reversed(vs)) if flip else vs).material_index = 0

    add_sculpted_box(
        bm, center=cap_origin + (cap_rot @ Vector((0.0, -0.116, 0.044))),
        size_xyz=(0.030, 0.008, 0.020), bevel=0.002, mat_idx=1,
        rot_mat=cap_rot @ Matrix.Rotation(math.radians(10.0), 3, "X"), simple_bevel=True,
    )
    for side in (1.0, -1.0):
        add_hair_blade_lock(
            bm,
            [Vector((0.088 * side, -0.022, 1.610)), Vector((0.102 * side, -0.020, 1.558)), Vector((0.090 * side, -0.008, 1.505))],
            [0.022, 0.022, 0.008], [0.013, 0.013, 0.006], mat_idx=0,
        )
        add_hair_blade_lock(
            bm,
            [Vector((0.056 * side, 0.092, 1.594)), Vector((0.064 * side, 0.110, 1.532)), Vector((0.048 * side, 0.096, 1.474))],
            [0.034, 0.032, 0.010], [0.016, 0.016, 0.006], mat_idx=0,
        )
    add_hair_blade_lock(
        bm,
        [Vector((0.0, 0.104, 1.594)), Vector((0.0, 0.118, 1.528)), Vector((0.0, 0.098, 1.466))],
        [0.044, 0.042, 0.012], [0.018, 0.018, 0.006], mat_idx=0,
    )

    out["Hair_Cap"] = finalize_mesh_object(
        "Hair_Cap", bm, hair_mats, bake_ao=True, ao_min=0.80, ao_samples=16, ao_dist=0.14,
    )

    # ------------------------------------------------------------------
    # 4. Hair_Bob (Sleek Architectural Chin-Length Bob!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    _add_skull_hair_cap(bm, mat_idx=0, z_top=1.718, volume=0.014, back_drop=1.454, n_seg=12, wave_amp=0.010, wave_freq=4)

    add_hair_blade_lock(
        bm,
        [Vector((-0.048, -0.068, 1.690)), Vector((0.012, -0.109, 1.654)), Vector((0.072, -0.096, 1.612)), Vector((0.094, -0.064, 1.578))],
        [0.030, 0.034, 0.026, 0.010], [0.016, 0.016, 0.014, 0.006], mat_idx=0,
    )
    add_hair_blade_lock(
        bm,
        [Vector((-0.056, -0.062, 1.682)), Vector((-0.090, -0.076, 1.622)), Vector((-0.102, -0.054, 1.556))],
        [0.024, 0.026, 0.010], [0.014, 0.014, 0.006], mat_idx=0,
    )
    for side in (1.0, -1.0):
        add_hair_blade_lock(
            bm,
            [Vector((0.086 * side, -0.015, 1.664)), Vector((0.118 * side, -0.022, 1.582)), Vector((0.114 * side, -0.018, 1.500)), Vector((0.084 * side, -0.014, 1.450))],
            [0.046, 0.054, 0.050, 0.022], [0.024, 0.028, 0.024, 0.012], mat_idx=0,
        )
        add_hair_blade_lock(
            bm,
            [Vector((0.068 * side, 0.074, 1.640)), Vector((0.094 * side, 0.098, 1.552)), Vector((0.076 * side, 0.088, 1.458))],
            [0.042, 0.044, 0.024], [0.022, 0.022, 0.012], mat_idx=0,
        )

    out["Hair_Bob"] = finalize_mesh_object(
        "Hair_Bob", bm, hair_mats, bake_ao=True, ao_min=0.78, ao_samples=16, ao_dist=0.14,
    )

    # ------------------------------------------------------------------
    # 5. Hair_Ponytail (Swept-Back Crown + Hair Tie + Dynamic High Ponytail!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    _add_skull_hair_cap(bm, mat_idx=0, z_top=1.716, volume=0.010, back_drop=1.506, n_seg=12, wave_amp=0.014, wave_freq=6)

    for side in (1.0, -1.0):
        add_hair_blade_lock(
            bm,
            [Vector((0.064 * side, -0.078, 1.656)), Vector((0.088 * side, -0.072, 1.602)), Vector((0.084 * side, -0.054, 1.546))],
            [0.018, 0.016, 0.006], [0.010, 0.010, 0.005], mat_idx=0,
        )

    tie_origin = Vector((0.0, 0.114, 1.662))
    tie_rot = Euler((math.radians(-48.0), 0.0, 0.0), "XYZ").to_matrix()
    add_lathe_stack(
        bm, origin=tie_origin, rot_mat=tie_rot, n_seg=8,
        axis_profiles=[(0.005, 0.022, 1), (0.0, 0.029, 1), (-0.011, 0.029, 1), (-0.016, 0.022, 1)],
        smooth=True,
    )

    pt_centers = [
        Vector((0.000, 0.118, 1.666)),
        Vector((0.000, 0.156, 1.696)),  # dynamic crest reaching exact 1.720 m!
        Vector((0.000, 0.194, 1.662)),
        Vector((0.004, 0.214, 1.590)),
        Vector((0.006, 0.204, 1.506)),
        Vector((0.000, 0.180, 1.430)),
    ]
    pt_rads = [(0.021, 0.021), (0.030, 0.024), (0.036, 0.028), (0.032, 0.025), (0.022, 0.017), (0.008, 0.007)]
    add_curved_tube(bm, pt_centers, pt_rads, n_seg=7, mat_idx=0, ref_up=Vector((0, 0, 1)), end_tip_len=2.2)

    out["Hair_Ponytail"] = finalize_mesh_object(
        "Hair_Ponytail", bm, hair_mats, bake_ao=True, ao_min=0.78, ao_samples=16, ao_dist=0.14,
    )

    return out


# ---------------------------------------------------------------------------
# 4. Five Modular Jacket / Outfit Silhouettes (Smooth Rounded Shoulders!)
# ---------------------------------------------------------------------------

def _add_jacket_sleeves(
    bm: bmesh.types.BMesh,
    tag_layer,
    tag_l: int,
    tag_r: int,
    mat_sleeve: int,
    mat_cuff: int,
    fullness: float = 1.0,
    rib_cuff: bool = True,
    cuff_flare: float = 0.0,
    n_seg: int = 7,
) -> None:
    """
    Smooth drop-shoulder sculpted jacket sleeves seamlessly emerging from the rounded shoulder slope
    (ZERO boxy shoulder shelf!) and cleanly covering `Body_Base` fitted sleeves!
    """
    for side, tag_id in ((1.0, tag_l), (-1.0, tag_r)):
        pts = [
            Vector((0.116 * side,  0.000, 1.324)),  # tucked deep & flush inside rounded torso shoulder
            Vector((0.158 * side,  0.002, 1.308)),  # seamless rounded shoulder curve covering base sleeve!
            Vector((0.185 * side,  0.005, 1.264)),  # organic deltoid taper
            Vector((0.200 * side,  0.007, 1.192)),  # mid upper sleeve
            Vector((0.214 * side,  0.010, 1.110)),  # elbow
            Vector((0.232 * side, -0.005, 1.000)),  # forearm sleeve
            Vector((0.242 * side, -0.017, 0.928)),  # cuff start
            Vector((0.245 * side, -0.020, 0.898)),  # cuff end
        ]
        f = fullness
        rads = [
            (0.046 * f, 0.048 * f),
            (0.054 * f, 0.055 * f),
            (0.054 * f, 0.053 * f),
            (0.049 * f, 0.048 * f),
            (0.046 * f, 0.046 * f),
            (0.043 * f, 0.043 * f),
            ((0.034 if rib_cuff else 0.041 + cuff_flare), (0.034 if rib_cuff else 0.041 + cuff_flare)),
            ((0.032 if rib_cuff else 0.040 + cuff_flare), (0.032 if rib_cuff else 0.040 + cuff_flare)),
        ]
        add_curved_tube(
            bm, pts, rads, n_seg=n_seg, mat_idx=mat_sleeve,
            tag_layer=tag_layer, tag_id=tag_id,
            ref_up=Vector((0, -1, 0)),
            per_ring_mats=[mat_sleeve, mat_sleeve, mat_sleeve, mat_sleeve, mat_sleeve, mat_cuff, mat_cuff],
        )


def build_all_outfit_meshes(
    mats: Dict[str, bpy.types.Material],
) -> Tuple[Dict[str, bpy.types.Object], Dict[str, Dict[int, str]]]:
    outfit_mats = [mats["Mat_Trainer_Jacket_Primary"], mats["Mat_Trainer_Jacket_Accent"]]
    out_objs: Dict[str, bpy.types.Object] = {}
    out_tags: Dict[str, Dict[int, str]] = {}

    TAG_TORSO, TAG_ARM_L, TAG_ARM_R = 1, 2, 3
    TAG_MAP = {TAG_TORSO: "torso", TAG_ARM_L: "arm_l", TAG_ARM_R: "arm_r"}

    def finish_outfit(name: str, bm: bmesh.types.BMesh, tag_layer) -> None:
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.verts.ensure_lookup_table()
        vtags = {v.index: TAG_MAP.get(v[tag_layer], "torso") for v in bm.verts}
        obj = finalize_mesh_object(
            name, bm, outfit_mats, bake_ao=True, ao_min=0.80, ao_samples=18, ao_dist=0.16,
        )
        out_objs[name] = obj
        out_tags[name] = vtags

    # ------------------------------------------------------------------
    # 1. Outfit_Parka (Featured - Urban Field Parka w/ Rounded Shoulders, Hood & Pockets!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    tl = bm.verts.layers.int.new("part_tag")
    parka_torso = [
        (0.815,  0.004, 0.178, 0.126, 0.134, 0.0, 0.02, 0),
        (0.945,  0.002, 0.168, 0.118, 0.122, 0.0, 0.02, 0),
        (1.090, -0.001, 0.174, 0.122, 0.120, 0.0, 0.02, 0),
        (1.235, -0.003, 0.184, 0.124, 0.118, 0.0, 0.03, 0),
        (1.318, -0.001, 0.172, 0.110, 0.106, 0.0, 0.03, 0),  # smooth rounded drop-shoulder slope!
        (1.368,  0.002, 0.122, 0.088, 0.090, 0.0, 0.02, 0),
        (1.408,  0.003, 0.086, 0.078, 0.084, 0.0, 0.00, 1),  # contrast storm collar trim
    ]
    add_z_loft(bm, parka_torso, n_seg=10, mat_idx=0, tag_layer=tl, tag_id=TAG_TORSO, squircle=0.22)

    # Draped sculpted hood resting cleanly at neck/upper back (inside left strap path!)
    hood_pts = [
        Vector(( 0.068, -0.078, 1.384)),
        Vector(( 0.096, -0.012, 1.384)),
        Vector(( 0.088,  0.092, 1.368)),
        Vector(( 0.000,  0.132, 1.342)),
        Vector((-0.088,  0.092, 1.368)),
        Vector((-0.096, -0.012, 1.384)),
        Vector((-0.068, -0.078, 1.384)),
    ]
    hood_rads = [(0.020, 0.022), (0.025, 0.028), (0.028, 0.036), (0.030, 0.042), (0.028, 0.036), (0.025, 0.028), (0.020, 0.022)]
    add_curved_tube(bm, hood_pts, hood_rads, n_seg=6, mat_idx=0, tag_layer=tl, tag_id=TAG_TORSO, ref_up=Vector((0, 0, 1)))
    # Cream hood inner lining lip
    hood_in = [
        Vector((0.064, -0.070, 1.400)), Vector((0.078, 0.004, 1.402)), Vector((0.058, 0.084, 1.394)),
        Vector((0.000, 0.106, 1.386)), Vector((-0.058, 0.084, 1.394)), Vector((-0.078, 0.004, 1.402)), Vector((-0.064, -0.070, 1.400)),
    ]
    add_curved_tube(bm, hood_in, [(0.010, 0.012)] * 7, n_seg=4, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, ref_up=Vector((0, 0, 1)))

    # Storm front placket + lower boxy field patch pockets & flaps + tailored lapels + explorer back utility pack!
    add_sculpted_box(
        bm, center=Vector((0.0, -0.123, 1.095)), size_xyz=(0.030, 0.016, 0.550),
        bevel=0.003, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    # Tailored storm collar stand-lapels hugging the neckline flush (editorial parka polish)
    for side in (1.0, -1.0):
        add_sculpted_box(
            bm, center=Vector((0.048 * side, -0.095, 1.340)), size_xyz=(0.056, 0.018, 0.072),
            bevel=0.004, mat_idx=0,
            rot_mat=Matrix.Rotation(math.radians(-26.0 * side), 3, "Z") @ Matrix.Rotation(math.radians(24.0), 3, "X"),
            tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )
    for side in (1.0, -1.0):
        add_sculpted_box(
            bm, center=Vector((0.086 * side, -0.120, 0.902)), size_xyz=(0.074, 0.022, 0.088),
            bevel=0.004, mat_idx=0, rot_mat=Matrix.Rotation(math.radians(-14.0 * side), 3, "Z"),
            tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )
        add_sculpted_box(
            bm, center=Vector((0.087 * side, -0.126, 0.946)), size_xyz=(0.076, 0.018, 0.020),
            bevel=0.003, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(-14.0 * side), 3, "Z"),
            tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )
    # Sculpted rear storm-yoke capelet & lower-back field explorer waist-pouch (sits cleanly below Leica strap for rich 3rd-person back silhouette!)
    add_sculpted_box(
        bm, center=Vector((0.0, 0.118, 1.288)), size_xyz=(0.245, 0.026, 0.072),
        bevel=0.005, mat_idx=0, rot_mat=Matrix.Rotation(math.radians(-10.0), 3, "X"),
        tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    add_sculpted_box(
        bm, center=Vector((0.0, 0.148, 0.968)), size_xyz=(0.215, 0.064, 0.135),
        bevel=0.010, mat_idx=0, rot_mat=Matrix.Rotation(math.radians(6.0), 3, "X"),
        tag_layer=tl, tag_id=TAG_TORSO,
    )
    add_sculpted_box(
        bm, center=Vector((0.0, 0.162, 1.032)), size_xyz=(0.220, 0.048, 0.036),
        bevel=0.005, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(10.0), 3, "X"),
        tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    for side in (1.0, -1.0):
        add_sculpted_box(
            bm, center=Vector((0.068 * side, 0.184, 0.992)), size_xyz=(0.022, 0.014, 0.088),
            bevel=0.003, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )
    # Parka lower fishtail back hem panels flowing flush from coat hem
    for side in (1.0, -1.0):
        add_sculpted_box(
            bm, center=Vector((0.068 * side, 0.114, 0.804)), size_xyz=(0.106, 0.020, 0.058),
            bevel=0.004, mat_idx=0,
            rot_mat=Matrix.Rotation(math.radians(10.0 * side), 3, "Z") @ Matrix.Rotation(math.radians(-12.0), 3, "X"),
            tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )

    _add_jacket_sleeves(bm, tl, TAG_ARM_L, TAG_ARM_R, mat_sleeve=0, mat_cuff=1, fullness=1.05, rib_cuff=False, cuff_flare=0.002, n_seg=7)
    finish_outfit("Outfit_Parka", bm, tl)

    # ------------------------------------------------------------------
    # 2. Outfit_Bomber (Cropped Street Flight Bomber w/ Ribbed Collar/Waist/Cuffs!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    tl = bm.verts.layers.int.new("part_tag")
    bomber_torso = [
        (0.905,  0.003, 0.156, 0.106, 0.110, 0.0, 0.02, 1),  # ribbed waistband
        (0.955,  0.002, 0.164, 0.114, 0.116, 0.0, 0.02, 0),  # blouson start
        (1.045, -0.002, 0.186, 0.128, 0.126, 0.0, 0.02, 0),  # flight bomber puff
        (1.205, -0.004, 0.190, 0.128, 0.122, 0.0, 0.02, 0),  # broad chest
        (1.312, -0.001, 0.172, 0.110, 0.106, 0.0, 0.03, 0),  # smooth rounded shoulders!
        (1.365,  0.003, 0.120, 0.086, 0.088, 0.0, 0.02, 1),  # ribbed collar base
        (1.402,  0.003, 0.082, 0.076, 0.078, 0.0, 0.00, 1),  # ribbed collar top
    ]
    add_z_loft(bm, bomber_torso, n_seg=10, mat_idx=0, tag_layer=tl, tag_id=TAG_TORSO, squircle=0.18)

    add_sculpted_box(
        bm, center=Vector((0.0, -0.128, 1.135)), size_xyz=(0.022, 0.014, 0.445),
        bevel=0.003, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    add_sculpted_box(
        bm, center=Vector((0.236, 0.006, 1.215)), size_xyz=(0.018, 0.042, 0.066),
        bevel=0.003, mat_idx=1, tag_layer=tl, tag_id=TAG_ARM_L, simple_bevel=True,
    )
    _add_jacket_sleeves(bm, tl, TAG_ARM_L, TAG_ARM_R, mat_sleeve=0, mat_cuff=1, fullness=1.12, rib_cuff=True, n_seg=7)
    finish_outfit("Outfit_Bomber", bm, tl)

    # ------------------------------------------------------------------
    # 3. Outfit_Trench (Tailored London Cropped Mac / Trench Coat w/ Lapels!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    tl = bm.verts.layers.int.new("part_tag")
    trench_torso = [
        (0.790,  0.005, 0.194, 0.146, 0.152, 0.0, 0.02, 0),  # chic tailored cropped mac hem (zero thigh poke!)
        (0.865,  0.004, 0.182, 0.132, 0.138, 0.0, 0.02, 0),
        (0.935,  0.003, 0.160, 0.112, 0.118, 0.0, 0.02, 1),  # sculpted trench waist belt!
        (0.978,  0.002, 0.164, 0.114, 0.118, 0.0, 0.02, 0),
        (1.160, -0.003, 0.178, 0.120, 0.116, 0.0, 0.02, 0),
        (1.312, -0.001, 0.168, 0.106, 0.104, 0.0, 0.03, 0),  # smooth tailored shoulder slope
        (1.368,  0.003, 0.118, 0.084, 0.088, 0.0, 0.02, 0),
        (1.404,  0.003, 0.082, 0.074, 0.080, 0.0, 0.00, 0),
    ]
    add_z_loft(bm, trench_torso, n_seg=10, mat_idx=0, tag_layer=tl, tag_id=TAG_TORSO, squircle=0.16)

    for side in (1.0, -1.0):
        lapel_pts = [
            Vector((0.016 * side, -0.122, 1.125)),
            Vector((0.066 * side, -0.124, 1.248)),
            Vector((0.080 * side, -0.098, 1.352)),
            Vector((0.058 * side,  0.016, 1.388)),
            Vector((0.000,         0.084, 1.392)),
        ]
        add_curved_tube(
            bm, lapel_pts, [(0.012, 0.011), (0.022, 0.014), (0.020, 0.014), (0.016, 0.012), (0.014, 0.011)],
            n_seg=4, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, ref_up=Vector((0, -1, 0)),
        )
    add_sculpted_box(
        bm, center=Vector((0.0, -0.116, 0.956)), size_xyz=(0.042, 0.016, 0.044),
        bevel=0.003, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    _add_jacket_sleeves(bm, tl, TAG_ARM_L, TAG_ARM_R, mat_sleeve=0, mat_cuff=1, fullness=0.98, rib_cuff=False, n_seg=7)
    finish_outfit("Outfit_Trench", bm, tl)

    # ------------------------------------------------------------------
    # 4. Outfit_TechVest (Tokyo/Seoul Utility Vest over Fitted Long-Sleeve Base!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    tl = bm.verts.layers.int.new("part_tag")
    vest_torso = [
        (0.900,  0.003, 0.162, 0.112, 0.118, 0.0, 0.02, 0),
        (1.010,  0.001, 0.160, 0.112, 0.114, 0.0, 0.02, 0),
        (1.165, -0.002, 0.164, 0.116, 0.114, 0.0, 0.02, 0),
        (1.275, -0.002, 0.154, 0.108, 0.106, 0.0, 0.04, 0),  # crisp sleeveless armhole cut!
        (1.348,  0.002, 0.136, 0.090, 0.090, 0.0, 0.03, 0),
        (1.384,  0.003, 0.086, 0.078, 0.082, 0.0, 0.00, 0),
        (1.420,  0.003, 0.080, 0.074, 0.078, 0.0, 0.00, 1),  # high tech stand collar
    ]
    add_z_loft(bm, vest_torso, n_seg=10, mat_idx=0, tag_layer=tl, tag_id=TAG_TORSO, squircle=0.28)

    add_sculpted_box(
        bm, center=Vector((0.012, -0.118, 1.140)), size_xyz=(0.022, 0.014, 0.485),
        bevel=0.003, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    for side in (1.0, -1.0):
        add_sculpted_box(
            bm, center=Vector((0.084 * side, -0.114, 0.968)), size_xyz=(0.072, 0.026, 0.086),
            bevel=0.004, mat_idx=0, rot_mat=Matrix.Rotation(math.radians(-14.0 * side), 3, "Z"),
            tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )
        add_sculpted_box(
            bm, center=Vector((0.084 * side, -0.122, 1.006)), size_xyz=(0.074, 0.016, 0.015),
            bevel=0.003, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(-14.0 * side), 3, "Z"),
            tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )
    add_sculpted_box(
        bm, center=Vector((0.072, -0.116, 1.195)), size_xyz=(0.062, 0.022, 0.070),
        bevel=0.003, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(-12.0), 3, "Z"),
        tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    add_sculpted_box(
        bm, center=Vector((0.0, 0.120, 1.090)), size_xyz=(0.150, 0.024, 0.140),
        bevel=0.005, mat_idx=0, tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    finish_outfit("Outfit_TechVest", bm, tl)

    # ------------------------------------------------------------------
    # 5. Outfit_Varsity (NYC/Hongdae Contrast-Sleeve Studio Varsity Jacket!)
    # ------------------------------------------------------------------
    bm = bmesh.new()
    tl = bm.verts.layers.int.new("part_tag")
    varsity_torso = [
        (0.900,  0.003, 0.158, 0.108, 0.114, 0.0, 0.02, 1),  # striped ribbed hem
        (0.948,  0.002, 0.170, 0.116, 0.120, 0.0, 0.02, 0),
        (1.095, -0.001, 0.178, 0.122, 0.122, 0.0, 0.02, 0),
        (1.235, -0.003, 0.186, 0.124, 0.120, 0.0, 0.02, 0),
        (1.315, -0.001, 0.170, 0.108, 0.104, 0.0, 0.03, 0),  # rounded shoulders!
        (1.368,  0.003, 0.120, 0.086, 0.088, 0.0, 0.02, 1),  # contrast shawl collar
        (1.402,  0.003, 0.084, 0.078, 0.080, 0.0, 0.00, 1),
    ]
    add_z_loft(bm, varsity_torso, n_seg=10, mat_idx=0, tag_layer=tl, tag_id=TAG_TORSO, squircle=0.20)

    add_sculpted_box(
        bm, center=Vector((0.0, -0.122, 1.135)), size_xyz=(0.024, 0.014, 0.460),
        bevel=0.003, mat_idx=1, tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    add_sculpted_box(
        bm, center=Vector((0.076, -0.122, 1.212)), size_xyz=(0.042, 0.012, 0.046),
        bevel=0.003, mat_idx=1, rot_mat=Matrix.Rotation(math.radians(-14.0), 3, "Z"),
        tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
    )
    for side in (1.0, -1.0):
        add_sculpted_box(
            bm, center=Vector((0.090 * side, -0.118, 1.005)), size_xyz=(0.016, 0.014, 0.074),
            bevel=0.002, mat_idx=1,
            rot_mat=Matrix.Rotation(math.radians(-16.0 * side), 3, "Z") @ Matrix.Rotation(math.radians(22.0 * side), 3, "Y"),
            tag_layer=tl, tag_id=TAG_TORSO, simple_bevel=True,
        )
    _add_jacket_sleeves(bm, tl, TAG_ARM_L, TAG_ARM_R, mat_sleeve=1, mat_cuff=0, fullness=1.06, rib_cuff=True, n_seg=7)
    finish_outfit("Outfit_Varsity", bm, tl)

    return out_objs, out_tags


# ---------------------------------------------------------------------------
# 5. 22-Bone Humanoid Armature & Clean Anatomically-Isolated Smooth Skinning
# ---------------------------------------------------------------------------

def build_trainer_armature() -> Tuple[bpy.types.Object, Dict[str, Tuple[Vector, Vector, float, str]]]:
    bone_specs = [
        ("Root",          None,          Vector(( 0.000,  0.000, 0.000)), Vector(( 0.000,  0.000, 0.160)), False, Vector((0, -1, 0)), 0.10, "root"),
        ("Pelvis",        "Root",        Vector(( 0.000,  0.004, 0.895)), Vector(( 0.000,  0.002, 1.015)), True,  Vector((0, -1, 0)), 0.13, "torso"),
        ("Spine",         "Pelvis",      Vector(( 0.000,  0.002, 1.015)), Vector(( 0.000, -0.001, 1.165)), True,  Vector((0, -1, 0)), 0.13, "torso"),
        ("Chest",         "Spine",       Vector(( 0.000, -0.001, 1.165)), Vector(( 0.000,  0.002, 1.385)), True,  Vector((0, -1, 0)), 0.15, "torso"),
        ("Neck",          "Chest",       Vector(( 0.000,  0.002, 1.385)), Vector(( 0.000,  0.000, 1.468)), True,  Vector((0, -1, 0)), 0.06, "neck"),
        ("Head",          "Neck",        Vector(( 0.000,  0.000, 1.468)), Vector(( 0.000,  0.004, 1.692)), True,  Vector((0, -1, 0)), 0.14, "head"),

        ("Shoulder_L",    "Chest",       Vector(( 0.046,  0.002, 1.330)), Vector(( 0.172,  0.003, 1.300)), True,  Vector((0, -1, 0)), 0.075, "arm_l"),
        ("UpperArm_L",    "Shoulder_L",  Vector(( 0.172,  0.003, 1.300)), Vector(( 0.214,  0.010, 1.110)), True,  Vector((0, -1, 0)), 0.065, "arm_l"),
        ("LowerArm_L",    "UpperArm_L",  Vector(( 0.214,  0.010, 1.110)), Vector(( 0.248, -0.022, 0.876)), True,  Vector((0, -1, 0)), 0.055, "arm_l"),
        ("Hand_L",        "LowerArm_L",  Vector(( 0.248, -0.022, 0.876)), Vector(( 0.236, -0.040, 0.752)), True,  Vector((0, -1, 0)), 0.050, "hand_l"),

        ("Shoulder_R",    "Chest",       Vector((-0.046,  0.002, 1.330)), Vector((-0.172,  0.003, 1.300)), True,  Vector((0, -1, 0)), 0.075, "arm_r"),
        ("UpperArm_R",    "Shoulder_R",  Vector((-0.172,  0.003, 1.300)), Vector((-0.214,  0.010, 1.110)), True,  Vector((0, -1, 0)), 0.065, "arm_r"),
        ("LowerArm_R",    "UpperArm_R",  Vector((-0.214,  0.010, 1.110)), Vector((-0.248, -0.022, 0.876)), True,  Vector((0, -1, 0)), 0.055, "arm_r"),
        ("Hand_R",        "LowerArm_R",  Vector((-0.248, -0.022, 0.876)), Vector((-0.236, -0.040, 0.752)), True,  Vector((0, -1, 0)), 0.050, "hand_r"),
        ("Hand_R_Socket", "Hand_R",      Vector((-0.238, -0.044, 0.808)), Vector((-0.238, -0.124, 0.808)), False, Vector((0,  0, 1)), 0.030, "socket"),

        ("UpperLeg_L",    "Pelvis",      Vector(( 0.086,  0.003, 0.885)), Vector(( 0.086, -0.004, 0.455)), True,  Vector((0, -1, 0)), 0.095, "leg_l"),
        ("LowerLeg_L",    "UpperLeg_L",  Vector(( 0.086, -0.004, 0.455)), Vector(( 0.088,  0.006, 0.090)), True,  Vector((0, -1, 0)), 0.080, "leg_l"),
        ("Foot_L",        "LowerLeg_L",  Vector(( 0.088,  0.006, 0.090)), Vector(( 0.088, -0.135, 0.028)), True,  Vector((0,  0, 1)), 0.075, "foot_l"),

        ("UpperLeg_R",    "Pelvis",      Vector((-0.086,  0.003, 0.885)), Vector((-0.086, -0.004, 0.455)), True,  Vector((0, -1, 0)), 0.095, "leg_r"),
        ("LowerLeg_R",    "UpperLeg_R",  Vector((-0.086, -0.004, 0.455)), Vector((-0.088,  0.006, 0.090)), True,  Vector((0, -1, 0)), 0.080, "leg_r"),
        ("Foot_R",        "LowerLeg_R",  Vector((-0.088,  0.006, 0.090)), Vector((-0.088, -0.135, 0.028)), True,  Vector((0,  0, 1)), 0.075, "foot_r"),

        ("Scanner_Root",  "Chest",       SCANNER_POS.copy(),              SCANNER_POS + Vector((0, 0, 0.10)), True, Vector((0, -1, 0)), 0.090, "scanner"),
    ]

    arm_data = bpy.data.armatures.new("HeroTrainer_Armature_Data")
    arm_obj = bpy.data.objects.new("HeroTrainer_Armature", arm_data)
    bpy.context.scene.collection.objects.link(arm_obj)

    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    created: Dict[str, bpy.types.EditBone] = {}
    capsules: Dict[str, Tuple[Vector, Vector, float, str]] = {}

    for bname, pname, head, tail, use_def, roll_t, rad, fam in bone_specs:
        eb = arm_data.edit_bones.new(bname)
        eb.head = head.copy()
        eb.tail = tail.copy()
        eb.use_deform = use_def
        eb.use_connect = False
        eb.align_roll(roll_t)
        if pname is not None:
            eb.parent = created[pname]
        created[bname] = eb
        capsules[bname] = (head.copy(), tail.copy(), rad, fam)

    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "XYZ"

    return arm_obj, capsules


def attach_mesh_to_armature(obj: bpy.types.Object, arm_obj: bpy.types.Object) -> None:
    obj.parent = arm_obj
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm_obj


def assign_rigid_bone_weight(obj: bpy.types.Object, bone_name: str) -> None:
    obj.vertex_groups.clear()
    vg = obj.vertex_groups.new(name=bone_name)
    vg.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")


def assign_smooth_part_weights(
    obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
    capsules: Dict[str, Tuple[Vector, Vector, float, str]],
    vert_tags: Dict[int, str],
    allowed_families: Dict[str, Tuple[str, ...]],
    smooth_iters: int = 5,
) -> None:
    mesh = obj.data
    n_verts = len(mesh.vertices)
    deform_bones = [b.name for b in arm_obj.data.bones if b.use_deform and b.name in capsules]
    b_to_i = {b: i for i, b in enumerate(deform_bones)}
    n_bones = len(deform_bones)

    obj.vertex_groups.clear()
    for b in deform_bones:
        obj.vertex_groups.new(name=b)

    weights = np.zeros((n_verts, n_bones), dtype=np.float64)
    for vi, v in enumerate(mesh.vertices):
        p = v.co
        part = vert_tags.get(vi, "torso")
        allowed = set(allowed_families[part])
        best_b, best_d = None, 1e9
        for bname in deform_bones:
            h, t, rad, bfam = capsules[bname]
            if bfam not in allowed:
                continue
            d, _ = seg_dist_t(p, h, t)
            if d < best_d:
                best_d = d
                best_b = bname
            nd = d / max(rad, 1e-4)
            weights[vi, b_to_i[bname]] = math.exp(-nd * nd * 2.2)

        rs = weights[vi].sum()
        if rs < 1e-8 and best_b is not None:
            weights[vi, b_to_i[best_b]] = 1.0
        else:
            weights[vi] /= rs

    adj: List[List[int]] = [[] for _ in range(n_verts)]
    for e in mesh.edges:
        a, b = e.vertices[0], e.vertices[1]
        adj[a].append(b)
        adj[b].append(a)

    for _ in range(smooth_iters):
        nw = weights.copy()
        for i in range(n_verts):
            if adj[i]:
                ti = vert_tags.get(i, "torso")
                compat = [nb for nb in adj[i] if vert_tags.get(nb, "torso") == ti or ti in ("torso", "neck")]
                if compat:
                    nw[i] = weights[i] * 0.62 + weights[compat].mean(axis=0) * 0.38
        weights = nw

    for vi in range(n_verts):
        row = weights[vi]
        top_idx = np.argsort(row)[::-1][:4]
        top_vals = row[top_idx].copy()
        mask = top_vals >= 1e-3
        if not np.any(mask):
            mask[0] = True
            top_vals[0] = 1.0
        top_idx = top_idx[mask]
        top_vals = top_vals[mask]
        top_vals /= top_vals.sum()
        for bi, wv in zip(top_idx, top_vals):
            obj.vertex_groups[int(bi)].add([vi], float(wv), "REPLACE")


def assign_scanner_strap_weights(strap_obj: bpy.types.Object) -> None:
    strap_obj.vertex_groups.clear()
    vg_scan = strap_obj.vertex_groups.new(name="Scanner_Root")
    vg_chest = strap_obj.vertex_groups.new(name="Chest")
    vg_shl = strap_obj.vertex_groups.new(name="Shoulder_L")
    vg_spine = strap_obj.vertex_groups.new(name="Spine")

    for vi, v in enumerate(strap_obj.data.vertices):
        p = v.co
        d_cam = (p - SCANNER_POS).length
        w_scan = 1.0 - smoothstep(0.085, 0.240, d_cam)
        w_shl = (1.0 - smoothstep(0.04, 0.15, (p - Vector((0.134, 0.0, 1.370))).length)) * (1.0 - w_scan)
        w_spine = smoothstep(1.22, 1.05, p.z) * (1.0 - w_scan) * 0.40
        w_chest = max(0.05, 1.0 - w_scan - w_shl - w_spine)
        tot = w_scan + w_shl + w_spine + w_chest
        for vg, w in ((vg_scan, w_scan), (vg_chest, w_chest), (vg_shl, w_shl), (vg_spine, w_spine)):
            wn = w / tot
            if wn >= 1e-3:
                vg.add([vi], float(wn), "REPLACE")


# ---------------------------------------------------------------------------
# 6. Seven Expressive NLA Animation Clips (Verified Axis Conventions!)
# ---------------------------------------------------------------------------

def reset_pose(arm_obj: bpy.types.Object) -> None:
    for pb in arm_obj.pose.bones:
        pb.location = (0.0, 0.0, 0.0)
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0.0, 0.0, 0.0)
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb.scale = (1.0, 1.0, 1.0)


def author_nla_clip(
    arm_obj: bpy.types.Object,
    action_name: str,
    keyframes: Dict[int, Dict[str, Tuple[Optional[Tuple[float, float, float]], Optional[Tuple[float, float, float]]]]],
) -> bpy.types.Action:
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
            loc, rot_deg = bmap.get(bname, (None, None))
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
    reset_pose(arm_obj)
    return act


def author_all_trainer_animations(arm_obj: bpy.types.Object) -> None:
    # ------------------------------------------------------------------
    # 1. Idle (60 frames = 2.0s seamless relaxed athletic breathing loop)
    # ------------------------------------------------------------------
    idle_base = {
        "Pelvis":       ((0.0, -0.008, 0.0), (1.0, 2.0, 0.0)),
        "Spine":        (None, (1.5, -1.5, 0.0)),
        "Chest":        (None, (-1.0, -1.5, 0.0)),
        "Head":         (None, (1.0, 2.0, 0.0)),
        "UpperArm_L":   (None, (4.0, 0.0, -5.0)),
        "LowerArm_L":   (None, (14.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (6.0, 0.0, 5.0)),
        "LowerArm_R":   (None, (16.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (4.0, 0.0, 2.0)),
        "LowerLeg_L":   (None, (-7.0, 0.0, 0.0)),
        "Foot_L":       (None, (3.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-3.0, 0.0, -2.0)),
        "LowerLeg_R":   (None, (-5.0, 0.0, 0.0)),
        "Foot_R":       (None, (8.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.0)),
    }
    idle_inhale = {
        "Pelvis":       ((0.004, 0.002, 0.0), (0.5, -1.5, 0.8)),
        "Spine":        (None, (-1.0, 1.5, -0.5)),
        "Chest":        (None, (-3.5, 1.5, 0.0)),
        "Head":         (None, (-1.5, -3.5, 1.0)),
        "UpperArm_L":   (None, (2.0, 0.0, -3.0)),
        "LowerArm_L":   (None, (11.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (4.0, 0.0, 3.0)),
        "LowerArm_R":   (None, (13.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (2.0, 0.0, 2.0)),
        "LowerLeg_L":   (None, (-4.0, 0.0, 0.0)),
        "Foot_L":       (None, (2.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-1.0, 0.0, -2.0)),
        "LowerLeg_R":   (None, (-3.0, 0.0, 0.0)),
        "Foot_R":       (None, (4.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.004, 0.003), (-2.0, 0.0, 1.2)),
    }
    author_nla_clip(arm_obj, "Idle", {1: idle_base, 31: idle_inhale, 61: idle_base})

    # ------------------------------------------------------------------
    # 2. Walk (32 frames = 1.07s seamless crisp brisk stride + scanner bounce!)
    # ------------------------------------------------------------------
    walk_l_contact = {
        "Pelvis":       ((0.0, -0.022, 0.0), (4.0, -6.0, -2.0)),
        "Spine":        (None, (2.0, 4.0, 1.5)),
        "Chest":        (None, (2.0, 7.0, 1.5)),
        "Head":         (None, (-3.0, -4.0, 0.0)),
        "UpperLeg_L":   (None, (28.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-8.0, 0.0, 0.0)),
        "Foot_L":       (None, (8.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-22.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-18.0, 0.0, 0.0)),
        "Foot_R":       (None, (-14.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (-22.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (14.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (26.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (28.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.008, 0.004), (4.0, -4.0, -3.0)),
    }
    walk_l_pass = {
        "Pelvis":       ((0.006, 0.012, 0.0), (3.0, 0.0, 2.0)),
        "Spine":        (None, (2.0, 0.0, -1.0)),
        "Chest":        (None, (1.0, 0.0, -1.0)),
        "Head":         (None, (-2.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (4.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-6.0, 0.0, 0.0)),
        "Foot_L":       (None, (2.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (14.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-46.0, 0.0, 0.0)),
        "Foot_R":       (None, (-8.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (0.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (18.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (2.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (18.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.010, -0.002), (-3.0, 2.0, 2.5)),
    }
    walk_r_contact = {
        "Pelvis":       ((0.0, -0.022, 0.0), (4.0, 6.0, 2.0)),
        "Spine":        (None, (2.0, -4.0, -1.5)),
        "Chest":        (None, (2.0, -7.0, -1.5)),
        "Head":         (None, (-3.0, 4.0, 0.0)),
        "UpperLeg_L":   (None, (-22.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-18.0, 0.0, 0.0)),
        "Foot_L":       (None, (-14.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (28.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-8.0, 0.0, 0.0)),
        "Foot_R":       (None, (8.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (26.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (28.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (-22.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (14.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.008, 0.006), (5.0, 4.0, 3.0)),
    }
    walk_r_pass = {
        "Pelvis":       ((-0.006, 0.012, 0.0), (3.0, 0.0, -2.0)),
        "Spine":        (None, (2.0, 0.0, 1.0)),
        "Chest":        (None, (1.0, 0.0, 1.0)),
        "Head":         (None, (-2.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (14.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-46.0, 0.0, 0.0)),
        "Foot_L":       (None, (-8.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (4.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-6.0, 0.0, 0.0)),
        "Foot_R":       (None, (2.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (2.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (18.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (0.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (18.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.010, -0.002), (-3.0, -2.0, -2.5)),
    }
    author_nla_clip(arm_obj, "Walk", {
        1: walk_l_contact, 9: walk_l_pass, 17: walk_r_contact, 25: walk_r_pass, 33: walk_l_contact,
    })

    # ------------------------------------------------------------------
    # 3. Sprint (24 frames = 0.8s dynamic forward lean & athletic pumping stride)
    # ------------------------------------------------------------------
    sprint_l = {
        "Pelvis":       ((0.0, -0.045, 0.018), (14.0, -10.0, -3.0)),
        "Spine":        (None, (8.0, 6.0, 2.0)),
        "Chest":        (None, (6.0, 10.0, 2.0)),
        "Head":         (None, (-18.0, -6.0, 0.0)),
        "UpperLeg_L":   (None, (52.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-28.0, 0.0, 0.0)),
        "Foot_L":       (None, (12.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-36.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-48.0, 0.0, 0.0)),
        "Foot_R":       (None, (-22.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (-46.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (78.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (50.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (82.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.012, 0.016), (8.0, -6.0, -5.0)),
    }
    sprint_air_1 = {
        "Pelvis":       ((0.0, 0.025, 0.014), (12.0, 0.0, 0.0)),
        "Spine":        (None, (7.0, 0.0, 0.0)),
        "Chest":        (None, (5.0, 0.0, 0.0)),
        "Head":         (None, (-16.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (12.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-24.0, 0.0, 0.0)),
        "Foot_L":       (None, (-8.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (24.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-72.0, 0.0, 0.0)),
        "Foot_R":       (None, (-14.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (4.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (84.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (4.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (84.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.018, 0.008), (-6.0, 2.0, 4.0)),
    }
    sprint_r = {
        "Pelvis":       ((0.0, -0.045, 0.018), (14.0, 10.0, 3.0)),
        "Spine":        (None, (8.0, -6.0, -2.0)),
        "Chest":        (None, (6.0, -10.0, -2.0)),
        "Head":         (None, (-18.0, 6.0, 0.0)),
        "UpperLeg_L":   (None, (-36.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-48.0, 0.0, 0.0)),
        "Foot_L":       (None, (-22.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (52.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-28.0, 0.0, 0.0)),
        "Foot_R":       (None, (12.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (50.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (82.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (-46.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (78.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.012, 0.018), (9.0, 6.0, 5.0)),
    }
    sprint_air_2 = {
        "Pelvis":       ((0.0, 0.025, 0.014), (12.0, 0.0, 0.0)),
        "Spine":        (None, (7.0, 0.0, 0.0)),
        "Chest":        (None, (5.0, 0.0, 0.0)),
        "Head":         (None, (-16.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (24.0, 0.0, 0.0)),
        "LowerLeg_L":   (None, (-72.0, 0.0, 0.0)),
        "Foot_L":       (None, (-14.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (12.0, 0.0, 0.0)),
        "LowerLeg_R":   (None, (-24.0, 0.0, 0.0)),
        "Foot_R":       (None, (-8.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (4.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (84.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (4.0, 0.0, 4.0)),
        "LowerArm_R":   (None, (84.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.018, 0.008), (-6.0, -2.0, -4.0)),
    }
    author_nla_clip(arm_obj, "Sprint", {
        1: sprint_l, 7: sprint_air_1, 13: sprint_r, 19: sprint_air_2, 25: sprint_l,
    })

    # ------------------------------------------------------------------
    # 4. Toss_Deploy (45 frames = 1.5s signature right-hand arc toss launching Scanmon beacon!)
    # ------------------------------------------------------------------
    toss_windup = {
        "Pelvis":       ((0.0, -0.052, -0.020), (6.0, -18.0, 0.0)),
        "Spine":        (None, (4.0, -12.0, 0.0)),
        "Chest":        (None, (4.0, -14.0, -3.0)),
        "Head":         (None, (-4.0, 32.0, 2.0)),
        "UpperArm_R":   (None, (-44.0, 0.0, -28.0)),
        "LowerArm_R":   (None, (58.0, 0.0, 0.0)),
        "Hand_R":       (None, (-16.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (38.0, 0.0, -10.0)),
        "LowerArm_L":   (None, (36.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (24.0, 0.0, 3.0)),
        "LowerLeg_L":   (None, (-36.0, 0.0, 0.0)),
        "Foot_L":       (None, (10.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-12.0, 0.0, -3.0)),
        "LowerLeg_R":   (None, (-26.0, 0.0, 0.0)),
        "Foot_R":       (None, (14.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.008, 0.006), (4.0, -8.0, -5.0)),
    }
    toss_release = {
        "Pelvis":       ((0.0, -0.022, 0.042), (10.0, 12.0, 0.0)),
        "Spine":        (None, (7.0, 8.0, 0.0)),
        "Chest":        (None, (6.0, 12.0, 3.0)),
        "Head":         (None, (-10.0, -24.0, 0.0)),
        "UpperArm_R":   (None, (112.0, 0.0, -6.0)),  # sweeps forward & cleanly high!
        "LowerArm_R":   (None, (12.0, 0.0, 0.0)),
        "Hand_R":       (None, (24.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (-26.0, 0.0, -10.0)),
        "LowerArm_L":   (None, (44.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (28.0, 0.0, 2.0)),
        "LowerLeg_L":   (None, (-30.0, 0.0, 0.0)),
        "Foot_L":       (None, (4.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-22.0, 0.0, -2.0)),
        "LowerLeg_R":   (None, (-18.0, 0.0, 0.0)),
        "Foot_R":       (None, (-16.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.012, 0.014), (10.0, 8.0, 6.0)),
    }
    toss_follow = {
        "Pelvis":       ((0.0, -0.014, 0.028), (7.0, 8.0, 0.0)),
        "Spine":        (None, (4.0, 6.0, 0.0)),
        "Chest":        (None, (4.0, 8.0, 2.0)),
        "Head":         (None, (-7.0, -16.0, 0.0)),
        "UpperArm_R":   (None, (84.0, 0.0, -4.0)),
        "LowerArm_R":   (None, (26.0, 0.0, 0.0)),
        "Hand_R":       (None, (8.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (-14.0, 0.0, -6.0)),
        "LowerArm_L":   (None, (28.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (16.0, 0.0, 2.0)),
        "LowerLeg_L":   (None, (-18.0, 0.0, 0.0)),
        "Foot_L":       (None, (2.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-12.0, 0.0, -2.0)),
        "LowerLeg_R":   (None, (-12.0, 0.0, 0.0)),
        "Foot_R":       (None, (-6.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.004, 0.006), (4.0, 4.0, 3.0)),
    }
    author_nla_clip(arm_obj, "Toss_Deploy", {
        1: idle_base, 12: toss_windup, 22: toss_release, 32: toss_follow, 45: idle_base,
    })

    # ------------------------------------------------------------------
    # 5. Command_Point (42 frames = 1.4s decisive straight-forward tactical point!)
    # ------------------------------------------------------------------
    cmd_prep = {
        "Pelvis":       ((0.0, -0.020, 0.0), (4.0, -5.0, 0.0)),
        "Spine":        (None, (3.0, -4.0, 0.0)),
        "Chest":        (None, (2.0, -6.0, 0.0)),
        "Head":         (None, (-2.0, 11.0, 0.0)),
        "UpperArm_R":   (None, (34.0, 0.0, -8.0)),
        "LowerArm_R":   (None, (90.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (12.0, 0.0, -4.0)),
        "LowerArm_L":   (None, (34.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (12.0, 0.0, 2.0)),
        "LowerLeg_L":   (None, (-18.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-6.0, 0.0, -2.0)),
        "LowerLeg_R":   (None, (-12.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.004, 0.003), (2.0, -2.0, 0.0)),
    }
    cmd_point = {
        "Pelvis":       ((0.0, -0.016, 0.022), (6.0, 2.0, 0.0)),
        "Spine":        (None, (4.0, 2.0, 0.0)),
        "Chest":        (None, (3.0, 4.0, 1.0)),
        "Head":         (None, (-7.0, -8.0, 0.0)),
        # Decisive DEAD-STRAIGHT forward tactical point (+rot_z opens arm outward to cancel torso yaw!)
        "UpperArm_R":   (None, (92.0, 0.0, 18.0)),
        "LowerArm_R":   (None, (4.0, 0.0, 0.0)),
        "Hand_R":       (None, (4.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (-10.0, 0.0, -8.0)),
        "LowerArm_L":   (None, (46.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (16.0, 0.0, 2.0)),
        "LowerLeg_L":   (None, (-18.0, 0.0, 0.0)),
        "Foot_L":       (None, (2.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-12.0, 0.0, -2.0)),
        "LowerLeg_R":   (None, (-14.0, 0.0, 0.0)),
        "Foot_R":       (None, (6.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.004, 0.008), (4.0, 4.0, 3.0)),
    }
    author_nla_clip(arm_obj, "Command_Point", {
        1: idle_base, 9: cmd_prep, 16: cmd_point, 31: cmd_point, 42: idle_base,
    })

    # ------------------------------------------------------------------
    # 6. Camera_Aim (50 frames = 1.67s BOTH hands tightly cradling Leica scanner at eye level!)
    # ------------------------------------------------------------------
    # Scanner_Root rests at (-0.098, -0.154, 1.072). Lifting to (0.0, -0.232, 1.545):
    #   delta_local = (+0.098, +0.470, +0.075), leveling rest tilt (-4, -11, 18 -> +4, -18, +11)!
    # Both arms bend elbows cleanly inward (`rot_y` internal shoulder rotation + `rot_z` inward adduction)
    # so Hand_L and Hand_R snugly grip the left lens barrel and right shutter body!
    cam_lift_mid = {
        "Pelvis":       ((0.0, -0.020, 0.0), (4.0, 0.0, 0.0)),
        "Spine":        (None, (2.0, 0.0, 0.0)),
        "Chest":        (None, (2.0, 0.0, 0.0)),
        "Head":         (None, (3.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (44.0, -18.0, -10.0)),
        "LowerArm_L":   (None, (78.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (46.0, 18.0, 10.0)),
        "LowerArm_R":   (None, (82.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (10.0, 0.0, 2.0)),
        "LowerLeg_L":   (None, (-18.0, 0.0, 0.0)),
        "Foot_L":       (None, (8.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-5.0, 0.0, -2.0)),
        "LowerLeg_R":   (None, (-12.0, 0.0, 0.0)),
        "Foot_R":       (None, (12.0, 0.0, 0.0)),
        "Scanner_Root": ((0.050, 0.235, 0.042), (3.0, -10.0, 6.0)),
    }
    cam_aim_hold = {
        "Pelvis":       ((0.0, -0.028, -0.008), (4.0, -3.0, 0.0)),
        "Spine":        (None, (3.0, 2.0, 0.0)),
        "Chest":        (None, (2.0, 2.0, 0.0)),
        "Head":         (None, (3.0, -2.0, -3.5)),
        # Internal shoulder rotation (+rot_y on L, -rot_y on R) brings BOTH hands snugly onto the Leica sides!
        "UpperArm_L":   (None, (56.0,  34.0, -8.0)),
        "LowerArm_L":   (None, (112.0, 0.0,  0.0)),
        "Hand_L":       (None, (14.0,  0.0,  0.0)),
        "UpperArm_R":   (None, (58.0, -34.0,  8.0)),
        "LowerArm_R":   (None, (114.0, 0.0,  0.0)),
        "Hand_R":       (None, (12.0,  0.0,  0.0)),
        "UpperLeg_L":   (None, (14.0, 0.0, 3.0)),
        "LowerLeg_L":   (None, (-24.0, 0.0, 0.0)),
        "Foot_L":       (None, (10.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-6.0, 0.0, -3.0)),
        "LowerLeg_R":   (None, (-16.0, 0.0, 0.0)),
        "Foot_R":       (None, (14.0, 0.0, 0.0)),
        "Scanner_Root": ((0.096, 0.448, 0.090), (4.0, -18.0, 11.0)),
    }
    cam_aim_shutter = {
        **cam_aim_hold,
        "Head":         (None, (4.5, -2.0, -4.5)),
        "Scanner_Root": ((0.096, 0.444, 0.094), (5.5, -18.0, 11.0)),
    }
    author_nla_clip(arm_obj, "Camera_Aim", {
        1: idle_base, 9: cam_lift_mid, 17: cam_aim_hold, 26: cam_aim_shutter,
        35: cam_aim_hold, 43: cam_lift_mid, 50: idle_base,
    })

    # ------------------------------------------------------------------
    # 7. Cheer (48 frames = 1.6s expressive OPEN-V victory fist pump & joyful bounce!)
    # ------------------------------------------------------------------
    cheer_dip = {
        "Pelvis":       ((0.0, -0.070, 0.0), (10.0, 0.0, 0.0)),
        "Spine":        (None, (6.0, 0.0, 0.0)),
        "Chest":        (None, (4.0, 0.0, 0.0)),
        "Head":         (None, (-8.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (24.0, 0.0, 8.0)),
        "LowerArm_L":   (None, (78.0, 0.0, 0.0)),
        "UpperArm_R":   (None, (28.0, 0.0, -8.0)),
        "LowerArm_R":   (None, (84.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (30.0, 0.0, 4.0)),
        "LowerLeg_L":   (None, (-56.0, 0.0, 0.0)),
        "Foot_L":       (None, (24.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (26.0, 0.0, -4.0)),
        "LowerLeg_R":   (None, (-52.0, 0.0, 0.0)),
        "Foot_R":       (None, (22.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.010, 0.010), (8.0, 0.0, 0.0)),
    }
    # Note: when UpperArm pitches >90 deg around +X, its local +Z flips sign -
    # so `rot_z = +26` on Right and `-26` on Left opens BOTH arms wide into a joyful V victory pump!
    cheer_pump_1 = {
        "Pelvis":       ((0.0, 0.052, 0.0), (-4.0, -6.0, -2.0)),
        "Spine":        (None, (-4.0, 3.0, 1.5)),
        "Chest":        (None, (-7.0, 6.0, 2.0)),
        "Head":         (None, (-12.0, -4.0, 4.0)),
        "UpperArm_R":   (None, (148.0, 0.0, 26.0)),   # triumphant open-V high right fist pump!
        "LowerArm_R":   (None, (16.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (134.0, 0.0, -28.0)),  # joyful open-V left celebration arm!
        "LowerArm_L":   (None, (24.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (-6.0, 0.0, 4.0)),
        "LowerLeg_L":   (None, (-10.0, 0.0, 0.0)),
        "Foot_L":       (None, (-14.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-8.0, 0.0, -4.0)),
        "LowerLeg_R":   (None, (-12.0, 0.0, 0.0)),
        "Foot_R":       (None, (-14.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.022, 0.010), (-10.0, -6.0, -6.0)),
    }
    cheer_mid_bounce = {
        "Pelvis":       ((0.0, -0.024, 0.0), (4.0, 4.0, 2.0)),
        "Spine":        (None, (2.0, -2.0, -1.0)),
        "Chest":        (None, (0.0, -4.0, -1.5)),
        "Head":         (None, (-6.0, 4.0, -3.0)),
        "UpperArm_R":   (None, (108.0, 0.0, 22.0)),
        "LowerArm_R":   (None, (58.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (92.0, 0.0, -24.0)),
        "LowerArm_L":   (None, (62.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (16.0, 0.0, 3.0)),
        "LowerLeg_L":   (None, (-28.0, 0.0, 0.0)),
        "Foot_L":       (None, (12.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (14.0, 0.0, -3.0)),
        "LowerLeg_R":   (None, (-26.0, 0.0, 0.0)),
        "Foot_R":       (None, (12.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, -0.008, 0.006), (6.0, 4.0, 4.0)),
    }
    cheer_pump_2 = {
        "Pelvis":       ((0.0, 0.032, 0.0), (-3.0, 5.0, 2.0)),
        "Spine":        (None, (-3.0, -3.0, -1.0)),
        "Chest":        (None, (-5.0, -5.0, -1.5)),
        "Head":         (None, (-10.0, 5.0, -3.5)),
        "UpperArm_R":   (None, (146.0, 0.0, 24.0)),
        "LowerArm_R":   (None, (18.0, 0.0, 0.0)),
        "UpperArm_L":   (None, (42.0, 0.0, 14.0)),
        "LowerArm_L":   (None, (76.0, 0.0, 0.0)),
        "UpperLeg_L":   (None, (-4.0, 0.0, 3.0)),
        "LowerLeg_L":   (None, (-8.0, 0.0, 0.0)),
        "Foot_L":       (None, (-10.0, 0.0, 0.0)),
        "UpperLeg_R":   (None, (-4.0, 0.0, -3.0)),
        "LowerLeg_R":   (None, (-8.0, 0.0, 0.0)),
        "Foot_R":       (None, (-10.0, 0.0, 0.0)),
        "Scanner_Root": ((0.0, 0.016, 0.008), (-6.0, 4.0, 5.0)),
    }
    author_nla_clip(arm_obj, "Cheer", {
        1: idle_base, 8: cheer_dip, 16: cheer_pump_1, 24: cheer_mid_bounce,
        32: cheer_pump_2, 40: cheer_mid_bounce, 48: idle_base,
    })


# ---------------------------------------------------------------------------
# 7. Studio 2x2 EEVEE Turnaround Sheet (3/4 Front, Profile, Back, Head+Leica Close-Up)
# ---------------------------------------------------------------------------

def render_trainer_turnaround(
    all_meshes: Sequence[bpy.types.Object],
    visible_names: Sequence[str],
    out_png: Path,
    tile_res: int = 512,
) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_res
    scene.render.resolution_y = tile_res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    vt_items = [i.identifier for i in scene.view_settings.bl_rna.properties["view_transform"].enum_items]
    scene.view_settings.view_transform = "AgX" if "AgX" in vt_items else "Filmic"
    scene.view_settings.exposure = 0.25

    vis_set = set(visible_names)
    prev_vis: Dict[str, Tuple[bool, bool]] = {}
    for obj in all_meshes:
        prev_vis[obj.name] = (obj.hide_viewport, obj.hide_render)
        is_vis = obj.name in vis_set
        obj.hide_viewport = not is_vis
        obj.hide_render = not is_vis

    world = bpy.data.worlds.new("TrainerStudioWorld")
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (*srgb_to_linear((0.36, 0.40, 0.46)), 1.0)
        bg.inputs["Strength"].default_value = 0.95

    lights = []
    for lname, energy, col, pos, rot_deg in (
        ("KeyLight",  4.2, (1.00, 0.95, 0.88), (2.4, -2.8, 3.2), (42, 0, 36)),
        ("FillLight", 1.7, (0.86, 0.91, 1.00), (-2.6, -2.0, 2.0), (56, 0, -52)),
        ("RimLight",  3.0, (0.96, 0.98, 1.00), (0.6, 3.0, 2.5), (48, 0, 166)),
    ):
        ld = bpy.data.lights.new(lname, type="SUN")
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.location = pos
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)
        lights.append(lo)

    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=0.82, depth=0.012, location=(0.0, 0.0, -0.0062))
    ground = bpy.context.active_object
    gmat = bpy.data.materials.new("StudioPlinthMat")
    gbsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if gbsdf:
        gbsdf.inputs["Base Color"].default_value = (*srgb_to_linear((0.50, 0.53, 0.58)), 1.0)
        gbsdf.inputs["Roughness"].default_value = 0.88
    ground.data.materials.append(gmat)

    cam_data = bpy.data.cameras.new("TrainerTurnaroundCam")
    cam_obj = bpy.data.objects.new("TrainerTurnaroundCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    views = [
        ("front_3_4", Vector((-1.08, -2.58, 1.06)), Vector(( 0.00,  0.00, 0.87)), 54.0),
        ("profile",   Vector((-2.90, -0.10, 0.95)), Vector(( 0.00,  0.00, 0.87)), 56.0),
        ("back",      Vector(( 0.42,  2.80, 1.04)), Vector(( 0.00,  0.00, 0.87)), 55.0),
        ("closeup",   Vector((-0.38, -1.20, 1.38)), Vector((-0.02, -0.05, 1.35)), 58.0),
    ]

    tiles: List[np.ndarray] = []
    tmp_tile = out_png.parent / f"._{out_png.stem}_tile.png"
    for _vname, cpos, target, lens in views:
        cam_data.type = "PERSP"
        cam_data.lens = lens
        cam_obj.location = cpos
        look_dir = (target - cpos).normalized()
        cam_obj.rotation_euler = look_dir.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(tmp_tile)
        bpy.ops.render.render(write_still=True)

        img = bpy.data.images.load(str(tmp_tile))
        arr = np.empty(tile_res * tile_res * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        bpy.data.images.remove(img)
        tiles.append(arr.reshape((tile_res, tile_res, 4)))

    if tmp_tile.exists():
        tmp_tile.unlink()

    grid = np.zeros((tile_res * 2, tile_res * 2, 4), dtype=np.float32)
    grid[tile_res:, :tile_res] = tiles[0]  # Top-Left: 3/4 Front
    grid[tile_res:, tile_res:] = tiles[1]  # Top-Right: Profile
    grid[:tile_res, :tile_res] = tiles[2]  # Bottom-Left: Back
    grid[:tile_res, tile_res:] = tiles[3]  # Bottom-Right: Close-up Head + Leica Scanner

    grid[tile_res - 1 : tile_res + 1, :, :3] = 0.08
    grid[:, tile_res - 1 : tile_res + 1, :3] = 0.08

    out_img = bpy.data.images.new("TrainerTurnaroundGrid", width=tile_res * 2, height=tile_res * 2, alpha=True)
    out_img.pixels.foreach_set(grid.ravel())
    out_img.filepath_raw = str(out_png)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)

    for obj in [cam_obj, ground] + lights:
        bpy.data.objects.remove(obj, do_unlink=True)
    for obj in all_meshes:
        hv, hr = prev_vis[obj.name]
        obj.hide_viewport = hv
        obj.hide_render = hr


# ---------------------------------------------------------------------------
# 8. True Round-Trip Re-Import QA Verifier (`trainer_qa_report.json`)
# ---------------------------------------------------------------------------

def parse_glb_json(glb_path: Path) -> Dict:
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


def run_roundtrip_qa(glb_path: Path, godot_glb_path: Path, report_path: Path) -> Dict:
    t0 = time.perf_counter()
    gltf_json = parse_glb_json(glb_path)
    glb_bytes = glb_path.stat().st_size
    glb_sha = sha256_file(glb_path)
    godot_sha = sha256_file(godot_glb_path) if godot_glb_path.exists() else ""

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(glb_path))

    # Only inspect actual exported glTF mesh nodes (excludes Blender glTF importer's synthetic
    # bone-display `Icosphere` helper object stored in the `glTF_not_exported` collection!)
    gltf_mesh_node_names = {n.get("name", "") for n in gltf_json.get("nodes", []) if "mesh" in n}
    scene_objs = list(bpy.context.scene.collection.all_objects)
    arm_objs = [o for o in scene_objs if o.type == "ARMATURE"]
    mesh_objs = [o for o in scene_objs if o.type == "MESH" and o.name in gltf_mesh_node_names]

    failures: List[str] = []
    if len(arm_objs) != 1:
        failures.append(f"Expected 1 armature, found {len(arm_objs)}")
    arm_obj = arm_objs[0] if arm_objs else None

    gltf_node_names = [n.get("name", "") for n in gltf_json.get("nodes", [])]
    gltf_mat_names = [m.get("name", "") for m in gltf_json.get("materials", [])]
    gltf_anim_names = [a.get("name", "") for a in gltf_json.get("animations", [])]
    imported_mesh_names = sorted(o.name for o in mesh_objs)
    imported_bone_names = [b.name for b in arm_obj.data.bones] if arm_obj else []

    required_nodes = (
        list(REQUIRED_HAIR_MESHES)
        + list(REQUIRED_OUTFIT_MESHES)
        + list(REQUIRED_SCANNER_MESHES)
        + ["Body_Base", "Mesh_Eyes"]
    )
    missing_nodes = [n for n in required_nodes if n not in gltf_node_names]
    missing_bones = [b for b in REQUIRED_BONES if b not in imported_bone_names]
    missing_mats = [m for m in REQUIRED_MATERIALS if m not in gltf_mat_names]
    missing_anims = [a for a in REQUIRED_ANIMATIONS if a not in gltf_anim_names]

    if missing_nodes:
        failures.append(f"Missing required nodes: {missing_nodes}")
    if missing_bones:
        failures.append(f"Missing required bones: {missing_bones}")
    if missing_mats:
        failures.append(f"Missing required materials: {missing_mats}")
    if missing_anims:
        failures.append(f"Missing required animations: {missing_anims}")

    anim_details: Dict[str, Dict] = {}
    for a in gltf_json.get("animations", []):
        aname = a.get("name", "")
        n_ch = len(a.get("channels", []))
        n_sm = len(a.get("samplers", []))
        anim_details[aname] = {"channels": n_ch, "samplers": n_sm}
        if n_ch == 0 or n_sm == 0:
            failures.append(f"Animation '{aname}' has empty channels/samplers")

    per_mesh_stats: Dict[str, Dict] = {}
    total_tris = 0
    total_verts = 0
    total_nan = 0
    total_non_manifold = 0
    total_zero_area = 0
    max_weight_err = 0.0
    max_influences = 0
    orphan_verts = 0

    all_world_z: List[float] = []
    default_visible_z: List[float] = []
    default_set = {
        "Body_Base", "Mesh_Eyes", "Mesh_Scanner_Body", "Mesh_Scanner_Lens",
        "Mesh_Scanner_Strap", "Hair_Waves", "Outfit_Parka",
    }

    if arm_obj is not None:
        if arm_obj.animation_data:
            arm_obj.animation_data.action = None
            for tr in arm_obj.animation_data.nla_tracks:
                tr.mute = True
        # Preserve imported QUATERNION rotation_mode so glTF quaternion F-curves evaluate cleanly!
        for pb in arm_obj.pose.bones:
            pb.location = (0.0, 0.0, 0.0)
            pb.rotation_euler = (0.0, 0.0, 0.0)
            pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
            pb.scale = (1.0, 1.0, 1.0)
        bpy.context.view_layer.update()

    for obj in sorted(mesh_objs, key=lambda o: o.name):
        mesh = obj.data
        mesh.calc_loop_triangles()
        n_tris = len(mesh.loop_triangles)
        n_verts = len(mesh.vertices)
        total_tris += n_tris
        total_verts += n_verts

        mw = obj.matrix_world
        nan_c = 0
        zs = []
        for v in mesh.vertices:
            co = mw @ v.co
            if not (math.isfinite(co.x) and math.isfinite(co.y) and math.isfinite(co.z)):
                nan_c += 1
            else:
                zs.append(co.z)
        total_nan += nan_c
        all_world_z.extend(zs)
        if obj.name in default_set:
            default_visible_z.extend(zs)

        # Geometric manifoldness check after welding glTF UV/material split seams!
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        non_man = sum(1 for e in bm.edges if not e.is_manifold)
        zero_a = sum(1 for f in bm.faces if f.calc_area() < 1e-9)
        bm.free()
        total_non_manifold += non_man
        total_zero_area += zero_a

        mesh_max_inf = 0
        mesh_orph = 0
        mesh_w_err = 0.0
        for v in mesh.vertices:
            grps = [g.weight for g in v.groups if g.weight > 1e-6]
            if not grps:
                mesh_orph += 1
            else:
                mesh_max_inf = max(mesh_max_inf, len(grps))
                mesh_w_err = max(mesh_w_err, abs(sum(grps) - 1.0))
        orphan_verts += mesh_orph
        max_influences = max(max_influences, mesh_max_inf)
        max_weight_err = max(max_weight_err, mesh_w_err)

        per_mesh_stats[obj.name] = {
            "triangles": n_tris,
            "vertices": n_verts,
            "nan_verts": nan_c,
            "non_manifold_edges": non_man,
            "zero_area_faces": zero_a,
            "orphan_skin_verts": mesh_orph,
            "max_bone_influences": mesh_max_inf,
            "max_weight_error": round(mesh_w_err, 7),
            "materials": [m.name for m in mesh.materials if m is not None],
            "min_y_gltf_m": round(min(zs), 5) if zs else None,
            "max_y_gltf_m": round(max(zs), 5) if zs else None,
        }

    min_y = min(all_world_z) if all_world_z else 0.0
    max_y = max(all_world_z) if all_world_z else 0.0
    total_height = max_y - min_y
    default_min_y = min(default_visible_z) if default_visible_z else 0.0
    default_max_y = max(default_visible_z) if default_visible_z else 0.0
    default_height = default_max_y - default_min_y
    default_visible_tris = sum(per_mesh_stats[n]["triangles"] for n in default_set if n in per_mesh_stats)

    if total_tris > MAX_TOTAL_TRIS:
        failures.append(f"Total triangles {total_tris} exceeds hard cap {MAX_TOTAL_TRIS}")
    if glb_bytes >= MAX_GLB_BYTES:
        failures.append(f"GLB size {glb_bytes} bytes exceeds 2.0 MB limit")
    if glb_sha != godot_sha:
        failures.append(f"Godot GLB SHA-256 mismatch ({godot_sha} != {glb_sha})")
    if not (MIN_HEIGHT_M <= total_height <= MAX_HEIGHT_M):
        failures.append(f"Height {total_height:.4f} m outside [{MIN_HEIGHT_M}, {MAX_HEIGHT_M}] m")
    if abs(min_y) > GROUND_TOL_M:
        failures.append(f"Foot ground contact min_y={min_y:.5f} m exceeds ±{GROUND_TOL_M} m tolerance")
    if total_nan > 0:
        failures.append(f"Found {total_nan} NaN/Inf vertices")
    if total_non_manifold > 0:
        failures.append(f"Found {total_non_manifold} non-manifold edges")
    if total_zero_area > 0:
        failures.append(f"Found {total_zero_area} zero-area faces")
    if orphan_verts > 0:
        failures.append(f"Found {orphan_verts} orphan unskinned vertices")
    if max_influences > 4:
        failures.append(f"Max bone influences per vertex {max_influences} > 4")
    if max_weight_err > 1e-3:
        failures.append(f"Max skin weight sum error {max_weight_err:.6f} > 1e-3")

    # 3. True NLA Track Pose Evaluation Check on Re-Imported Armature
    pose_checks: Dict[str, Dict] = {}
    if arm_obj is not None and arm_obj.animation_data is not None:
        tracks_by_name = {tr.name: tr for tr in arm_obj.animation_data.nla_tracks}
        for anim_name, peak_frame in (
            ("Camera_Aim", 26),
            ("Command_Point", 20),
            ("Toss_Deploy", 22),
            ("Cheer", 16),
            ("Walk", 17),
        ):
            tr = tracks_by_name.get(anim_name)
            if tr is None:
                continue
            for other in arm_obj.animation_data.nla_tracks:
                other.mute = (other.name != anim_name)
            arm_obj.animation_data.action = None
            arm_obj.animation_data.use_nla = True
            bpy.context.scene.frame_set(peak_frame)
            bpy.context.view_layer.update()
            deps = bpy.context.evaluated_depsgraph_get()
            arm_eval = arm_obj.evaluated_get(deps)
            mw = arm_eval.matrix_world
            pb_scan = arm_eval.pose.bones.get("Scanner_Root")
            pb_hr = arm_eval.pose.bones.get("Hand_R")
            pb_hl = arm_eval.pose.bones.get("Hand_L")
            pb_head = arm_eval.pose.bones.get("Head")
            scan_p = mw @ pb_scan.head if pb_scan else Vector()
            hr_p = mw @ pb_hr.tail if pb_hr else Vector()
            hl_p = mw @ pb_hl.tail if pb_hl else Vector()
            head_p = mw @ pb_head.head if pb_head else Vector()
            pose_checks[anim_name] = {
                "frame": peak_frame,
                "scanner_gltf_xyz": [round(scan_p.x, 3), round(scan_p.z, 3), round(-scan_p.y, 3)],
                "hand_r_gltf_xyz": [round(hr_p.x, 3), round(hr_p.z, 3), round(-hr_p.y, 3)],
                "hand_l_gltf_xyz": [round(hl_p.x, 3), round(hl_p.z, 3), round(-hl_p.y, 3)],
                "head_gltf_xyz": [round(head_p.x, 3), round(head_p.z, 3), round(-head_p.y, 3)],
            }
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = False

    qa_report = {
        "status": "PASS" if not failures else "FAIL",
        "blender_version": bpy.app.version_string,
        "glb_path": str(glb_path),
        "godot_glb_path": str(godot_glb_path),
        "glb_bytes": glb_bytes,
        "glb_kb": round(glb_bytes / 1024.0, 2),
        "sha256": glb_sha,
        "godot_copy_byte_identical": (glb_sha == godot_sha),
        "budgets": {
            "total_triangles": total_tris,
            "max_triangles": MAX_TOTAL_TRIS,
            "default_visible_triangles": default_visible_tris,
            "total_vertices": total_verts,
            "max_glb_bytes": MAX_GLB_BYTES,
        },
        "dimensions_gltf_yup_m": {
            "all_meshes_min_y_m": round(min_y, 5),
            "all_meshes_max_y_m": round(max_y, 5),
            "all_meshes_height_m": round(total_height, 5),
            "default_visible_min_y_m": round(default_min_y, 5),
            "default_visible_max_y_m": round(default_max_y, 5),
            "default_visible_height_m": round(default_height, 5),
            "target_height_m": TARGET_HEIGHT_M,
            "ground_contact_error_mm": round(abs(min_y) * 1000.0, 3),
        },
        "geometry_integrity": {
            "nan_vertices": total_nan,
            "non_manifold_edges": total_non_manifold,
            "zero_area_faces": total_zero_area,
            "orphan_skin_vertices": orphan_verts,
            "max_bone_influences_per_vertex": max_influences,
            "max_skin_weight_error": round(max_weight_err, 7),
        },
        "bones": imported_bone_names,
        "mesh_nodes": imported_mesh_names,
        "materials": gltf_mat_names,
        "animations": gltf_anim_names,
        "animation_details": anim_details,
        "pose_sanity_checks": pose_checks,
        "per_mesh_breakdown": per_mesh_stats,
        "failures": failures,
        "qa_elapsed_s": round(time.perf_counter() - t0, 3),
    }

    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(qa_report, indent=2) + "\n", encoding="utf-8")
    return qa_report


# ---------------------------------------------------------------------------
# Main Compiler Pipeline
# ---------------------------------------------------------------------------

def render_variants_audit(
    arm_obj: bpy.types.Object,
    all_meshes: Sequence[bpy.types.Object],
    out_png: Path,
    tile_res: int = 384,
) -> None:
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = tile_res
    scene.render.resolution_y = tile_res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    vt_items = [i.identifier for i in scene.view_settings.bl_rna.properties["view_transform"].enum_items]
    scene.view_settings.view_transform = "AgX" if "AgX" in vt_items else "Filmic"
    scene.view_settings.exposure = 0.25

    world = bpy.data.worlds.new("VarWorld")
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (*srgb_to_linear((0.36, 0.40, 0.46)), 1.0)
        bg.inputs["Strength"].default_value = 0.95

    lights = []
    for lname, energy, col, pos, rot_deg in (
        ("VKey",  4.2, (1.0, 0.95, 0.88), (2.2, -2.6, 3.0), (42, 0, 36)),
        ("VFill", 1.7, (0.86, 0.91, 1.0), (-2.4, -1.8, 2.0), (56, 0, -52)),
        ("VRim",  2.8, (0.96, 0.98, 1.0), (0.6, 2.8, 2.4), (48, 0, 166)),
    ):
        ld = bpy.data.lights.new(lname, type="SUN")
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.location = pos
        lo.rotation_euler = tuple(math.radians(a) for a in rot_deg)
        scene.collection.objects.link(lo)
        lights.append(lo)

    cam_data = bpy.data.cameras.new("VarCam")
    cam_data.type = "PERSP"
    cam_data.lens = 52.0
    cam_obj = bpy.data.objects.new("VarCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj
    cpos = Vector((-1.05, -2.55, 1.12))
    target = Vector((0.0, 0.0, 0.90))
    cam_obj.location = cpos
    cam_obj.rotation_euler = (target - cpos).normalized().to_track_quat("-Z", "Y").to_euler()

    combos = [
        ("Hair_Beanie",   "Outfit_Bomber",   "Toss_Deploy",   22),
        ("Hair_Cap",      "Outfit_TechVest", "Command_Point", 20),
        ("Hair_Bob",      "Outfit_Trench",   "Camera_Aim",    26),
        ("Hair_Ponytail", "Outfit_Varsity",  "Cheer",         16),
    ]
    base_vis = {"Body_Base", "Mesh_Eyes", "Mesh_Scanner_Body", "Mesh_Scanner_Lens", "Mesh_Scanner_Strap"}
    actions_by_name = {a.name: a for a in bpy.data.actions}

    tiles = []
    tmp_tile = out_png.parent / "._var_tile.png"
    for hair_n, out_n, anim_n, frame in combos:
        vset = base_vis | {hair_n, out_n}
        for m in all_meshes:
            m.hide_viewport = m.name not in vset
            m.hide_render = m.name not in vset
        if anim_n and anim_n in actions_by_name:
            for tr in arm_obj.animation_data.nla_tracks:
                tr.mute = True
            act = actions_by_name[anim_n]
            arm_obj.animation_data.action = act
            if hasattr(act, "slots") and len(act.slots) > 0:
                arm_obj.animation_data.action_slot = act.slots[0]
            scene.frame_set(frame)
        else:
            arm_obj.animation_data.action = None
            reset_pose(arm_obj)
        bpy.context.view_layer.update()
        scene.render.filepath = str(tmp_tile)
        bpy.ops.render.render(write_still=True)

        img = bpy.data.images.load(str(tmp_tile))
        arr = np.empty(tile_res * tile_res * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        bpy.data.images.remove(img)
        tiles.append(arr.reshape((tile_res, tile_res, 4)))

    if tmp_tile.exists():
        tmp_tile.unlink()

    grid = np.zeros((tile_res * 2, tile_res * 2, 4), dtype=np.float32)
    grid[tile_res:, :tile_res] = tiles[0]
    grid[tile_res:, tile_res:] = tiles[1]
    grid[:tile_res, :tile_res] = tiles[2]
    grid[:tile_res, tile_res:] = tiles[3]
    out_png.parent.mkdir(parents=True, exist_ok=True)
    out_img = bpy.data.images.new("VarGrid", width=tile_res * 2, height=tile_res * 2, alpha=True)
    out_img.pixels.foreach_set(grid.ravel())
    out_img.filepath_raw = str(out_png)
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)

    arm_obj.animation_data.action = None
    for tr in arm_obj.animation_data.nla_tracks:
        tr.mute = False
    for obj in [cam_obj] + lights:
        bpy.data.objects.remove(obj, do_unlink=True)
    for m in all_meshes:
        m.hide_viewport = False
        m.hide_render = False


def build_hero_trainer(out_dir: Path, godot_glb: Path, render_variants_path: Optional[Path] = None) -> Dict:
    t0 = time.perf_counter()
    out_dir.mkdir(parents=True, exist_ok=True)
    godot_glb.parent.mkdir(parents=True, exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30

    mats = build_material_palette()
    body_obj, eye_obj, body_tags = build_body_base_and_eyes(mats)
    scan_body_obj, scan_lens_obj, scan_strap_obj = build_leica_scanner(mats)
    hair_objs = build_all_hair_meshes(mats)
    outfit_objs, outfit_tags = build_all_outfit_meshes(mats)
    arm_obj, bone_capsules = build_trainer_armature()

    body_allowed = {
        "head": ("head",),
        "neck": ("neck", "head", "torso"),
        "torso": ("torso",),
        "arm_l": ("arm_l", "torso"),
        "arm_r": ("arm_r", "torso"),
        "hand_l": ("hand_l", "arm_l"),
        "hand_r": ("hand_r", "arm_r"),
        "leg_l": ("leg_l", "torso"),
        "leg_r": ("leg_r", "torso"),
        "foot_l": ("foot_l", "leg_l"),
        "foot_r": ("foot_r", "leg_r"),
    }
    attach_mesh_to_armature(body_obj, arm_obj)
    assign_smooth_part_weights(body_obj, arm_obj, bone_capsules, body_tags, body_allowed, smooth_iters=5)

    attach_mesh_to_armature(eye_obj, arm_obj)
    assign_rigid_bone_weight(eye_obj, "Head")

    for hobj in hair_objs.values():
        attach_mesh_to_armature(hobj, arm_obj)
        assign_rigid_bone_weight(hobj, "Head")

    outfit_allowed = {"torso": ("torso",), "arm_l": ("arm_l", "torso"), "arm_r": ("arm_r", "torso")}
    for oname, oobj in outfit_objs.items():
        attach_mesh_to_armature(oobj, arm_obj)
        assign_smooth_part_weights(oobj, arm_obj, bone_capsules, outfit_tags[oname], outfit_allowed, smooth_iters=5)

    attach_mesh_to_armature(scan_body_obj, arm_obj)
    assign_rigid_bone_weight(scan_body_obj, "Scanner_Root")
    attach_mesh_to_armature(scan_lens_obj, arm_obj)
    assign_rigid_bone_weight(scan_lens_obj, "Scanner_Root")
    attach_mesh_to_armature(scan_strap_obj, arm_obj)
    assign_scanner_strap_weights(scan_strap_obj)

    all_meshes: List[bpy.types.Object] = (
        [body_obj, eye_obj, scan_body_obj, scan_lens_obj, scan_strap_obj]
        + [hair_objs[n] for n in REQUIRED_HAIR_MESHES]
        + [outfit_objs[n] for n in REQUIRED_OUTFIT_MESHES]
    )

    author_all_trainer_animations(arm_obj)

    turnaround_png = out_dir / "trainer_turnaround.png"
    default_visible = [
        "Body_Base", "Mesh_Eyes", "Mesh_Scanner_Body", "Mesh_Scanner_Lens",
        "Mesh_Scanner_Strap", "Hair_Waves", "Outfit_Parka",
    ]
    reset_pose(arm_obj)
    render_trainer_turnaround(all_meshes, default_visible, turnaround_png, tile_res=512)

    if render_variants_path is not None:
        render_variants_audit(arm_obj, all_meshes, render_variants_path, tile_res=384)
        reset_pose(arm_obj)

    glb_path = out_dir / "hero_trainer.glb"
    reset_pose(arm_obj)
    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    for m in all_meshes:
        m.hide_viewport = False
        m.hide_render = False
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
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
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

    shutil.copy2(glb_path, godot_glb)

    qa_report_path = out_dir / "trainer_qa_report.json"
    qa_report = run_roundtrip_qa(glb_path, godot_glb, qa_report_path)
    qa_report["total_build_s"] = round(time.perf_counter() - t0, 3)
    qa_report_path.write_text(json.dumps(qa_report, indent=2) + "\n", encoding="utf-8")

    print("=" * 74)
    print(f"HERO TRAINER BUILD & QA: {qa_report['status']}")
    print(f"  GLB:        {glb_path} ({qa_report['glb_kb']} KB, sha256={qa_report['sha256'][:16]}...)")
    print(f"  Godot Copy: {godot_glb} (byte_identical={qa_report['godot_copy_byte_identical']})")
    print(f"  Triangles:  {qa_report['budgets']['total_triangles']} / {MAX_TOTAL_TRIS} total "
          f"(default visible: {qa_report['budgets']['default_visible_triangles']})")
    print(f"  Height:     {qa_report['dimensions_gltf_yup_m']['all_meshes_height_m']:.4f} m "
          f"(min_y={qa_report['dimensions_gltf_yup_m']['all_meshes_min_y_m']:.5f} m, "
          f"ground_err={qa_report['dimensions_gltf_yup_m']['ground_contact_error_mm']:.3f} mm)")
    print(f"  Integrity:  nan={qa_report['geometry_integrity']['nan_vertices']}, "
          f"non_manifold={qa_report['geometry_integrity']['non_manifold_edges']}, "
          f"zero_area={qa_report['geometry_integrity']['zero_area_faces']}, "
          f"orphans={qa_report['geometry_integrity']['orphan_skin_vertices']}")
    print(f"  Animations: {qa_report['animations']}")
    print(f"  Turnaround: {turnaround_png}")
    print(f"  QA Report:  {qa_report_path}")
    if qa_report["failures"]:
        print("  FAILURES:")
        for fail in qa_report["failures"]:
            print(f"    - {fail}")
    print("=" * 74)

    if qa_report["status"] != "PASS":
        sys.exit(1)
    return qa_report


def parse_args(argv: List[str]) -> argparse.Namespace:
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Build & QA-verify the Playable Scanmon Hero Trainer Avatar.")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    parser.add_argument("--godot-glb", type=Path, default=DEFAULT_GODOT_GLB)
    parser.add_argument("--variants-audit", type=Path, default=None)
    return parser.parse_args(argv)


def main() -> None:
    args = parse_args(sys.argv)
    build_hero_trainer(args.out_dir, args.godot_glb, render_variants_path=args.variants_audit)


if __name__ == "__main__":
    main()
