#!/usr/bin/env python3
"""Compounding Species Live End-to-End Compounding Species Growth Proof Runner.

Executes ALL 3 mandatory live verification tests using real Anthropic Claude APIs
(`claude-haiku-5-5` Vision->IR + `claude-opus-5-5` First-Discovery Genesis) and real
headless Blender 5.2 LTS Rigid Object-DNA Shell synthesis + 6-Gate QA:

  - Test A (Same Object, Two Players):
      2 distinct terracotta/cobalt ceramic coffee mugs -> BOTH hit CORE_SPECIES_MATCH
      (`species_kilnmug`, $0 genesis cost, `cache_hit=True`), 2 distinct UUIDv7 specimens
      with distinct CIELAB palettes & quirks, SQLite sighting count increments.
  - Test B (Same Object, Different Material):
      Realistic 3D-rendered stainless-steel insulated travel mug -> MATERIAL_FORM_VARIANT
      (`Steel-Kilnmug`, `species_kilnmug_metal_alloy`, `metal_iridescent` shader, conductive
      axes, legal Electric sidegrade, 975..1000 pts, 4/4 Laws APPROVED, $0 LLM genesis cost).
  - Test C (3 Unseen Unique Objects -> Live First-Discovery Genesis + Repeat $0 Hit):
      (1) Vintage 35mm Film Camera, (2) Athletic Running Sneaker, (3) Brass Banker's Desk Lamp
      -> Haiku 5.5 Vision->IR -> Dual-Space Router (FIRST_DISCOVERY_GENESIS) -> Opus 5.5 Genesis
      -> 1000-pt & 4-Law Validator -> Blender 5.2 Rigid Object-DNA Shell Synthesizer + 6-Gate QA
      -> SQLite persistence with pioneer credit!
      Then (4) 2nd Vintage 35mm Film Camera (different angle/color, player 2) -> instant $0
      CORE_SPECIES_MATCH cache hit on the newly minted Camera species!

Outputs:
  - Synthesized rigid shells + QA reports + EEVEE previews in `tools/creature-lab/outputs/shells/`
  - Byte-identical `.glb` shells copied to `client/godot-app/assets/creatures/shells/`
  - `services/scanmon-gateway/fixtures/discovered_species_v1.json` AND byte-identical copy in
    `client/godot-app/assets/fixtures/discovered_species_v1.json`

SECURITY: NEVER prints, echoes, or logs ANTHROPIC_API_KEY or .env contents!
"""

from __future__ import annotations

import asyncio
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

from PIL import Image

GATEWAY_ROOT = Path(__file__).resolve().parents[1]
REPO_ROOT = GATEWAY_ROOT.parent.parent
sys.path.insert(0, str(GATEWAY_ROOT / "src"))

from scanmon_gateway.domain.ability_validator import validate_ability_dag  # noqa: E402
from scanmon_gateway.domain.models import CreatureBlueprint  # noqa: E402
from scanmon_gateway.domain.species_growth import (  # noqa: E402
    BLENDER_BINARY,
    DEFAULT_SHELLS_OUT_DIR,
    GrowthRouteResult,
    SpeciesTemplateV1,
    route_and_compile_species,
    run_blender_shell_synthesizer,
)
from scanmon_gateway.providers.anthropic_claude import (  # noqa: E402
    AnthropicClaudeVisionProvider,
)
from scanmon_gateway.providers.base import run_image_precheck  # noqa: E402
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer  # noqa: E402
from scanmon_gateway.storage.growth_repo import GrowthRepository  # noqa: E402
from scanmon_gateway.storage.uuidv7 import generate_uuidv7, utc_now_iso  # noqa: E402

HARD_MAX_SPEND_MICRO_USD = 3_500_000  # Strict safety ceiling ($3.50 < $4.00 cap)

GODOT_SHELLS_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "shells"
GATEWAY_FIXTURE_PATH = GATEWAY_ROOT / "fixtures" / "discovered_species_v1.json"
GODOT_FIXTURE_PATH = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "discovered_species_v1.json"


# ---------------------------------------------------------------------------
# Safe .env Loader (NEVER prints or logs secret values!)
# ---------------------------------------------------------------------------


def load_dotenv_silently(env_path: Path) -> None:
    if not env_path.is_file():
        return
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        val = val.strip().strip('"').strip("'")
        if key and key not in os.environ:
            os.environ[key] = val


# ---------------------------------------------------------------------------
# Headless Blender 5.2 Photorealistic Studio Test Photo Renderer (784x784 #808080)
# ---------------------------------------------------------------------------

