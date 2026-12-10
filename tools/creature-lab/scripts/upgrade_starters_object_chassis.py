#!/usr/bin/env python3
"""
SCANMON Full-Roster "Object-Is-The-Body" Starter & Flagship Re-Sculpt + Rarity Sync
==============================================================================================
Upgrades ALL remaining host_rig starters (`Kilnmug`, `Voltcoil`, `Plushdamper`, `Lumenfacet`,
`Steel-Kilnmug`) AND older discovered species (`Verdelume`, `Strumhollow`, `Sonacush`,
`Brothknell`, `Platenclack`) to unmistakable, front-facing (`+Z` forward in glTF)
`body_mode = "object_chassis"` creatures via headless Blender 5.2.3 LTS
(`synthesize_object_shell.py`), enforces 6/6 QA PASS on EVERY `.glb`, syncs byte-identical
`.glb` files into `client/godot-app/assets/creatures/shells/`, renders a crisp EEVEE contact
sheet for visual inspection, and upgrades all 5 fixture JSONs with authentic Vision-Driven
Rarity tiers (`common` | `uncommon` | `rare` | `epic` | `mythic`), rarity-scaled power budgets,
rarity passive traits, and independent `is_first_discovery` Pioneer badges!
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List

from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = Path(__file__).resolve().parents[3]
BLENDER_BIN = Path("/opt/homebrew/bin/blender")
SYNTH_SCRIPT = REPO_ROOT / "tools" / "creature-lab" / "scripts" / "synthesize_object_shell.py"
SHELLS_OUT = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "shells"
GODOT_SHELLS = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "shells"
FIXTURES_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures"
GATEWAY_FIXTURES_DIR = REPO_ROOT / "services" / "scanmon-gateway" / "fixtures"
CONTACT_SHEET = SHELLS_OUT / "wave19_starters_object_chassis_contact_sheet.png"


def node(
    part: str,
    loc: List[float],
    rot: List[float],
    scale: List[float],
    zone: str,
    spec: float,
    mirror_x: bool = False,
) -> Dict[str, Any]:
    return {
        "part": part,
        "loc": loc,
        "rot_deg": rot,
        "scale": scale,
        "mirror_x": mirror_x,
        "zone": zone,
        "specular": spec,
    }


# Blender +Y rotates 180 deg around Z -> glTF +Z FORWARD facing camera!
WAVE19_SCULPT_SPECS: Dict[str, Dict[str, Any]] = {
    "kilnmug": {
        "species_id": "species_kilnmug",
        "species_slug": "kilnmug",
        "display_name": "Kilnmug",
        "dominant_material": "ceramic_mineral",
        "chassis_scale": 2.48,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "carved_ceramic_eyes",
            "face_mount": {"offset": [0.0, 0.015, 0.148], "scale": 1.02, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "ceramic_pot_feet",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.06,
            "torso_height_scale": 1.08,
            "torso_depth_scale": 1.06,
            "bevel_ratio": 0.18,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "Artisan speckled terracotta ceramic coffee mug body with thick rolled rim and arched C-handle",
            "accent_feature_detail": "Steaming frothy porcelain crema foam crest swirling above the glazed mug lip",
            "specular_zone": "polished_trim",
            "primary_color_rgb": [0.80, 0.42, 0.25],
            "secondary_color_rgb": [0.95, 0.91, 0.84],
            "accent_color_rgb": [0.46, 0.24, 0.14],
            "part_graph": {
                "torso_parts": [
                    # Main sturdy stoneware ceramic mug cylinder (tapered_pot inverted/upright vessel!)
                    node("tapered_pot", [0.0, 0.0, -0.01], [0.0, 0.0, 0.0], [1.14, 1.14, 1.24], "primary", 0.68),
                    # Thick dipped cream-porcelain rolled drinking lip collar at top
                    node("decorative_band_trim", [0.0, 0.0, 0.108], [0.0, 0.0, 0.0], [1.18, 1.18, 0.92], "secondary", 0.88),
                    # Raw unglazed bisque stoneware foot-ring at base for authentic material contrast
                    node("decorative_band_trim", [0.0, 0.0, -0.118], [0.0, 0.0, 0.0], [1.02, 1.02, 0.72], "accent", 0.16),
                    # Expressive chunky arched C-handle on right side (+X) - unmistakable mug silhouette!
                    node("arched_handle", [0.142, 0.0, 0.008], [0.0, 0.0, 0.0], [1.08, 0.95, 1.15], "secondary", 0.82),
                    # Recessed steaming espresso brew pool inside top rim
                    node("convex_glass_dome", [0.0, 0.0, 0.115], [0.0, 0.0, 0.0], [0.92, 0.92, 0.26], "accent", 0.92),
                ],
                "crest_parts": [
                    # Whipped porcelain steam & crema puff rising cheerfully from the mug brim!
                    node("foliage_pad", [0.0, 0.0, 0.025], [0.0, 0.0, 0.0], [1.05, 1.02, 0.72], "secondary", 0.34),
                    node("foliage_pad", [-0.045, 0.02, 0.068], [0.0, 0.0, 12.0], [0.68, 0.65, 0.62], "secondary", 0.38),
                    node("foliage_pad", [0.035, -0.015, 0.095], [0.0, 0.0, -10.0], [0.46, 0.44, 0.56], "secondary", 0.42),
                ],
            },
        },
    },
    "voltcoil": {
        "species_id": "species_voltcoil",
        "species_slug": "voltcoil",
        "display_name": "Voltcoil",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.52,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "glowing_slot_eyes",
            "face_mount": {"offset": [0.0, 0.010, 0.142], "scale": 1.04, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "floating_orbit_parts",
            "chassis_scale": 2.52,
            "torso_width_scale": 1.08,
            "torso_height_scale": 1.12,
            "torso_depth_scale": 1.04,
            "bevel_ratio": 0.16,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "Wound copper-and-cobalt induction coil chassis with stacked toroidal windings and dark visor core",
            "accent_feature_detail": "Twin copper spark-gap electrode horns crowning an anodized induction capacitor cap",
            "specular_zone": "metallic_rim",
            "primary_color_rgb": [0.84, 0.48, 0.24],
            "secondary_color_rgb": [0.16, 0.34, 0.68],
            "accent_color_rgb": [0.24, 0.86, 0.98],
            "part_graph": {
                "torso_parts": [
                    # Inner cobalt-slate insulated bobbin core
                    node("rounded_housing", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.96, 0.92, 1.18], "secondary", 0.48),
                    # Five stacked gleaming wound copper induction coil rings (iconic spring/coil profile!)
                    node("bezel_ring", [0.0, 0.0, -0.095], [0.0, 0.0, 0.0], [1.18, 1.18, 0.88], "primary", 0.96),
                    node("bezel_ring", [0.0, 0.0, -0.048], [0.0, 0.0, 0.0], [1.24, 1.24, 0.88], "primary", 0.96),
                    node("bezel_ring", [0.0, 0.0, 0.048], [0.0, 0.0, 0.0], [1.24, 1.24, 0.88], "primary", 0.96),
                    node("bezel_ring", [0.0, 0.0, 0.095], [0.0, 0.0, 0.0], [1.18, 1.18, 0.88], "primary", 0.96),
                    # Front dark visor recess bezel framing glowing_slot_eyes
                    node("toaster_slot_bay", [0.0, 0.092, 0.0], [90.0, 0.0, 0.0], [0.84, 0.56, 0.56], "secondary", 0.82),
                    # Side brass inductive terminal lugs
                    node("knurled_dial", [0.142, 0.0, 0.0], [0.0, 90.0, 0.0], [0.78, 0.78, 0.86], "accent", 0.96, mirror_x=True),
                ],
                "crest_parts": [
                    # Twin copper Tesla spark-gap prongs + glowing arc capacitor finial
                    node("decorative_band_trim", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.78, 0.78, 0.55], "secondary", 0.85),
                    node("aero_fin", [0.068, 0.0, 0.048], [0.0, 0.0, -18.0], [0.66, 0.55, 1.05], "primary", 0.96, mirror_x=True),
                    node("convex_glass_dome", [0.0, 0.0, 0.042], [0.0, 0.0, 0.0], [0.46, 0.46, 0.52], "accent", 0.98),
                ],
            },
        },
    },
    "plushdamper": {
        "species_id": "species_plushdamper",
        "species_slug": "plushdamper",
        "display_name": "Plushdamper",
        "dominant_material": "organic_fibrous",
        "chassis_scale": 2.48,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "button_stitch_eyes",
            "face_mount": {"offset": [0.0, 0.025, 0.146], "scale": 1.04, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "braided_cord_limbs",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.18,
            "torso_height_scale": 0.96,
            "torso_depth_scale": 1.02,
            "bevel_ratio": 0.28,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "Plump tufted quilted sage-wool bolster cushion body with cream whipstitch piping and corner tassels",
            "accent_feature_detail": "Cozy stitched yarn pom-bob tuft and braided blanket-stitch top seam",
            "specular_zone": "polished_trim",
            "primary_color_rgb": [0.34, 0.64, 0.52],
            "secondary_color_rgb": [0.94, 0.90, 0.80],
            "accent_color_rgb": [0.84, 0.48, 0.34],
            "part_graph": {
                "torso_parts": [
                    # Plump pillowy quilted bolster cushion body
                    node("retro_dome_housing", [0.0, 0.0, -0.005], [0.0, 0.0, 0.0], [1.38, 1.02, 1.04], "primary", 0.12),
                    # Cozy cream piped cushion border encircling the bolster
                    node("decorative_band_trim", [0.0, 0.0, -0.075], [0.0, 0.0, 0.0], [1.42, 1.05, 0.62], "secondary", 0.16),
                    # Stitched tufted corner tassels / plush pillow ears on left & right!
                    node("claw_foot_pad", [0.155, 0.0, 0.088], [0.0, 0.0, -32.0], [0.82, 0.72, 0.82], "accent", 0.18, mirror_x=True),
                    node("claw_foot_pad", [0.158, 0.0, -0.082], [0.0, 0.0, 28.0], [0.76, 0.70, 0.76], "secondary", 0.16, mirror_x=True),
                    # Soft decorative back quilt button dimple
                    node("knurled_dial", [0.0, -0.105, 0.0], [90.0, 0.0, 0.0], [0.72, 0.72, 0.52], "accent", 0.42),
                ],
                "crest_parts": [
                    # Plump knitted pom-pom yarn tuft on crown
                    node("foliage_pad", [0.0, 0.0, 0.032], [0.0, 0.0, 0.0], [0.85, 0.85, 0.82], "secondary", 0.14),
                    node("folded_leaf", [0.042, 0.0, 0.025], [0.0, 0.0, -24.0], [0.55, 0.55, 0.65], "accent", 0.18, mirror_x=True),
                ],
            },
        },
    },
    "lumenfacet": {
        "species_id": "species_lumenfacet",
        "species_slug": "lumenfacet",
        "display_name": "Lumenfacet",
        "dominant_material": "glass_crystalline",
        "chassis_scale": 2.55,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "aperture_lens_iris",
            "face_mount": {"offset": [0.0, 0.015, 0.125], "scale": 1.02, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "floating_orbit_parts",
            "chassis_scale": 2.55,
            "torso_width_scale": 1.02,
            "torso_height_scale": 1.20,
            "torso_depth_scale": 0.96,
            "bevel_ratio": 0.08,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "Hand-cut faceted borosilicate optical crystal prism suspended inside gilded brass bezel mounts",
            "accent_feature_detail": "Three-point refractive crystal diadem aligned to bend daylight into spectral beams",
            "specular_zone": "faceted_core",
            "primary_color_rgb": [0.52, 0.64, 0.96],
            "secondary_color_rgb": [0.88, 0.94, 1.00],
            "accent_color_rgb": [0.86, 0.66, 0.28],
            "part_graph": {
                "torso_parts": [
                    # Hand-cut faceted borosilicate optical prism main crystal body
                    node("faceted_carapace", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [1.14, 1.02, 1.32], "primary", 0.98),
                    # Optical lens mounting bezel framing the front aperture iris
                    node("bezel_ring", [0.0, 0.072, 0.01], [90.0, 0.0, 0.0], [0.92, 0.92, 0.80], "accent", 0.96),
                    # Floating lateral crystal prism wing-facets (mirrored)
                    node("chamfered_blade", [0.135, -0.01, 0.01], [0.0, 0.0, -18.0], [0.68, 0.62, 1.05], "secondary", 0.98, mirror_x=True),
                    # Brass equatorial optical cradle trim
                    node("decorative_band_trim", [0.0, 0.0, -0.078], [0.0, 0.0, 0.0], [0.88, 0.84, 0.56], "accent", 0.95),
                ],
                "crest_parts": [
                    # Three-point crystal spire crown
                    node("faceted_carapace", [0.0, 0.0, 0.055], [0.0, 0.0, 0.0], [0.56, 0.52, 0.92], "secondary", 0.98),
                    node("aero_fin", [0.058, 0.0, 0.032], [0.0, 0.0, -24.0], [0.58, 0.45, 0.78], "primary", 0.98, mirror_x=True),
                ],
            },
        },
    },
    "verdelume": {
        "species_id": "species_verdelume",
        "species_slug": "verdelume",
        "display_name": "Verdelume",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.48,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "aperture_lens_iris",
            "face_mount": {"offset": [0.0, 0.025, 0.145], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "braided_cord_limbs",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.12,
            "torso_height_scale": 1.08,
            "torso_depth_scale": 0.96,
            "bevel_ratio": 0.14,
            "crest_style": "rotary_shade_finial",
            "primary_feature_detail": "Heritage emerald-glass banker's desk lamp with luminous curved hood, brass yoke & weighted pedestal",
            "accent_feature_detail": "Turned brass rotary switch finial & pull-chain crest",
            "specular_zone": "shade_hood",
            "primary_color_rgb": [0.14, 0.56, 0.36],
            "secondary_color_rgb": [0.84, 0.66, 0.28],
            "accent_color_rgb": [0.98, 0.88, 0.52],
            "part_graph": {
                "torso_parts": [
                    # Curved emerald glass banker's lamp hood!
                    node("parabolic_shade", [0.0, 0.015, 0.045], [-18.0, 0.0, 0.0], [1.34, 1.08, 1.02], "primary", 0.94),
                    # Warm glowing bulb diffuser nestled inside hood
                    node("convex_glass_dome", [0.0, 0.068, 0.025], [-90.0, 0.0, 0.0], [0.82, 0.82, 0.62], "accent", 0.98),
                    # Twin brass swivel yoke arms & weighted stepped brass lamp pedestal
                    node("gooseneck_tube", [0.115, -0.02, -0.02], [0.0, 0.0, 0.0], [0.68, 0.68, 0.82], "secondary", 0.95, mirror_x=True),
                    node("tapered_pot", [0.0, -0.01, -0.095], [0.0, 0.0, 0.0], [1.05, 0.95, 0.52], "secondary", 0.94),
                ],
                "crest_parts": [
                    node("knurled_dial", [0.0, 0.0, 0.032], [0.0, 0.0, 0.0], [0.82, 0.82, 0.92], "secondary", 0.96),
                    node("tail_bow_loop", [0.0, 0.0, 0.082], [0.0, 0.0, 0.0], [0.85, 0.85, 0.85], "accent", 0.95),
                ],
            },
        },
    },
    "strumhollow": {
        "species_id": "species_strumhollow",
        "species_slug": "strumhollow",
        "display_name": "Strumhollow",
        "dominant_material": "organic_fibrous",
        "chassis_scale": 2.60,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "acoustic_fhole_eyes",
            "face_mount": {"offset": [0.0, 0.012, 0.096], "scale": 1.00, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "floating_orbit_parts",
            "chassis_scale": 2.60,
            "torso_width_scale": 1.04,
            "torso_height_scale": 1.22,
            "torso_depth_scale": 0.82,
            "bevel_ratio": 0.16,
            "crest_style": "tuning_peg_crown",
            "primary_feature_detail": "Warm cedar acoustic guitar dreadnought soundbox with inlaid rosette, bridge & six gleaming bronze strings",
            "accent_feature_detail": "Slotted headstock crown with gleaming brass tuning pegs",
            "specular_zone": "polished_trim",
            "primary_color_rgb": [0.80, 0.52, 0.26],
            "secondary_color_rgb": [0.24, 0.14, 0.09],
            "accent_color_rgb": [0.94, 0.78, 0.36],
            "part_graph": {
                "torso_parts": [
                    node("hourglass_soundbox", [0.0, 0.0, -0.015], [0.0, 0.0, 0.0], [1.18, 0.92, 1.18], "primary", 0.56),
                    node("bezel_ring", [0.0, 0.062, 0.015], [90.0, 0.0, 0.0], [0.68, 0.68, 0.52], "accent", 0.72),
                    node("fretted_neck", [0.0, 0.046, 0.135], [0.0, 0.0, 0.0], [0.62, 0.56, 0.85], "secondary", 0.34),
                    node("tensioned_strings", [0.0, 0.064, 0.045], [0.0, 0.0, 0.0], [0.72, 0.55, 0.96], "accent", 0.95),
                    node("decorative_band_trim", [0.0, 0.058, -0.072], [0.0, 0.0, 0.0], [0.62, 0.32, 0.50], "secondary", 0.38),
                ],
                "crest_parts": [
                    node("rounded_housing", [0.0, 0.0, 0.042], [0.0, 0.0, 0.0], [0.52, 0.32, 0.78], "secondary", 0.42),
                    node("knurled_dial", [0.058, 0.0, 0.025], [0.0, 90.0, 0.0], [0.56, 0.56, 0.56], "accent", 0.92, mirror_x=True),
                    node("knurled_dial", [0.058, 0.0, 0.062], [0.0, 90.0, 0.0], [0.56, 0.56, 0.56], "accent", 0.92, mirror_x=True),
                ],
            },
        },
    },
    "sonacush": {
        "species_id": "species_sonacush",
        "species_slug": "sonacush",
        "display_name": "Sonacush",
        "dominant_material": "composite_hybrid",
        "chassis_scale": 2.48,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "led_pixel_visor",
            "face_mount": {"offset": [0.0, 0.020, 0.128], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "floating_orbit_parts",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.24,
            "torso_height_scale": 1.02,
            "torso_depth_scale": 0.92,
            "bevel_ratio": 0.20,
            "crest_style": "headband_arch",
            "primary_feature_detail": "Studio monitoring over-ear headphones with acoustic mesh housings, plush leather earpads & spring headband",
            "accent_feature_detail": "Stitched studio spring-steel headband arch with anodized L/R swivel hinges",
            "specular_zone": "metallic_rim",
            "primary_color_rgb": [0.16, 0.19, 0.24],
            "secondary_color_rgb": [0.84, 0.86, 0.90],
            "accent_color_rgb": [0.92, 0.42, 0.22],
            "part_graph": {
                "torso_parts": [
                    # Central acoustic visor hub + twin massive over-ear headphone cans on left/right!
                    node("rounded_housing", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [1.05, 0.82, 0.88], "primary", 0.36),
                    node("bezel_ring", [0.145, 0.0, -0.01], [0.0, 90.0, 0.0], [1.08, 1.08, 1.02], "secondary", 0.92, mirror_x=True),
                    node("convex_glass_dome", [0.155, 0.0, -0.01], [0.0, 90.0, 0.0], [0.92, 0.92, 0.82], "primary", 0.28, mirror_x=True),
                    node("louver_vent_grille", [0.168, 0.0, -0.01], [0.0, 90.0, 0.0], [0.68, 0.68, 0.68], "accent", 0.88, mirror_x=True),
                    node("headband_arch", [0.0, 0.0, 0.075], [0.0, 0.0, 0.0], [1.22, 0.88, 1.05], "primary", 0.34),
                ],
                "crest_parts": [
                    node("headband_arch", [0.0, 0.0, 0.025], [0.0, 0.0, 0.0], [0.95, 0.72, 0.78], "accent", 0.76),
                    node("decorative_band_trim", [0.0, 0.0, 0.055], [0.0, 0.0, 0.0], [0.68, 0.45, 0.45], "secondary", 0.92),
                ],
            },
        },
    },
    "brothknell": {
        "species_id": "species_brothknell",
        "species_slug": "brothknell",
        "display_name": "Brothknell",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.48,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "carved_ceramic_eyes",
            "face_mount": {"offset": [0.0, 0.005, 0.162], "scale": 1.00, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "ceramic_pot_feet",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.20,
            "torso_height_scale": 0.94,
            "torso_depth_scale": 1.14,
            "bevel_ratio": 0.16,
            "crest_style": "rotary_shade_finial",
            "primary_feature_detail": "Heavy flame-enameled cast-iron Dutch oven stew pot with twin loop ear-handles & cast lid",
            "accent_feature_detail": "Domed enameled Dutch oven lid crowned with a gleaming turned brass finial knob",
            "specular_zone": "metallic_rim",
            "primary_color_rgb": [0.76, 0.24, 0.18],
            "secondary_color_rgb": [0.16, 0.16, 0.18],
            "accent_color_rgb": [0.90, 0.72, 0.28],
            "part_graph": {
                "torso_parts": [
                    # Heavy wide enameled cast-iron stew pot body
                    node("tapered_pot", [0.0, 0.0, -0.02], [0.0, 0.0, 0.0], [1.34, 1.24, 0.96], "primary", 0.78),
                    # Cast-iron rim flange
                    node("decorative_band_trim", [0.0, 0.0, 0.072], [0.0, 0.0, 0.0], [1.38, 1.28, 0.78], "secondary", 0.42),
                    # Twin sturdy side cast-iron loop handles (mirrored left & right!)
                    node("arched_handle", [0.162, 0.0, 0.032], [0.0, 0.0, 0.0], [0.78, 0.85, 0.72], "primary", 0.72, mirror_x=True),
                    # Domed heavy stew lid resting on rim
                    node("convex_glass_dome", [0.0, 0.0, 0.088], [0.0, 0.0, 0.0], [1.24, 1.16, 0.46], "primary", 0.82),
                ],
                "crest_parts": [
                    # Gleaming brass Dutch oven lid finial knob + concentric cast-iron lid rings
                    node("bezel_ring", [0.0, 0.0, 0.012], [0.0, 0.0, 0.0], [0.86, 0.86, 0.48], "primary", 0.78),
                    node("knurled_dial", [0.0, 0.0, 0.052], [0.0, 0.0, 0.0], [0.85, 0.85, 0.92], "accent", 0.96),
                ],
            },
        },
    },
    "platenclack": {
        "species_id": "species_platenclack",
        "species_slug": "platenclack",
        "display_name": "Platenclack",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.48,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "glowing_slot_eyes",
            "face_mount": {"offset": [0.0, 0.042, 0.148], "scale": 0.98, "rot_deg": [-10.0, 0.0, 0.0]},
            "limb_kit": "stubby_mechanical_feet",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.24,
            "torso_height_scale": 0.96,
            "torso_depth_scale": 1.06,
            "bevel_ratio": 0.16,
            "crest_style": "bookmark_ribbon_crest",
            "primary_feature_detail": "Antique glossy-black mechanical typewriter with terraced round keybank, roller platen & carriage return arm",
            "accent_feature_detail": "Fresh ivory parchment paper sheet rising cleanly from the rubber platen roller",
            "specular_zone": "metallic_rim",
            "primary_color_rgb": [0.14, 0.18, 0.22],
            "secondary_color_rgb": [0.92, 0.89, 0.82],
            "accent_color_rgb": [0.86, 0.66, 0.26],
            "part_graph": {
                "torso_parts": [
                    # Cast-iron vintage typewriter rear chassis
                    node("retro_dome_housing", [0.0, -0.025, 0.005], [0.0, 0.0, 0.0], [1.38, 0.92, 1.04], "primary", 0.72),
                    # Sloped front keybank deck + terraced mechanical key clusters
                    node("rounded_housing", [0.0, 0.068, -0.055], [22.0, 0.0, 0.0], [1.28, 0.62, 0.45], "primary", 0.56),
                    node("button_cluster", [-0.072, 0.095, -0.032], [66.0, 0.0, 0.0], [0.95, 0.85, 0.85], "secondary", 0.75),
                    node("button_cluster", [0.072, 0.095, -0.032], [66.0, 0.0, 0.0], [0.95, 0.85, 0.85], "secondary", 0.75),
                    # Wide rubber platen cylinder + twin brass platen knobs + chrome carriage return lever!
                    node("axle_truck", [0.0, -0.025, 0.102], [0.0, 0.0, 0.0], [1.46, 0.92, 0.92], "primary", 0.48),
                    node("knurled_dial", [0.168, -0.025, 0.102], [0.0, 90.0, 0.0], [0.76, 0.76, 0.85], "accent", 0.95, mirror_x=True),
                    node("toggled_lever", [-0.152, 0.035, 0.112], [0.0, 0.0, -75.0], [0.92, 0.92, 0.92], "accent", 0.95),
                ],
                "crest_parts": [
                    # Crisp ivory parchment sheet rising out of the typewriter platen roller!
                    node("bread_slice_crest", [0.0, -0.015, 0.055], [-10.0, 0.0, 0.0], [1.45, 0.45, 1.15], "secondary", 0.18),
                    node("decorative_band_trim", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [1.22, 0.48, 0.42], "accent", 0.92),
                ],
            },
        },
    },
}

# Authentic Vision-Driven Rarity & Passive Trait assignments across ALL 19 fixture species
SPECIES_RARITY_CATALOG: Dict[str, Dict[str, Any]] = {
    "species_kilnmug": {
        "rarity_tier": "common",
        "rarity_score": 22,
        "breakdown": {"real_world_scarcity": 16, "craftsmanship_complexity": 26, "material_preciousness": 24, "specimen_uniqueness": 22, "rationale": "Everyday glazed terracotta coffee mug with rapid 0.75x evolution growth."},
        "is_first_discovery": False,
        "passive": None,
    },
    "species_kilnmug_metal_alloy": {
        "rarity_tier": "uncommon",
        "rarity_score": 44,
        "breakdown": {"real_world_scarcity": 38, "craftsmanship_complexity": 48, "material_preciousness": 48, "specimen_uniqueness": 44, "rationale": "Vacuum-insulated brushed steel commuter vessel variant."},
        "is_first_discovery": False,
        "passive": None,
    },
    "species_plushdamper": {
        "rarity_tier": "common",
        "rarity_score": 20,
        "breakdown": {"real_world_scarcity": 18, "craftsmanship_complexity": 24, "material_preciousness": 20, "specimen_uniqueness": 20, "rationale": "Everyday quilted wool bolster cushion with swift 0.75x evolution curve."},
        "is_first_discovery": False,
        "passive": None,
    },
    "species_voltcoil": {
        "rarity_tier": "uncommon",
        "rarity_score": 48,
        "breakdown": {"real_world_scarcity": 44, "craftsmanship_complexity": 54, "material_preciousness": 48, "specimen_uniqueness": 46, "rationale": "Precision-wound copper-steel induction spring with engineered torque."},
        "is_first_discovery": False,
        "passive": None,
    },
    "species_lumenfacet": {
        "rarity_tier": "epic",
        "rarity_score": 78,
        "breakdown": {"real_world_scarcity": 76, "craftsmanship_complexity": 80, "material_preciousness": 82, "specimen_uniqueness": 76, "rationale": "Hand-cut borosilicate optical prism with dual-channel refraction craft."},
        "is_first_discovery": False,
        "passive": ("trait_prismatic_synergy", "Prismatic Synergy", "Dual-Channel Synergy (Optical + Thermal): Refracted beams ignite Superheated surfaces for +18% burn."),
    },
    "species_shutterhop": {
        "rarity_tier": "rare",
        "rarity_score": 68,
        "breakdown": {"real_world_scarcity": 66, "craftsmanship_complexity": 74, "material_preciousness": 64, "specimen_uniqueness": 70, "rationale": "Precision mechanical 35mm vintage rangefinder camera with glass optics."},
        "is_first_discovery": True,
        "passive": ("trait_shutter_focus", "Shutter Focus", "Locks aperture on windup: Optical & Kinetic strikes gain +15% poise break on primed foes."),
    },
    "species_lacelope": {
        "rarity_tier": "uncommon",
        "rarity_score": 46,
        "breakdown": {"real_world_scarcity": 38, "craftsmanship_complexity": 54, "material_preciousness": 44, "specimen_uniqueness": 50, "rationale": "Multi-layered athletic running sneaker combining knit mesh & rocker foam."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_verdelume": {
        "rarity_tier": "uncommon",
        "rarity_score": 52,
        "breakdown": {"real_world_scarcity": 50, "craftsmanship_complexity": 54, "material_preciousness": 54, "specimen_uniqueness": 52, "rationale": "Heritage emerald-glass & brushed-brass banker's desk lamp."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_tockwind": {
        "rarity_tier": "epic",
        "rarity_score": 82,
        "breakdown": {"real_world_scarcity": 80, "craftsmanship_complexity": 88, "material_preciousness": 80, "specimen_uniqueness": 82, "rationale": "Engraved brass skeleton pocket watch with intricate balance-wheel horology."},
        "is_first_discovery": True,
        "passive": ("trait_chrono_escapement", "Chrono Escapement", "Dual-Channel Synergy (Optical + Electric): Perfect Dodges trigger 1.35x Chrono Surge haste."),
    },
    "species_strumhollow": {
        "rarity_tier": "rare",
        "rarity_score": 66,
        "breakdown": {"real_world_scarcity": 62, "craftsmanship_complexity": 72, "material_preciousness": 64, "specimen_uniqueness": 68, "rationale": "Luthier-crafted spruce acoustic guitar with resonant soundbox."},
        "is_first_discovery": True,
        "passive": ("trait_harmonic_resonance", "Harmonic Resonance", "Resonant soundbox chords echo across plazas, boosting Acoustic reaction radius +18%."),
    },
    "species_sonacush": {
        "rarity_tier": "uncommon",
        "rarity_score": 48,
        "breakdown": {"real_world_scarcity": 42, "craftsmanship_complexity": 56, "material_preciousness": 46, "specimen_uniqueness": 48, "rationale": "Multi-material studio monitoring headphones with acoustic transducers."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_percolark": {
        "rarity_tier": "uncommon",
        "rarity_score": 49,
        "breakdown": {"real_world_scarcity": 44, "craftsmanship_complexity": 54, "material_preciousness": 48, "specimen_uniqueness": 52, "rationale": "Faceted cast-aluminum Italian moka espresso boiler."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_brothknell": {
        "rarity_tier": "uncommon",
        "rarity_score": 47,
        "breakdown": {"real_world_scarcity": 42, "craftsmanship_complexity": 48, "material_preciousness": 52, "specimen_uniqueness": 48, "rationale": "Heavy flame-enameled cast-iron Dutch oven with thermal mass."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_platenclack": {
        "rarity_tier": "epic",
        "rarity_score": 79,
        "breakdown": {"real_world_scarcity": 78, "craftsmanship_complexity": 84, "material_preciousness": 74, "specimen_uniqueness": 82, "rationale": "Antique mechanical cast-iron typewriter with linkage escapement & bell."},
        "is_first_discovery": True,
        "passive": ("trait_carriage_cascade", "Carriage Cascade", "Dual-Channel Synergy (Kinetic + Acoustic): Every 3rd mechanical strike fires a shockwave chime."),
    },
    "species_crustspring": {
        "rarity_tier": "uncommon",
        "rarity_score": 45,
        "breakdown": {"real_world_scarcity": 38, "craftsmanship_complexity": 52, "material_preciousness": 46, "specimen_uniqueness": 46, "rationale": "Vintage chrome 2-slice pop-up toaster with spring-latch thermal bay."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_grindply": {
        "rarity_tier": "uncommon",
        "rarity_score": 47,
        "breakdown": {"real_world_scarcity": 40, "craftsmanship_complexity": 52, "material_preciousness": 46, "specimen_uniqueness": 52, "rationale": "7-ply maple street skateboard deck with forged trucks & urethane wheels."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_scrollquaver": {
        "rarity_tier": "rare",
        "rarity_score": 70,
        "breakdown": {"real_world_scarcity": 68, "craftsmanship_complexity": 76, "material_preciousness": 68, "specimen_uniqueness": 70, "rationale": "Hand-carved spruce & maple acoustic violin with ebony scroll pegbox."},
        "is_first_discovery": True,
        "passive": ("trait_harmonic_resonance", "Harmonic Resonance", "Sustained string overtones amplify Acoustic & Fluid combo chains by +14%."),
    },
    "species_thumbstrider": {
        "rarity_tier": "uncommon",
        "rarity_score": 46,
        "breakdown": {"real_world_scarcity": 38, "craftsmanship_complexity": 56, "material_preciousness": 42, "specimen_uniqueness": 50, "rationale": "Ergonomic dual-stick retro handheld game controller."},
        "is_first_discovery": True,
        "passive": None,
    },
    "species_glazebough": {
        "rarity_tier": "rare",
        "rarity_score": 68,
        "breakdown": {"real_world_scarcity": 66, "craftsmanship_complexity": 70, "material_preciousness": 66, "specimen_uniqueness": 72, "rationale": "Living cloud-pruned miniature pine bonsai rooted in celadon stoneware."},
        "is_first_discovery": True,
        "passive": ("trait_rooted_sap", "Rooted Sap", "Living botanical core regenerates +6% poise per second while anchored on Wet or Stone terrain."),
    },
}

TIER_BUDGET_SPECS: Dict[str, tuple[int, int, float]] = {
    "common": (300, 100, 0.75),
    "uncommon": (350, 150, 1.00),
    "rare": (420, 220, 1.25),
    "epic": (500, 300, 1.50),
    "mythic": (580, 390, 1.85),
}


def scale_stats_dict(stats: Dict[str, int], target_sum: int) -> Dict[str, int]:
    keys = ["coherence_max", "poise_max", "speed_rating", "recovery_rating", "capacity_rating"]
    raw = [int(stats.get(k, 70)) for k in keys]
    raw_sum = max(1, sum(raw))
    vals = [max(35, min(200, int(round(v * target_sum / raw_sum)))) for v in raw]
    diff = target_sum - sum(vals)
    idx = 0
    while diff != 0 and idx < 500:
        slot = idx % 5
        if diff > 0 and vals[slot] < 200:
            vals[slot] += 1
            diff -= 1
        elif diff < 0 and vals[slot] > 35:
            vals[slot] -= 1
            diff += 1
        idx += 1
    return {k: vals[i] for i, k in enumerate(keys)}


def compose_contact_sheet(rows: List[Dict[str, Any]], out_png: Path) -> None:
    header_h = 56
    row_h = 34
    pad = 12
    tile_w, tile_h = 1024, 512
    total_w = tile_w + 2 * pad
    total_h = header_h + len(rows) * (tile_h + row_h + pad) + pad
    canvas = Image.new("RGB", (total_w, total_h), (12, 14, 19))
    draw = ImageDraw.Draw(canvas)
    try:
        f_hdr = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 17)
        f_row = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 13)
    except OSError:
        f_hdr = ImageFont.load_default()
        f_row = ImageFont.load_default()

    draw.rectangle((0, 0, total_w, header_h), fill=(20, 23, 32))
    draw.text(
        (pad, 18),
        "SCANMON OBJECT-IS-THE-BODY STARTERS & FLAGSHIPS RE-SCULPT (9 SPECIES, 6/6 QA PASS)",
        fill=(250, 248, 245),
        font=f_hdr,
    )
    y = header_h + pad
    for idx, r in enumerate(rows, 1):
        label = (
            f"{idx}. {r['display_name']}  |  face={r['face_archetype']}  |  limbs={r['limb_kit']}  |  "
            f"tris={r['torso_tris']}T+{r['crest_tris']}C  |  bytes={r['torso_bytes']//1024}KB+{r['crest_bytes']//1024}KB  |  6/6 QA PASS"
        )
        draw.rectangle((pad, y, pad + tile_w, y + row_h), fill=(29, 33, 46))
        draw.text((pad + 10, y + 8), label, fill=(240, 242, 248), font=f_row)
        y += row_h
        img = Image.open(r["preview_png"]).convert("RGB")
        if img.size != (tile_w, tile_h):
            img = img.resize((tile_w, tile_h), Image.Resampling.LANCZOS)
        canvas.paste(img, (pad, y))
        y += tile_h + pad

    canvas.save(out_png, format="PNG", optimize=True)


def main() -> None:
    SHELLS_OUT.mkdir(parents=True, exist_ok=True)
    GODOT_SHELLS.mkdir(parents=True, exist_ok=True)

    synthesized: Dict[str, Dict[str, Any]] = {}
    sheet_rows: List[Dict[str, Any]] = []

    for slug, spec in WAVE19_SCULPT_SPECS.items():
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as tf:
            json.dump(spec, tf, indent=2)
            spec_path = Path(tf.name)
        try:
            cmd = [
                str(BLENDER_BIN),
                "--background",
                "--python-exit-code", "1",
                "--python", str(SYNTH_SCRIPT),
                "--",
                "--spec", str(spec_path),
                "--out", str(SHELLS_OUT),
            ]
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
            if proc.returncode != 0:
                print(f"FAIL synthesizing {slug}:\n{proc.stdout[-800:]}\n{proc.stderr[-800:]}", file=sys.stderr)
                sys.exit(1)
        finally:
            spec_path.unlink(missing_ok=True)

        qa_path = SHELLS_OUT / f"{slug}_qa_report.json"
        qa = json.loads(qa_path.read_text(encoding="utf-8"))
        assert qa.get("qa_passed") is True, f"QA failed for {slug}: {qa.get('failures')}"

        # Sync ONLY .glb binaries + qa_report into Godot (keep heavy preview PNGs out of res://!)
        for suffix in ("_torso.glb", "_crest.glb"):
            src = SHELLS_OUT / f"{slug}{suffix}"
            assert src.is_file()
            shutil.copy2(src, GODOT_SHELLS / src.name)

        t_info = qa["shells"]["torso"]
        c_info = qa["shells"]["crest"]
        ps = spec["parametric_shell_spec"]
        synthesized[spec["species_id"]] = {
            "slug": slug,
            "torso_sha256": t_info["sha256"],
            "crest_sha256": c_info["sha256"],
            "body_mode": "object_chassis",
            "face_archetype": ps["face_archetype"],
            "face_mount": ps["face_mount"],
            "limb_kit": ps["limb_kit"],
            "chassis_scale": ps["chassis_scale"],
            "parametric_shell_spec": ps,
        }
        sheet_rows.append({
            "display_name": spec["display_name"],
            "face_archetype": ps["face_archetype"],
            "limb_kit": ps["limb_kit"],
            "torso_tris": t_info["tri_count"],
            "crest_tris": c_info["tri_count"],
            "torso_bytes": t_info["byte_size"],
            "crest_bytes": c_info["byte_size"],
            "preview_png": SHELLS_OUT / f"{slug}_preview.png",
        })
        print(
            f"OK {spec['display_name']:14s} face={ps['face_archetype']:20s} limbs={ps['limb_kit']:22s} "
            f"tris={t_info['tri_count']:4d}T+{c_info['tri_count']:4d}C  6/6 QA PASS"
        )

    # Also map Steel-Kilnmug to Kilnmug's sculpted mug object-chassis with glowing_slot_eyes & stubby_mechanical_feet!
    km = synthesized["species_kilnmug"]
    synthesized["species_kilnmug_metal_alloy"] = {
        "slug": "kilnmug",
        "torso_sha256": km["torso_sha256"],
        "crest_sha256": km["crest_sha256"],
        "body_mode": "object_chassis",
        "face_archetype": "glowing_slot_eyes",
        "face_mount": {"offset": [0.0, 0.015, 0.148], "scale": 1.00, "rot_deg": [0.0, 0.0, 0.0]},
        "limb_kit": "stubby_mechanical_feet",
        "chassis_scale": 2.48,
        "parametric_shell_spec": km["parametric_shell_spec"],
    }

    compose_contact_sheet(sheet_rows, CONTACT_SHEET)
    print(f"Saved contact sheet: {CONTACT_SHEET}")

    # Patch ALL 5 Godot fixture JSONs cleanly with object_chassis shells + authentic Vision-Driven Rarity & power!
    for fname in (
        "golden_blueprints.json",
        "discovered_species_v1.json",
        "wave5_discovered_species.json",
        "wave6_discovered_species.json",
        "wave11_discovered_species.json",
    ):
        fpath = FIXTURES_DIR / fname
        if not fpath.is_file():
            continue
        doc = json.loads(fpath.read_text(encoding="utf-8"))
        for bp in doc.get("blueprints", []):
            sid = str(bp.get("species_id", ""))
            # 1. Object-Chassis upgrade for starters & remaining flagships
            if sid in synthesized:
                info = synthesized[sid]
                morph = bp.get("morphology", {})
                parts = morph.get("modular_parts", {})
                parts["back_shell"] = f"shell:{info['slug']}_torso"
                parts["head_crest"] = f"shell:{info['slug']}_crest"
                morph["modular_parts"] = parts
                morph["body_mode"] = "object_chassis"
                morph["face_archetype"] = info["face_archetype"]
                morph["face_mount"] = info["face_mount"]
                morph["limb_kit"] = info["limb_kit"]
                morph["chassis_scale"] = info["chassis_scale"]
                morph["shell_hashes"] = {
                    "torso_sha256": info["torso_sha256"],
                    "crest_sha256": info["crest_sha256"],
                }
                bp["morphology"] = morph

            # 2. Vision-Driven Rarity Tier, Rarity-Scaled Power Budget, Passive Trait & Pioneer Independence
            rcat = SPECIES_RARITY_CATALOG.get(sid)
            if rcat is not None:
                rtier = rcat["rarity_tier"]
                stats_pts, passive_pts, xp_mult = TIER_BUDGET_SPECS[rtier]
                tax = bp.get("taxonomy", {})
                tax["rarity_tier"] = rtier
                tax["rarity_score"] = rcat["rarity_score"]
                tax["rarity_breakdown"] = rcat["breakdown"]
                tax["is_first_discovery"] = bool(rcat["is_first_discovery"])
                tax["evolution_stage"] = 1
                bp["taxonomy"] = tax

                cb = bp.get("combat_budget", {})
                abl_pts = int(cb.get("abilities_pts", 488))
                cb["stats"] = scale_stats_dict(cb.get("stats", {}), stats_pts)
                cb["stats_pts"] = stats_pts
                cb["passive_pts"] = passive_pts
                cb["total_pts"] = stats_pts + passive_pts + abl_pts
                cb["rarity_tier"] = rtier
                cb["xp_curve_mult"] = xp_mult
                cb["evolution_stage"] = 1
                cb["evolution_stat_mult"] = 1.0
                cb["evolution_applied"] = False
                if rcat["passive"] is not None:
                    pid, plbl, pdesc = rcat["passive"]
                    cb["rarity_passive_id"] = pid
                    cb["rarity_passive_label"] = plbl
                    cb["rarity_passive_desc"] = pdesc
                else:
                    cb["rarity_passive_id"] = None
                    cb["rarity_passive_label"] = None
                    cb["rarity_passive_desc"] = None
                bp["combat_budget"] = cb

        # Also patch discovered_species template records if present
        for rec in doc.get("discovered_species", []):
            tpl = rec.get("species_template")
            if not isinstance(tpl, dict):
                continue
            sid = str(tpl.get("species_id", ""))
            if sid in synthesized:
                info = synthesized[sid]
                tpl["parametric_shell_spec"] = info["parametric_shell_spec"]
                sa = tpl.get("shell_assets", {})
                sa["torso_shell_id"] = f"shell:{info['slug']}_torso"
                sa["torso_shell_sha256"] = info["torso_sha256"]
                sa["crest_shell_id"] = f"shell:{info['slug']}_crest"
                sa["crest_shell_sha256"] = info["crest_sha256"]
                sa["qa_passed"] = True
                tpl["shell_assets"] = sa
            rcat = SPECIES_RARITY_CATALOG.get(sid)
            if rcat is not None:
                tpl["rarity_tier"] = rcat["rarity_tier"]
                tpl["rarity_passive_id"] = rcat["passive"][0] if rcat["passive"] else None

        fpath.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
        print(f"Updated fixture: {fpath.name}")

    # Keep gateway golden_blueprints.json in exact parity with Godot golden_blueprints.json!
    if GATEWAY_FIXTURES_DIR.is_dir():
        shutil.copy2(FIXTURES_DIR / "golden_blueprints.json", GATEWAY_FIXTURES_DIR / "golden_blueprints.json")
        print("Synced gateway fixtures/golden_blueprints.json!")

    print("WAVE 19 STARTER & FLAGSHIP OBJECT-CHASSIS + RARITY UPGRADE COMPLETE!")


if __name__ == "__main__":
    main()