BLENDER_PHOTO_RENDER_SCRIPT = r'''
import json
import math
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector


def srgb_to_lin(rgb):
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb)


def make_pbr_mat(name, rgb, roughness=0.45, metallic=0.0, coat=0.0, emission=0.0):
    mat = bpy.data.materials.new(name)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    lin = srgb_to_lin(rgb)
    bsdf.inputs["Base Color"].default_value = (*lin, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
    if emission > 0.0 and "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (*lin, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission
    return mat


def add_lathe_obj(name, prof_rz, mat, n_seg=40, loc=(0, 0, 0), rot_deg=(0, 0, 0)):
    bm = bmesh.new()
    rings = []
    for r, z in prof_rz:
        rr = max(0.0008, float(r))
        ring = []
        for k in range(n_seg):
            a = 2.0 * math.pi * k / n_seg
            ring.append(bm.verts.new((rr * math.cos(a), rr * math.sin(a), float(z))))
        rings.append(ring)
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
    c0 = bm.verts.new((0, 0, float(prof_rz[0][1])))
    c1 = bm.verts.new((0, 0, float(prof_rz[-1][1])))
    for k in range(n_seg):
        kn = (k + 1) % n_seg
        bm.faces.new((rings[0][kn], rings[0][k], c0))
        bm.faces.new((rings[-1][k], rings[-1][kn], c1))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(mat)
    obj = bpy.data.objects.new(name, me)
    obj.location = loc
    obj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def add_bevel_box(name, size, mat, loc=(0, 0, 0), rot_deg=(0, 0, 0), bevel=0.012):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x *= size[0]
        v.co.y *= size[1]
        v.co.z *= size[2]
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=3, profile=0.55, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(mat)
    obj = bpy.data.objects.new(name, me)
    obj.location = loc
    obj.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def add_tube(name, pts, radius, mat, n_seg=18):
    bm = bmesh.new()
    vecs = [Vector(p) for p in pts]
    rings = []
    prev_n = None
    for i, p in enumerate(vecs):
        t = (vecs[1] - vecs[0]).normalized() if i == 0 else ((vecs[-1] - vecs[-2]).normalized() if i == len(vecs) - 1 else (vecs[i + 1] - vecs[i - 1]).normalized())
        if prev_n is None:
            up = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
            n = t.cross(up).normalized()
        else:
            n = (prev_n - t * prev_n.dot(t)).normalized()
        b = t.cross(n).normalized()
        prev_n = n
        r = radius[i] if isinstance(radius, (list, tuple)) else radius
        rings.append([bm.verts.new(p + (n * math.cos(2 * math.pi * k / n_seg) + b * math.sin(2 * math.pi * k / n_seg)) * r) for k in range(n_seg)])
    for i in range(len(rings) - 1):
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            bm.faces.new((rings[i][k], rings[i][kn], rings[i + 1][kn], rings[i + 1][k]))
    c0, c1 = bm.verts.new(vecs[0]), bm.verts.new(vecs[-1])
    for k in range(n_seg):
        kn = (k + 1) % n_seg
        bm.faces.new((rings[0][kn], rings[0][k], c0))
        bm.faces.new((rings[-1][k], rings[-1][kn], c1))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(mat)
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def make_brushed_steel_mat(name):
    """Photorealistic brushed stainless-steel material for Cycles studio photography."""
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.82, 0.84, 0.87, 1.0)
    bsdf.inputs["Metallic"].default_value = 1.0
    bsdf.inputs["Roughness"].default_value = 0.22
    if "Anisotropic" in bsdf.inputs:
        bsdf.inputs["Anisotropic"].default_value = 0.72
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.15

    # Subtle horizontal brushed steel micro-grain via bump + slight roughness variation
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1.5, 1.5, 220.0)
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 3.2
    noise.inputs["Detail"].default_value = 8.0

    rgh_map = nt.nodes.new("ShaderNodeMapRange")
    rgh_map.inputs["From Min"].default_value = 0.25
    rgh_map.inputs["From Max"].default_value = 0.75
    rgh_map.inputs["To Min"].default_value = 0.15
    rgh_map.inputs["To Max"].default_value = 0.30
    rgh_map.clamp = True

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.04
    bump.inputs["Distance"].default_value = 0.001

    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], noise.inputs["Vector"])
    nt.links.new(noise.outputs["Fac"], rgh_map.inputs["Value"])
    nt.links.new(rgh_map.outputs["Result"], bsdf.inputs["Roughness"])
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def setup_studio(cam_dir, target, ortho_scale=0.38):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 28
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6
    scene.render.resolution_x = 784
    scene.render.resolution_y = 784
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"

    # Realistic studio darkroom + crisp softbox area light panels -> photorealistic metal & ceramic!
    world = bpy.data.worlds.new("PhotoStudioWorld")
    scene.world = world
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (0.12, 0.13, 0.15, 1.0)
        bg.inputs["Strength"].default_value = 0.55

    # Studio softbox AREA light panels create razor-sharp vertical highlight bands on stainless steel & chrome!
    for lname, energy, pos, size_x, size_y, col in (
        ("SoftboxLeft", 160.0, (-1.15, -1.25, 0.85), 0.45, 1.60, (1.0, 0.98, 0.95)),
        ("SoftboxRight", 130.0, (1.25, -0.95, 0.70), 0.35, 1.45, (0.90, 0.95, 1.0)),
        ("TopKeyBox", 110.0, (0.15, -0.35, 1.65), 1.10, 0.85, (1.0, 0.99, 0.97)),
        ("RimStrip", 140.0, (0.10, 1.35, 0.90), 0.90, 0.55, (0.96, 0.98, 1.0)),
    ):
        ld = bpy.data.lights.new(lname, type="AREA")
        ld.shape = "RECTANGLE"
        ld.size = size_x
        ld.size_y = size_y
        ld.energy = energy
        ld.color = col
        lo = bpy.data.objects.new(lname, ld)
        lo.location = pos
        look = (Vector(target) - Vector(pos)).normalized()
        lo.rotation_euler = look.to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)

    cam_d = bpy.data.cameras.new("Cam")
    cam_d.type = "PERSP"
    cam_d.lens = 58.0
    cam_o = bpy.data.objects.new("Cam", cam_d)
    bpy.context.scene.collection.objects.link(cam_o)
    scene.camera = cam_o
    d = Vector(cam_dir).normalized()
    tgt = Vector(target)
    cam_o.location = tgt + d * (ortho_scale * 2.35)
    cam_o.rotation_euler = (tgt - cam_o.location).normalized().to_track_quat("-Z", "Y").to_euler()


def build_ceramic_mug(body_rgb, interior_rgb, wide=False):
    m_body = make_pbr_mat("CeramicGlaze", body_rgb, roughness=0.42, metallic=0.0, coat=0.45)
    m_foot = make_pbr_mat("RawBisque", (0.70, 0.56, 0.44), roughness=0.88, metallic=0.0)
    r = 0.056 if wide else 0.048
    h = 0.098 if wide else 0.112
    # Open hollow stoneware ceramic mug wall (outer up -> rounded lip -> deep shaded hollow cavity!)
    prof = [
        (r * 0.84, 0.0), (r * 0.94, 0.008), (r, 0.025), (r * 1.02, h * 0.6),
        (r * 1.03, h * 0.96), (r * 0.99, h), (r * 0.91, h), (r * 0.87, h * 0.94),
        (r * 0.85, 0.018),
    ]
    add_lathe_obj("MugBody", prof, m_body, n_seg=48)
    add_lathe_obj("MugFoot", [(r * 0.83, 0.0), (r * 0.87, 0.007)], m_foot, n_seg=36)
    # Smooth curved ceramic C-loop ear handle
    hx = r * 0.94
    h_pts = [
        (hx, 0, h * 0.80),
        (hx + 0.018, 0, h * 0.81),
        (hx + 0.032, 0, h * 0.72),
        (hx + 0.039, 0, h * 0.56),
        (hx + 0.037, 0, h * 0.40),
        (hx + 0.025, 0, h * 0.27),
        (hx, 0, h * 0.25),
    ]
    add_tube("MugHandle", h_pts, 0.0092, m_body, n_seg=20)


def build_steel_travel_mug():
    m_steel = make_brushed_steel_mat("BrushedStainlessSteel")
    m_chrome = make_pbr_mat("PolishedSteelRim", (0.90, 0.92, 0.95), roughness=0.14, metallic=1.0, coat=0.3)
    m_rivet = make_pbr_mat("SteelWeldRivet", (0.68, 0.70, 0.74), roughness=0.18, metallic=1.0)
    # Open hollow double-walled brushed stainless-steel camping/travel mug with rolled metallic lip!
    prof = [
        (0.044, 0.0), (0.048, 0.006), (0.050, 0.025), (0.051, 0.036),
        (0.053, 0.038), (0.051, 0.041), (0.051, 0.096), (0.053, 0.099),
        (0.051, 0.102), (0.052, 0.118), (0.056, 0.125), (0.055, 0.130),
        (0.049, 0.130), (0.046, 0.124), (0.044, 0.018),
    ]
    add_lathe_obj("SteelMugBody", prof, m_steel, n_seg=56)
    # Smooth curved polished stainless-steel tubular C-handle + spot-welded steel brackets
    h_pts = [
        (0.050, 0, 0.106),
        (0.070, 0, 0.108),
        (0.086, 0, 0.100),
        (0.094, 0, 0.084),
        (0.095, 0, 0.068),
        (0.091, 0, 0.050),
        (0.078, 0, 0.036),
        (0.050, 0, 0.034),
    ]
    add_tube("SteelHandle", h_pts, 0.0072, m_chrome, n_seg=22)
    add_bevel_box("WeldBracketTop", (0.014, 0.022, 0.018), m_rivet, loc=(0.051, 0, 0.106), bevel=0.003)
    add_bevel_box("WeldBracketBot", (0.014, 0.022, 0.018), m_rivet, loc=(0.051, 0, 0.034), bevel=0.003)


def build_vintage_camera(leather_rgb=(0.04, 0.04, 0.05), chrome_rgb=(0.86, 0.88, 0.90)):
    m_leather = make_pbr_mat("Leatherette", leather_rgb, roughness=0.82, metallic=0.05)
    m_chrome = make_brushed_steel_mat("CameraBrushedChrome")
    m_black_metal = make_pbr_mat("BlackBarrel", (0.09, 0.10, 0.11), roughness=0.22, metallic=0.92)
    m_glass = make_pbr_mat("OpticGlass", (0.04, 0.10, 0.18), roughness=0.02, metallic=0.20, coat=1.0)
    m_brass_btn = make_pbr_mat("ShutterChrome", (0.90, 0.92, 0.94), roughness=0.10, metallic=1.0)

    # Classic metal-bodied 35mm rangefinder/SLR film camera
    add_bevel_box("CamBody", (0.156, 0.054, 0.080), m_leather, loc=(0, 0, 0.046), bevel=0.006)
    add_bevel_box("CamTopDeck", (0.160, 0.058, 0.028), m_chrome, loc=(0, 0, 0.096), bevel=0.004)
    add_bevel_box("CamBottomPlate", (0.158, 0.056, 0.014), m_chrome, loc=(0, 0, 0.007), bevel=0.003)
    # Pentaprism viewfinder hump & recessed dark rangefinder optic window
    add_bevel_box("Pentaprism", (0.056, 0.048, 0.030), m_chrome, loc=(0, -0.002, 0.118), bevel=0.006)
    add_bevel_box("ViewfinderWindow", (0.024, 0.008, 0.014), m_glass, loc=(0.048, -0.028, 0.096), bevel=0.0015)
    # Stepped machined-metal multi-ring lens barrel + recessed dark coated glass optic
    add_lathe_obj("LensBase", [(0.037, 0), (0.037, 0.020), (0.033, 0.024)], m_chrome, n_seg=44, loc=(0, -0.027, 0.046), rot_deg=(90, 0, 0))
    add_lathe_obj("LensBarrel", [(0.034, 0.020), (0.034, 0.052), (0.031, 0.058), (0.026, 0.058), (0.025, 0.048)], m_black_metal, n_seg=44, loc=(0, -0.027, 0.046), rot_deg=(90, 0, 0))
    add_lathe_obj("LensRingChrome", [(0.0352, 0.032), (0.0352, 0.038)], m_chrome, n_seg=44, loc=(0, -0.027, 0.046), rot_deg=(90, 0, 0))
    add_lathe_obj("LensGlass", [(0.024, 0.048), (0.023, 0.052), (0.012, 0.054)], m_glass, n_seg=36, loc=(0, -0.027, 0.046), rot_deg=(90, 0, 0))
    # Dials & machined shutter release
    add_lathe_obj("ShutterDial", [(0.013, 0), (0.013, 0.015)], m_chrome, n_seg=32, loc=(-0.046, -0.002, 0.108))
    add_lathe_obj("RewindKnob", [(0.014, 0), (0.014, 0.017)], m_chrome, n_seg=32, loc=(0.052, 0.0, 0.108))
    add_lathe_obj("ShutterBtn", [(0.0055, 0), (0.0055, 0.012)], m_brass_btn, n_seg=24, loc=(-0.064, -0.010, 0.110))


def build_running_sneaker():
    m_mesh = make_pbr_mat("BlueKnit", (0.14, 0.36, 0.72), roughness=0.82, metallic=0.0)
    m_foam = make_pbr_mat("WhiteFoam", (0.94, 0.94, 0.93), roughness=0.62, metallic=0.0)
    m_rubber = make_pbr_mat("OutsoleRubber", (0.14, 0.15, 0.17), roughness=0.72, metallic=0.0)
    m_orange = make_pbr_mat("CoralAccent", (0.92, 0.34, 0.14), roughness=0.48, metallic=0.05)
    m_metal = make_pbr_mat("EyeletMetal", (0.85, 0.86, 0.88), roughness=0.18, metallic=0.95)

    def add_loft(name, stations, mat, n_seg=24):
        bm = bmesh.new()
        rings = []
        for c, ra, rb, sq in stations:
            ring = []
            for k in range(n_seg):
                a = 2 * math.pi * k / n_seg
                ca, sa = math.cos(a), math.sin(a)
                d = (abs(ca) ** sq + abs(sa) ** sq) ** (1.0 / sq)
                ring.append(bm.verts.new(Vector(c) + Vector((0.0, ca / d * ra, sa / d * rb))))
            rings.append(ring)
        for i in range(len(rings) - 1):
            for k in range(n_seg):
                kn = (k + 1) % n_seg
                bm.faces.new((rings[i][k], rings[i][kn], rings[i + 1][kn], rings[i + 1][k]))
        c0, c1 = bm.verts.new(Vector(stations[0][0])), bm.verts.new(Vector(stations[-1][0]))
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            bm.faces.new((rings[0][kn], rings[0][k], c0))
            bm.faces.new((rings[-1][k], rings[-1][kn], c1))
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        me = bpy.data.meshes.new(name)
        bm.to_mesh(me)
        bm.free()
        for p in me.polygons:
            p.use_smooth = True
        me.materials.append(mat)
        obj = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(obj)
        return obj

    # Outsole + thick sculptural white foam running midsole (length along X: heel -0.13 to toe +0.15)
    add_loft("Outsole", [
        ((-0.128, 0, 0.008), 0.044, 0.008, 2.8),
        ((-0.050, 0, 0.006), 0.048, 0.007, 3.0),
        ((0.065, 0, 0.007), 0.052, 0.007, 3.0),
        ((0.145, 0, 0.018), 0.034, 0.007, 2.6),
    ], m_rubber)
    add_loft("Midsole", [
        ((-0.134, 0, 0.028), 0.048, 0.022, 3.0),
        ((-0.055, 0, 0.024), 0.048, 0.020, 3.0),
        ((0.055, 0, 0.020), 0.052, 0.016, 3.0),
        ((0.148, 0, 0.026), 0.036, 0.012, 2.6),
    ], m_foam)
    # Upper blue running sneaker body (classic low-cut profile with instep drop!)
    add_loft("ShoeUpper", [
        ((-0.124, 0, 0.068), 0.042, 0.036, 2.5),  # heel collar rear
        ((-0.062, 0, 0.072), 0.044, 0.038, 2.5),  # ankle quarter
        ((0.012, 0, 0.056), 0.045, 0.030, 2.4),   # midfoot vamp
        ((0.095, 0, 0.042), 0.045, 0.020, 2.4),   # toebox
        ((0.144, 0, 0.034), 0.032, 0.012, 2.2),   # toe tip
    ], m_mesh)
    # Dark padded ankle opening collar cavity (makes it 100% unmistakably a shoe!)
    m_lining = make_pbr_mat("AnkleLining", (0.09, 0.11, 0.16), roughness=0.92, metallic=0.0)
    add_lathe_obj("AnkleCavity", [(0.034, 0.0), (0.034, 0.016), (0.026, 0.018)], m_lining, n_seg=28, loc=(-0.078, 0.0, 0.098), rot_deg=(0, -10, 0))
    # Padded ankle collar rim + raised sneaker tongue sticking cleanly out the front of collar
    add_tube("CollarRim", [
        (-0.114, -0.026, 0.104), (-0.118, 0.0, 0.112), (-0.114, 0.026, 0.104),
        (-0.072, 0.034, 0.100), (-0.038, 0.026, 0.104),
    ], 0.011, m_orange, n_seg=12)
    add_tube("CollarRimL", [
        (-0.114, -0.026, 0.104), (-0.072, -0.034, 0.100), (-0.038, -0.026, 0.104),
    ], 0.011, m_orange, n_seg=12)
    add_bevel_box("SneakerTongue", (0.046, 0.050, 0.014), m_mesh, loc=(-0.018, 0.0, 0.114), rot_deg=(0, 38, 0), bevel=0.005)
    # Heel stabilizer counter + dynamic side stripes
    add_bevel_box("HeelCup", (0.048, 0.092, 0.044), m_orange, loc=(-0.108, 0, 0.052), bevel=0.012)
    for sy in (-1.0, 1.0):
        add_tube(f"Stripe_{sy}", [
            (-0.082, sy * 0.045, 0.072),
            (-0.015, sy * 0.047, 0.052),
            (0.065, sy * 0.047, 0.038),
        ], 0.007, m_orange, n_seg=12)
    # Prominent criss-cross white shoelaces + metallic eyelets cleanly ABOVE the vamp!
    for i in range(5):
        x = -0.012 + i * 0.022
        z = 0.092 - i * 0.0085
        add_tube(f"LaceA_{i}", [(x - 0.006, -0.024, z), (x + 0.002, 0.0, z + 0.009), (x + 0.008, 0.024, z - 0.002)], 0.0045, m_foam, n_seg=10)
        add_tube(f"LaceB_{i}", [(x + 0.008, -0.024, z - 0.002), (x + 0.002, 0.0, z + 0.009), (x - 0.006, 0.024, z)], 0.0045, m_foam, n_seg=10)
        for sy in (-1.0, 1.0):
            add_lathe_obj(f"Eye_{i}_{sy}", [(0.0055, 0), (0.0055, 0.005)], m_metal, n_seg=12, loc=(x, sy * 0.026, z - 0.002))


def build_brass_desk_lamp():
    m_brass = make_pbr_mat("AntiqueBrass", (0.80, 0.62, 0.24), roughness=0.22, metallic=0.95)
    m_emerald = make_pbr_mat("BankerEmerald", (0.06, 0.44, 0.20), roughness=0.12, metallic=0.04, coat=0.95)
    m_bulb = make_pbr_mat("WarmBulb", (1.0, 0.92, 0.68), roughness=0.18, metallic=0.0, emission=2.8)
    m_felt = make_pbr_mat("BaseFelt", (0.12, 0.22, 0.14), roughness=0.88, metallic=0.0)

    # Heavy stepped brass banker's lamp base
    add_lathe_obj("LampBase", [
        (0.088, 0.0), (0.086, 0.014), (0.072, 0.022), (0.064, 0.036), (0.032, 0.046), (0.018, 0.056),
    ], m_brass, n_seg=44)
    add_lathe_obj("BasePad", [(0.089, -0.004), (0.089, 0.001)], m_felt, n_seg=40)
    # Articulated twin curved brass arms rising to the shade
    for sx in (-1.0, 1.0):
        add_tube(f"BrassArm_{sx}", [
            (sx * 0.016, 0.0, 0.046),
            (sx * 0.024, 0.035, 0.145),
            (sx * 0.042, 0.022, 0.235),
            (sx * 0.095, -0.012, 0.265),
        ], 0.0075, m_brass, n_seg=16)
    # Classic curved emerald-green glass banker's shade hood
    bm = bmesh.new()
    n_arc, n_len = 24, 6
    width, r_out, r_in = 0.20, 0.064, 0.054
    half = math.radians(176.0) * 0.5
    loops = []
    for i in range(n_len + 1):
        x = -width * 0.5 + width * (i / n_len)
        lv = []
        for j in range(n_arc + 1):
            a = -half + 2 * half * (j / n_arc)
            lv.append(bm.verts.new((x, math.sin(a) * r_out, math.cos(a) * r_out)))
        for j in range(n_arc, -1, -1):
            a = -half + 2 * half * (j / n_arc)
            lv.append(bm.verts.new((x, math.sin(a) * r_in, math.cos(a) * r_in)))
        loops.append(lv)
    nr = len(loops[0])
    for i in range(n_len):
        for k in range(nr):
            kn = (k + 1) % nr
            bm.faces.new((loops[i][k], loops[i][kn], loops[i + 1][kn], loops[i + 1][k]))
    for end_idx, flip in ((0, True), (-1, False)):
        lv = loops[end_idx]
        for j in range(n_arc):
            q = (lv[j + 1], lv[j], lv[nr - 1 - j], lv[nr - 1 - (j + 1)]) if flip else (lv[j], lv[j + 1], lv[nr - 1 - (j + 1)], lv[nr - 1 - j])
            bm.faces.new(q)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new("EmeraldShade")
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(m_emerald)
    shade = bpy.data.objects.new("EmeraldShade", me)
    shade.location = (0, -0.012, 0.265)
    shade.rotation_euler = (math.radians(-18.0), 0, 0)
    bpy.context.scene.collection.objects.link(shade)

    # Brass end caps, warm glowing bulb underneath & pull chain
    for sx in (-1.0, 1.0):
        add_lathe_obj(f"Cap_{sx}", [(0.018, 0), (0.018, 0.014), (0.010, 0.020)], m_brass, n_seg=24, loc=(sx * 0.102, -0.012, 0.265), rot_deg=(0, sx * 90, 0))
    add_lathe_obj("WarmBulb", [(0.018, -0.060), (0.022, -0.045), (0.022, 0.045), (0.018, 0.060)], m_bulb, n_seg=24, loc=(0, -0.012, 0.256), rot_deg=(0, 90, 0))
    add_tube("PullChain", [(0.026, -0.005, 0.245), (0.032, -0.012, 0.180), (0.032, -0.012, 0.155)], [0.003, 0.003, 0.007], m_brass, n_seg=12)


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :]
    out_dir = Path(argv[0]).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    jobs = [
        ("mug_terracotta", lambda: build_ceramic_mug((0.68, 0.28, 0.16), (0.90, 0.84, 0.76), wide=False), (0.55, -0.82, 0.48), (0.012, 0, 0.056), 0.165),
        ("mug_cobalt", lambda: build_ceramic_mug((0.10, 0.24, 0.62), (0.92, 0.90, 0.86), wide=True), (-0.42, -0.88, 0.50), (0.014, 0, 0.052), 0.165),
        ("mug_steel_travel", build_steel_travel_mug, (0.52, -0.84, 0.44), (0.015, 0, 0.068), 0.170),
        ("vintage_camera_1", lambda: build_vintage_camera((0.04, 0.04, 0.05), (0.86, 0.88, 0.90)), (0.48, -0.84, 0.36), (0.0, -0.01, 0.060), 0.205),
        ("running_sneaker", build_running_sneaker, (0.36, -0.90, 0.30), (0.008, 0.0, 0.065), 0.295),
        ("brass_desk_lamp", build_brass_desk_lamp, (0.44, -0.86, 0.26), (0.0, 0.0, 0.165), 0.340),
        ("vintage_camera_2", lambda: build_vintage_camera((0.05, 0.08, 0.14), (0.86, 0.88, 0.90)), (-0.54, -0.80, 0.34), (0.0, -0.01, 0.060), 0.205),
    ]

    for name, builder, cam_dir, target, scale in jobs:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        builder()
        setup_studio(cam_dir, target, ortho_scale=scale)
        out_png = out_dir / f"{name}.png"
        bpy.context.scene.render.filepath = str(out_png)
        bpy.ops.render.render(write_still=True)
        print(f"RENDERED_PHOTO: {name} -> {out_png}")


if __name__ == "__main__":
    main()
'''


def render_studio_test_photos(work_dir: Path) -> dict[str, bytes]:
    """Render 7 realistic 3D studio test photos in Blender 5.2 and composite onto exact #808080 784x784 WebP."""
    script_path = work_dir / "_render_test_photos.py"
    png_dir = work_dir / "rendered_pngs"
    script_path.write_text(BLENDER_PHOTO_RENDER_SCRIPT, encoding="utf-8")

    proc = subprocess.run(
        [
            str(BLENDER_BINARY),
            "--background",
            "--python-exit-code",
            "1",
            "--python",
            str(script_path),
            "--",
            str(png_dir),
        ],
        capture_output=True,
        text=True,
        timeout=120.0,
        check=False,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"Blender studio test photo render failed (exit={proc.returncode}):\n"
            f"{proc.stdout[-800:]}\n{proc.stderr[-800:]}"
        )

    photos: dict[str, bytes] = {}
    for png_path in sorted(png_dir.glob("*.png")):
        with Image.open(png_path) as fg:
            fg_rgba = fg.convert("RGBA")
            bg = Image.new("RGBA", (784, 784), (128, 128, 128, 255))
            comp = Image.alpha_composite(bg, fg_rgba).convert("RGB")
            buf = io.BytesIO()
            comp.save(buf, format="WEBP", quality=88, method=4)
            photos[png_path.stem] = buf.getvalue()
    return photos


# ---------------------------------------------------------------------------
# Live Pipeline Runner (Tests A, B, C + Repeat Camera Cache Hit)
# ---------------------------------------------------------------------------


async def run_live_e2e_proof() -> dict[str, Any]:
    load_dotenv_silently(GATEWAY_ROOT / ".env")
    if not os.getenv("ANTHROPIC_API_KEY"):
        raise RuntimeError("ANTHROPIC_API_KEY not found in environment or services/scanmon-gateway/.env")

    t_start = time.perf_counter()
    total_spend_micro_usd = 0

    vision_provider = AnthropicClaudeVisionProvider()
    opus_provider = OpusGenesisSynthesizer()

    with tempfile.TemporaryDirectory(prefix="scanmon_adr008_e2e_") as tmp_dir_str:
        work_dir = Path(tmp_dir_str)
        db_path = work_dir / "adr008_live_growth.sqlite3"
        repo = GrowthRepository(db_path)

        print("1. Rendering 7 realistic 3D studio test photos on #808080 matte in Blender 5.2...")
        t_render = time.perf_counter()
        photos = render_studio_test_photos(work_dir)
        render_ms = int(round((time.perf_counter() - t_render) * 1000))
        print(f"   Rendered {len(photos)} photos in {render_ms} ms")

        # Clean destination shells directories before live genesis
        DEFAULT_SHELLS_OUT_DIR.mkdir(parents=True, exist_ok=True)
        GODOT_SHELLS_DIR.mkdir(parents=True, exist_ok=True)

        async def scan_photo(
            *,
            label: str,
            photo_key: str,
            player_id: str,
            scale_cm_hint: float,
        ) -> tuple[dict[str, Any], GrowthRouteResult]:
            nonlocal total_spend_micro_usd
            if total_spend_micro_usd >= HARD_MAX_SPEND_MICRO_USD:
                raise RuntimeError(
                    f"Aborting live E2E: cumulative spend {total_spend_micro_usd} micro-USD reached safety cap"
                )
            raw_webp = photos[photo_key]
            precheck = run_image_precheck(raw_webp, require_exact_784=True)
            scan_id = f"scan_{generate_uuidv7().replace('-', '')[:24]}"

            t_v0 = time.perf_counter()
            vision_res = await vision_provider.extract_ir(
                raw_webp,
                scan_id,
                precheck,
                scale_cm_hint=scale_cm_hint,
                sensor_depth_available=True,
            )
            vision_ms = int(round((time.perf_counter() - t_v0) * 1000))
            total_spend_micro_usd += vision_res.meta.cost_micro_usd
            print(
                f"   [{label}] Haiku Vision->IR ({vision_ms}ms, ${vision_res.meta.cost_micro_usd/1e6:.6f}): "
                f"category={vision_res.ir.observed.object_category_generic!r}, "
                f"mat={vision_res.ir.inferred.material_family_dist.dominant_family()}",
                flush=True,
            )

            t_r0 = time.perf_counter()
            route_res = await route_and_compile_species(
                ir=vision_res.ir,
                player_id=player_id,
                repo=repo,
                genesis_provider=opus_provider,
                shell_synthesizer=run_blender_shell_synthesizer,
                shells_out_dir=DEFAULT_SHELLS_OUT_DIR,
            )
            route_ms = int(round((time.perf_counter() - t_r0) * 1000))
            genesis_cost = route_res.genesis_meta.cost_micro_usd if route_res.genesis_meta else 0
            total_spend_micro_usd += genesis_cost

            # Strictly validate resulting CreatureBlueprint + all 4 abilities
            CreatureBlueprint.model_validate(route_res.blueprint.model_dump(mode="json"))
            for abl in route_res.blueprint.abilities:
                audit = validate_ability_dag(abl)
                assert audit.status == "APPROVED", f"Ability {abl.ability_id} rejected: {audit.violations}"

            record = {
                "label": label,
                "photo_key": photo_key,
                "player_id": player_id,
                "scan_id": scan_id,
                "haiku_category": vision_res.ir.observed.object_category_generic,
                "haiku_dominant_material": vision_res.ir.inferred.material_family_dist.dominant_family(),
                "haiku_topologies": [t.tag for t in vision_res.ir.observed.structural_topology],
                "haiku_latency_ms": vision_ms,
                "haiku_tokens": {
                    "in": vision_res.meta.input_tokens,
                    "out": vision_res.meta.output_tokens,
                    "cache_read": vision_res.meta.cache_read_tokens,
                    "cache_write": vision_res.meta.cache_creation_tokens,
                },
                "haiku_cost_micro_usd": vision_res.meta.cost_micro_usd,
                "branch": route_res.branch,
                "cache_hit": route_res.cache_hit,
                "route_total_ms": route_ms,
                "query_archetype_key": route_res.query_archetype_key,
                "matched_archetype_key": route_res.matched_archetype_key,
                "space_a_similarity": route_res.space_a_similarity,
                "species_id": route_res.blueprint.species_id,
                "display_name": route_res.blueprint.display_name,
                "specimen_id": route_res.blueprint.specimen_id,
                "rig_archetype": route_res.blueprint.taxonomy.rig_archetype,
                "chassis_form": route_res.blueprint.taxonomy.chassis_form,
                "shader_variant": route_res.blueprint.shader_uniforms.shader_variant,
                "albedo_primary_rgb": list(route_res.blueprint.shader_uniforms.albedo_primary_rgb),
                "origin_quirk": route_res.blueprint.personal_identity.origin_quirk,
                "temperament": route_res.blueprint.personal_identity.temperament,
                "combat_budget_pts": {
                    "total": route_res.blueprint.combat_budget.total_pts,
                    "stats": route_res.blueprint.combat_budget.stats_pts,
                    "passive": route_res.blueprint.combat_budget.passive_pts,
                    "abilities": route_res.blueprint.combat_budget.abilities_pts,
                },
                "ability_channels": sorted({ch for a in route_res.blueprint.abilities for ch in a.channel_tags}),
                "modular_parts": route_res.blueprint.morphology.modular_parts.model_dump(),
                "pioneer_player_id": route_res.pioneer_player_id,
                "discovery_count": route_res.discovery_count,
                "total_sightings": route_res.total_sightings,
                "opus_model_id": route_res.genesis_meta.model_id if route_res.genesis_meta else None,
                "opus_latency_ms": route_res.genesis_meta.latency_ms if route_res.genesis_meta else 0,
                "opus_tokens": {
                    "in": route_res.genesis_meta.input_tokens,
                    "out": route_res.genesis_meta.output_tokens,
                    "cache_read": route_res.genesis_meta.cache_read_tokens,
                    "cache_write": route_res.genesis_meta.cache_creation_tokens,
                }
                if route_res.genesis_meta
                else None,
                "opus_cost_micro_usd": genesis_cost,
                "shell_qa": {
                    "species_slug": route_res.shell_output.species_slug,
                    "synthesis_ms": route_res.shell_output.synthesis_ms,
                    "torso_sha256": route_res.shell_output.torso.shell_sha256,
                    "torso_tris": route_res.shell_output.torso.tri_count,
                    "torso_bytes": route_res.shell_output.torso.byte_size,
                    "crest_sha256": route_res.shell_output.crest.shell_sha256,
                    "crest_tris": route_res.shell_output.crest.tri_count,
                    "crest_bytes": route_res.shell_output.crest.byte_size,
                    "preview_png": str(route_res.shell_output.preview_png),
                    "qa_passed": bool(
                        route_res.shell_output.torso.qa_passed and route_res.shell_output.crest.qa_passed
                    ),
                }
                if route_res.shell_output
                else None,
            }
            print(
                f"   [{label}] Haiku='{record['haiku_category']}' ({record['haiku_dominant_material']}) "
                f"-> {record['branch']} species={record['display_name']} ({record['species_id']}) "
                f"budget={record['combat_budget_pts']['total']}pt "
                f"haiku=${record['haiku_cost_micro_usd']/1e6:.6f} opus=${genesis_cost/1e6:.6f}"
            )
            return record, route_res

        # ------------------------------------------------------------------
        # TEST A: Same Object, Two Players -> CORE_SPECIES_MATCH ($0)
        # ------------------------------------------------------------------
        print("\n2. Running Test A (Same Object, Two Players -> CORE_SPECIES_MATCH)...")
        rec_a1, res_a1 = await scan_photo(
            label="Test_A1_Terracotta_Mug",
            photo_key="mug_terracotta",
            player_id="player_alice",
            scale_cm_hint=11.2,
        )
        rec_a2, res_a2 = await scan_photo(
            label="Test_A2_Cobalt_Mug",
            photo_key="mug_cobalt",
            player_id="player_bob",
            scale_cm_hint=10.5,
        )
        assert res_a1.branch == "CORE_SPECIES_MATCH", f"Expected CORE_SPECIES_MATCH for A1, got {res_a1.branch}"
        assert res_a2.branch == "CORE_SPECIES_MATCH", f"Expected CORE_SPECIES_MATCH for A2, got {res_a2.branch}"
        assert res_a1.blueprint.species_id == "species_kilnmug"
        assert res_a2.blueprint.species_id == "species_kilnmug"
        assert res_a1.cache_hit and res_a2.cache_hit
        assert res_a1.blueprint.specimen_id != res_a2.blueprint.specimen_id
        assert res_a1.blueprint.shader_uniforms.albedo_primary_rgb != res_a2.blueprint.shader_uniforms.albedo_primary_rgb
        assert rec_a1["opus_cost_micro_usd"] == 0 and rec_a2["opus_cost_micro_usd"] == 0

        # ------------------------------------------------------------------
        # TEST B: Same Object, Different Material -> MATERIAL_FORM_VARIANT ($0)
        # ------------------------------------------------------------------
        print("\n3. Running Test B (Stainless-Steel Insulated Travel Mug -> Steel-Kilnmug)...")
        rec_b1, res_b1 = await scan_photo(
            label="Test_B_Steel_Travel_Mug",
            photo_key="mug_steel_travel",
            player_id="player_commuter",
            scale_cm_hint=17.5,
        )
        assert res_b1.branch == "MATERIAL_FORM_VARIANT", (
            f"Expected MATERIAL_FORM_VARIANT for B, got {res_b1.branch} "
            f"(Haiku category={rec_b1['haiku_category']!r}, mat={rec_b1['haiku_dominant_material']!r})"
        )
        assert res_b1.blueprint.species_id == "species_kilnmug_metal_alloy"
        assert res_b1.blueprint.display_name == "Steel-Kilnmug"
        assert res_b1.blueprint.shader_uniforms.shader_variant == "metal_iridescent"
        assert res_b1.species_template.centroid_axes["conductivity"] >= 0.80
        assert "Electric" in rec_b1["ability_channels"]
        assert 975 <= res_b1.blueprint.combat_budget.total_pts <= 1000
        assert rec_b1["opus_cost_micro_usd"] == 0

        # ------------------------------------------------------------------
        # TEST C: 3 Unseen Unique Objects -> Live Opus 5.5 Genesis + Blender Shells!
        # ------------------------------------------------------------------
        print("\n4. Running Test C (3 Unseen Objects -> Live Opus 5.5 Genesis + Blender 5.2 Shells)...")
        rec_c1, res_c1 = await scan_photo(
            label="Test_C1_Vintage_35mm_Camera",
            photo_key="vintage_camera_1",
            player_id="pioneer_maya",
            scale_cm_hint=15.5,
        )
        rec_c2, res_c2 = await scan_photo(
            label="Test_C2_Running_Sneaker",
            photo_key="running_sneaker",
            player_id="pioneer_devon",
            scale_cm_hint=28.0,
        )
        rec_c3, res_c3 = await scan_photo(
            label="Test_C3_Brass_Desk_Lamp",
            photo_key="brass_desk_lamp",
            player_id="pioneer_clara",
            scale_cm_hint=34.0,
        )
        for lbl, r in (("C1", res_c1), ("C2", res_c2), ("C3", res_c3)):
            assert r.branch == "FIRST_DISCOVERY_GENESIS", f"Expected FIRST_DISCOVERY_GENESIS for {lbl}, got {r.branch}"
            assert r.genesis_meta is not None and not r.genesis_meta.is_mock
            assert r.shell_output is not None
            assert r.shell_output.torso.qa_passed and r.shell_output.crest.qa_passed
            assert r.blueprint.morphology.modular_parts.back_shell.startswith("shell:")
            assert r.blueprint.morphology.modular_parts.head_crest.startswith("shell:")
            assert 975 <= r.blueprint.combat_budget.total_pts <= 1000

        # ------------------------------------------------------------------
        # TEST C4: 2nd Vintage Film Camera (Different Color/Angle, Player 2) -> $0 Cache Hit!
        # ------------------------------------------------------------------
        print("\n5. Running Test C4 (2nd Vintage Film Camera, Player 2 -> $0 CORE_SPECIES_MATCH)...")
        rec_c4, res_c4 = await scan_photo(
            label="Test_C4_Second_Camera_Repeat",
            photo_key="vintage_camera_2",
            player_id="player_leo",
            scale_cm_hint=15.0,
        )
        assert res_c4.branch == "CORE_SPECIES_MATCH", (
            f"Expected CORE_SPECIES_MATCH for 2nd camera, got {res_c4.branch} "
            f"(Haiku='{rec_c4['haiku_category']}', mat={rec_c4['haiku_dominant_material']})"
        )
        assert res_c4.cache_hit is True
        assert res_c4.blueprint.species_id == res_c1.blueprint.species_id
        assert res_c4.blueprint.specimen_id != res_c1.blueprint.specimen_id
        assert res_c4.pioneer_player_id == "pioneer_maya"
        assert res_c4.discovery_count == 2
        assert rec_c4["opus_cost_micro_usd"] == 0

        # ------------------------------------------------------------------
        # Copy ALL synthesized rigid shell .glbs + QA artifacts byte-identically to Godot!
        # ------------------------------------------------------------------
        print("\n6. Copying synthesized rigid shells byte-identically to Godot client...")
        copied_shells: list[dict[str, Any]] = []
        for res_g in (res_c1, res_c2, res_c3):
            assert res_g.shell_output is not None
            slug = res_g.shell_output.species_slug
            for src in (
                res_g.shell_output.torso.file_path,
                res_g.shell_output.crest.file_path,
                res_g.shell_output.qa_report_path,
                res_g.shell_output.preview_png,
            ):
                if src is not None and src.is_file():
                    dst = GODOT_SHELLS_DIR / src.name
                    shutil.copy2(src, dst)
                    src_sha = hashlib.sha256(src.read_bytes()).hexdigest()
                    dst_sha = hashlib.sha256(dst.read_bytes()).hexdigest()
                    assert src_sha == dst_sha, f"Byte parity mismatch for {src.name}"
                    copied_shells.append(
                        {
                            "file": src.name,
                            "slug": slug,
                            "bytes": dst.stat().st_size,
                            "sha256": dst_sha,
                        }
                    )

        # ------------------------------------------------------------------
        # Export discovered_species_v1.json to BOTH gateway & Godot byte-identically!
        # ------------------------------------------------------------------
        print("\n7. Exporting discovered_species_v1.json fixture to gateway & Godot...")
        discovered_entries = []
        for tag, res_item, rec_item in (
            ("material_form_variant_steel_kilnmug", res_b1, rec_b1),
            ("genesis_vintage_film_camera", res_c1, rec_c1),
            ("genesis_running_sneaker", res_c2, rec_c2),
            ("genesis_brass_desk_lamp", res_c3, rec_c3),
        ):
            discovered_entries.append(
                {
                    "fixture_key": tag,
                    "route_branch": res_item.branch,
                    "pioneer_metadata": {
                        "first_discoverer_player_id": res_item.pioneer_player_id,
                        "discovered_utc": res_item.species_template.provenance.discovered_utc,
                        "discovery_count": res_item.species_template.provenance.discovery_count
                        if res_item.blueprint.species_id != res_c1.blueprint.species_id
                        else res_c4.discovery_count,
                        "parent_species_id": res_item.species_template.provenance.parent_species_id,
                        "genesis_model_id": res_item.species_template.provenance.genesis_model_id,
                        "genesis_cost_micro_usd": res_item.species_template.provenance.genesis_cost_micro_usd,
                    },
                    "species_template": res_item.species_template.model_dump(mode="json"),
                    "blueprint": res_item.blueprint.model_dump(mode="json"),
                    "m1_playable_rig": res_item.m1_playable_rig,
                }
            )

        fixture_doc = {
            "schema_version": "scanmon.discovered_species_fixture.v1",
            "adr": "ADR-008",
            "generated_utc": utc_now_iso(),
            "species_count": len(discovered_entries),
            "blueprints": [e["blueprint"] for e in discovered_entries],
            "discovered_species": discovered_entries,
        }
        fixture_json = json.dumps(fixture_doc, indent=2, sort_keys=True) + "\n"
        GATEWAY_FIXTURE_PATH.parent.mkdir(parents=True, exist_ok=True)
        GODOT_FIXTURE_PATH.parent.mkdir(parents=True, exist_ok=True)
        GATEWAY_FIXTURE_PATH.write_text(fixture_json, encoding="utf-8")
        GODOT_FIXTURE_PATH.write_text(fixture_json, encoding="utf-8")

        gw_sha = hashlib.sha256(GATEWAY_FIXTURE_PATH.read_bytes()).hexdigest()
        gd_sha = hashlib.sha256(GODOT_FIXTURE_PATH.read_bytes()).hexdigest()
        assert gw_sha == gd_sha

        total_ms = int(round((time.perf_counter() - t_start) * 1000))
        summary = {
            "status": "ALL_LIVE_TESTS_PASSED",
            "timestamp_utc": utc_now_iso(),
            "total_elapsed_ms": total_ms,
            "studio_render_ms": render_ms,
            "total_api_spend_micro_usd": total_spend_micro_usd,
            "total_api_spend_usd": round(total_spend_micro_usd / 1_000_000, 6),
            "under_4_usd_cap": total_spend_micro_usd < 4_000_000,
            "sqlite_species_count": len(repo.list_all_species_templates()),
            "sqlite_gdi_count": len(repo.list_global_discovery_index()),
            "sqlite_shells_count": len(repo.list_synthesized_shells()),
            "fixture_sha256": gw_sha,
            "copied_shells": copied_shells,
            "tests": {
                "test_a_1": rec_a1,
                "test_a_2": rec_a2,
                "test_b_steel_kilnmug": rec_b1,
                "test_c_1_camera": rec_c1,
                "test_c_2_sneaker": rec_c2,
                "test_c_3_desk_lamp": rec_c3,
                "test_c_4_camera_repeat_cache_hit": rec_c4,
            },
        }
        print("\n=== ADR-008 LIVE E2E GROWTH PROOF SUMMARY ===")
        print(json.dumps(summary, indent=2))
        return summary


def main() -> None:
    summary = asyncio.run(run_live_e2e_proof())
    if len(sys.argv) > 1 and sys.argv[1] == "--summary-out" and len(sys.argv) > 2:
        out_p = Path(sys.argv[2]).resolve()
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
