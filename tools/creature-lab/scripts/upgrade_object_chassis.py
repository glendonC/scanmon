#!/usr/bin/env python3
"""
SCANMON Object-Is-The-Body Hero Shell Re-Synthesis & Fixture Upgrade (Blender 5.2.3 LTS)
==================================================================================================
Re-synthesizes our 5 weird objects (`Crustspring`, `Grindply`, `Scrollquaver`,
`Thumbstrider`, `Glazebough`) + flagship iconic objects (`Shutterhop`, `Tockwind`, `Percolark`,
`Lacelope`) as full-scale, front-facing (`+Z` forward in glTF) `body_mode = "object_chassis"`
creatures through headless Blender 5.2.3 LTS (`synthesize_object_shell.py`), enforces 6/6 QA PASS
on EVERY single GLB, renders a crisp EEVEE Turnaround Contact Sheet, syncs byte-identical `.glb`
files into `client/godot-app/assets/creatures/shells/`, and upgrades all discovered species
fixtures to `body_mode = "object_chassis"` with matched `face_archetype`, `face_mount`, `limb_kit`,
and exact SHA-256 `shell_hashes`.
"""

from __future__ import annotations

import hashlib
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
CONTACT_SHEET = SHELLS_OUT / "wave15_object_chassis_contact_sheet.png"


def node(part: str, loc: List[float], rot: List[float], scale: List[float], zone: str, spec: float, mirror_x: bool = False) -> Dict[str, Any]:
    return {
        "part": part,
        "loc": loc,
        "rot_deg": rot,
        "scale": scale,
        "mirror_x": mirror_x,
        "zone": zone,
        "specular": spec,
    }


# Note on coordinate mapping:
# In synthesize_object_shell.py with body_mode="object_chassis" and orient_front_forward=True,
# Blender +Y rotates 180 deg around Z -> -Y (which glTF exports as +Z FORWARD facing camera!).
# So author front showcase details on +Y in Blender part-graph space; X is width; Z is up!

HERO_SPECS: Dict[str, Dict[str, Any]] = {
    "crustspring": {
        "species_id": "species_crustspring",
        "species_slug": "crustspring",
        "display_name": "Crustspring",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.45,
        "crest_offset": [0.0, 0.21, 0.0],
        "crest_scale": 1.15,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "glowing_slot_eyes",
            "face_mount": {"offset": [0.0, 0.035, 0.145], "scale": 1.02, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "stubby_mechanical_feet",
            "chassis_scale": 2.45,
            "torso_width_scale": 1.12,
            "torso_height_scale": 1.02,
            "torso_depth_scale": 0.94,
            "bevel_ratio": 0.20,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "Gleaming vintage chrome 2-slice pop-up toaster body with twin top slots and side lever",
            "accent_feature_detail": "Twin golden toasted bread slices popping out of the top slots like expressive ears",
            "specular_zone": "metallic_rim",
            "primary_color_rgb": [0.76, 0.79, 0.84],
            "secondary_color_rgb": [0.18, 0.20, 0.24],
            "accent_color_rgb": [0.90, 0.56, 0.20],
            "part_graph": {
                "torso_parts": [
                    # Main rounded chrome toaster body (wide along X, rounded dome crown)
                    node("retro_dome_housing", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [1.42, 0.92, 1.15], "primary", 0.95),
                    # Lower dark bakelite crumb-tray base skirt
                    node("decorative_band_trim", [0.0, 0.0, -0.105], [0.0, 0.0, 0.0], [1.46, 0.96, 0.90], "secondary", 0.32),
                    # Twin dark top toast-slot bays on crown
                    node("toaster_slot_bay", [0.0, 0.035, 0.118], [0.0, 0.0, 0.0], [1.10, 0.52, 0.72], "secondary", 0.25),
                    node("toaster_slot_bay", [0.0, -0.035, 0.118], [0.0, 0.0, 0.0], [1.10, 0.52, 0.72], "secondary", 0.25),
                    # Side chrome push-down lever (right side +X)
                    node("toggled_lever", [0.175, 0.0, 0.02], [0.0, 0.0, 90.0], [1.0, 1.0, 1.0], "accent", 0.88),
                    # Front lower browning dial & chrome trim strip
                    node("knurled_dial", [-0.11, 0.105, -0.045], [90.0, 0.0, 0.0], [0.82, 0.82, 0.82], "accent", 0.92),
                    node("louver_vent_grille", [0.15, 0.0, -0.02], [0.0, 90.0, 0.0], [0.70, 0.70, 0.70], "secondary", 0.50, mirror_x=True),
                ],
                "crest_parts": [
                    # Two crispy golden-brown toast slices popping straight up out of the top slots!
                    node("bread_slice_crest", [-0.055, 0.0, 0.04], [0.0, 0.0, -8.0], [1.05, 0.88, 1.12], "accent", 0.18),
                    node("bread_slice_crest", [0.055, 0.0, 0.04], [0.0, 0.0, 8.0], [1.05, 0.88, 1.12], "accent", 0.18),
                    node("decorative_band_trim", [0.0, 0.0, -0.02], [0.0, 0.0, 0.0], [0.75, 0.55, 0.60], "primary", 0.92),
                ],
            },
        },
    },
    "grindply": {
        "species_id": "species_grindply",
        "species_slug": "grindply",
        "display_name": "Grindply",
        "dominant_material": "organic_fibrous",
        "chassis_scale": 2.45,
        "crest_offset": [0.0, 0.14, -0.14],
        "crest_scale": 0.95,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "sticker_decal_eyes",
            "face_mount": {"offset": [0.0, 0.080, 0.175], "scale": 0.92, "rot_deg": [-28.0, 0.0, 0.0]},
            "limb_kit": "wheel_truck_legs",
            "chassis_scale": 2.45,
            "torso_width_scale": 0.95,
            "torso_height_scale": 0.86,
            "torso_depth_scale": 1.32,
            "bevel_ratio": 0.12,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "7-ply curved maple street skateboard deck with upturned kicktail nose and grip tape",
            "accent_feature_detail": "Dynamic sculpted tail spoiler fin and anodized truck accent trim",
            "specular_zone": "polished_trim",
            "primary_color_rgb": [0.80, 0.58, 0.32],
            "secondary_color_rgb": [0.14, 0.15, 0.18],
            "accent_color_rgb": [0.92, 0.34, 0.22],
            "part_graph": {
                "torso_parts": [
                    # Curved maple kicktail deck rotated lengthwise along Blender Y (front +Y -> glTF +Z!)
                    node("kicktail_deck", [0.0, 0.0, 0.02], [0.0, 0.0, 90.0], [1.35, 1.05, 1.15], "primary", 0.45),
                    # Dark grip-tape center deck inlay strip
                    node("rounded_housing", [0.0, 0.0, 0.044], [0.0, 0.0, 0.0], [0.64, 1.12, 0.14], "secondary", 0.15),
                    # Bold street racing stripe accent along underside
                    node("decorative_band_trim", [0.0, 0.0, -0.008], [0.0, 0.0, 90.0], [1.18, 0.52, 0.48], "accent", 0.82),
                    # Front & rear forged truck baseplates under deck
                    node("axle_truck", [0.0, 0.11, -0.030], [0.0, 0.0, 0.0], [0.90, 0.90, 0.85], "secondary", 0.90),
                    node("axle_truck", [0.0, -0.11, -0.030], [0.0, 0.0, 0.0], [0.90, 0.90, 0.85], "secondary", 0.90),
                ],
                "crest_parts": [
                    node("aero_fin", [0.0, 0.0, 0.03], [-18.0, 0.0, 0.0], [1.0, 0.9, 1.0], "accent", 0.86),
                    node("decorative_band_trim", [0.0, 0.0, -0.01], [0.0, 0.0, 0.0], [0.65, 0.55, 0.55], "primary", 0.35),
                ],
            },
        },
    },
    "scrollquaver": {
        "species_id": "species_scrollquaver",
        "species_slug": "scrollquaver",
        "display_name": "Scrollquaver",
        "dominant_material": "organic_fibrous",
        "chassis_scale": 2.65,
        "crest_offset": [0.0, 0.25, 0.0],
        "crest_scale": 1.12,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "acoustic_fhole_eyes",
            "face_mount": {"offset": [0.0, 0.015, 0.088], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "floating_orbit_parts",
            "chassis_scale": 2.65,
            "torso_width_scale": 0.96,
            "torso_height_scale": 1.24,
            "torso_depth_scale": 0.78,
            "bevel_ratio": 0.16,
            "crest_style": "tuning_peg_crown",
            "primary_feature_detail": "Hand-carved warm spruce violin figure-8 soundbox with ebony fingerboard and 4 strings",
            "accent_feature_detail": "Carved ebony violin scroll pegbox with 4 boxwood tuning pegs crowning the neck",
            "specular_zone": "polished_trim",
            "primary_color_rgb": [0.72, 0.36, 0.14],
            "secondary_color_rgb": [0.12, 0.10, 0.10],
            "accent_color_rgb": [0.94, 0.78, 0.36],
            "part_graph": {
                "torso_parts": [
                    # Upright classical violin figure-8 hourglass body
                    node("hourglass_soundbox", [0.0, 0.0, -0.01], [0.0, 0.0, 0.0], [1.05, 0.85, 1.18], "primary", 0.62),
                    # Ebony fingerboard & neck rising along top center
                    node("fretted_neck", [0.0, 0.048, 0.13], [0.0, 0.0, 0.0], [0.55, 0.55, 0.88], "secondary", 0.32),
                    # Four gleaming strings down front face
                    node("tensioned_strings", [0.0, 0.062, 0.05], [0.0, 0.0, 0.0], [0.62, 0.55, 0.95], "accent", 0.95),
                    # Carved bridge & tailpiece
                    node("decorative_band_trim", [0.0, 0.056, -0.055], [0.0, 0.0, 0.0], [0.48, 0.30, 0.52], "accent", 0.45),
                    node("rounded_housing", [0.0, 0.052, -0.11], [0.0, 0.0, 0.0], [0.24, 0.16, 0.42], "secondary", 0.30),
                ],
                "crest_parts": [
                    node("violin_scroll_headstock", [0.0, 0.0, 0.045], [0.0, 0.0, 0.0], [1.22, 1.15, 1.22], "secondary", 0.42),
                    node("knurled_dial", [0.048, 0.0, 0.015], [0.0, 90.0, 0.0], [0.55, 0.55, 0.55], "accent", 0.85, mirror_x=True),
                ],
            },
        },
    },
    "thumbstrider": {
        "species_id": "species_thumbstrider",
        "species_slug": "thumbstrider",
        "display_name": "Thumbstrider",
        "dominant_material": "polymer_plastic",
        "chassis_scale": 2.48,
        "crest_offset": [0.0, 0.17, 0.0],
        "crest_scale": 0.95,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "led_pixel_visor",
            "face_mount": {"offset": [0.0, 0.032, 0.118], "scale": 0.92, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "braided_cord_limbs",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.24,
            "torso_height_scale": 0.92,
            "torso_depth_scale": 0.86,
            "bevel_ratio": 0.18,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "Ergonomic retro dual-stick handheld game controller with D-pad, ABXY buttons & shoulder grips",
            "accent_feature_detail": "Dual receiver antennae and glowing power status bridge on top rim",
            "specular_zone": "polished_trim",
            "primary_color_rgb": [0.26, 0.44, 0.78],
            "secondary_color_rgb": [0.86, 0.88, 0.92],
            "accent_color_rgb": [0.95, 0.42, 0.24],
            "part_graph": {
                "torso_parts": [
                    # Main handheld gamepad ergonomic deck
                    node("ergonomic_grip_shell", [0.0, 0.0, 0.01], [0.0, 0.0, 0.0], [1.28, 0.96, 1.05], "primary", 0.52),
                    # Mirrored contoured left/right ergonomic grip horns
                    node("ribbed_grip_horn", [0.155, -0.01, -0.055], [0.0, 0.0, -18.0], [0.95, 0.95, 1.05], "primary", 0.44, mirror_x=True),
                    # Left D-pad cross on front face (+Y -> glTF +Z)
                    node("dpad_cross", [-0.118, 0.088, 0.015], [90.0, 0.0, 0.0], [0.92, 0.92, 0.92], "secondary", 0.60),
                    # Right 4-button ABXY cluster on front face
                    node("button_cluster", [0.118, 0.088, 0.015], [90.0, 0.0, 0.0], [0.96, 0.96, 0.96], "accent", 0.88),
                    # Dual lower thumbstick caps
                    node("thumbstick_cap", [0.068, 0.084, -0.068], [90.0, 0.0, 0.0], [0.85, 0.85, 0.85], "secondary", 0.35, mirror_x=True),
                    # Twin shoulder bumper triggers
                    node("rounded_housing", [0.11, 0.0, 0.095], [0.0, 0.0, 0.0], [0.42, 0.35, 0.16], "secondary", 0.75, mirror_x=True),
                ],
                "crest_parts": [
                    node("aero_fin", [0.06, 0.0, 0.03], [0.0, 0.0, -14.0], [0.65, 0.65, 0.90], "accent", 0.85, mirror_x=True),
                    node("decorative_band_trim", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.75, 0.45, 0.50], "secondary", 0.60),
                ],
            },
        },
    },
    "glazebough": {
        "species_id": "species_glazebough",
        "species_slug": "glazebough",
        "display_name": "Glazebough",
        "dominant_material": "ceramic_mineral",
        "chassis_scale": 2.48,
        "crest_offset": [0.0, 0.18, 0.0],
        "crest_scale": 1.38,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "carved_ceramic_eyes",
            "face_mount": {"offset": [0.0, 0.005, 0.160], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "ceramic_pot_feet",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.14,
            "torso_height_scale": 0.86,
            "torso_depth_scale": 1.08,
            "bevel_ratio": 0.16,
            "crest_style": "sculpted_ridge_crest",
            "primary_feature_detail": "Glazed celadon-teal stoneware bonsai planter pot with molded lip band and mossy soil",
            "accent_feature_detail": "Living gnarled miniature pine trunk rising into lush layered cloud-pruned foliage pads",
            "specular_zone": "polished_trim",
            "primary_color_rgb": [0.18, 0.52, 0.56],
            "secondary_color_rgb": [0.24, 0.64, 0.30],
            "accent_color_rgb": [0.54, 0.36, 0.20],
            "part_graph": {
                "torso_parts": [
                    # Main glazed stoneware bonsai planter pot
                    node("tapered_pot", [0.0, 0.0, -0.015], [0.0, 0.0, 0.0], [1.28, 1.15, 0.96], "primary", 0.78),
                    # Molded flared top rim collar
                    node("decorative_band_trim", [0.0, 0.0, 0.088], [0.0, 0.0, 0.0], [1.32, 1.18, 0.72], "primary", 0.86),
                    # Lush moss mound filling top of pot
                    node("foliage_pad", [0.0, 0.0, 0.095], [0.0, 0.0, 0.0], [1.08, 0.98, 0.55], "secondary", 0.18),
                    # Carved decorative stoneware feet bosses
                    node("claw_foot_pad", [0.11, 0.09, -0.105], [0.0, 0.0, 0.0], [0.75, 0.75, 0.65], "accent", 0.30, mirror_x=True),
                    node("claw_foot_pad", [0.11, -0.09, -0.105], [0.0, 0.0, 0.0], [0.75, 0.75, 0.65], "accent", 0.30, mirror_x=True),
                ],
                "crest_parts": [
                    # Living gnarled pine tree growing straight out of the bonsai pot!
                    node("gnarled_trunk", [0.0, 0.0, 0.04], [0.0, 0.0, 0.0], [1.25, 1.25, 1.32], "accent", 0.22),
                    node("foliage_pad", [-0.075, 0.01, 0.115], [0.0, 0.0, 8.0], [1.20, 1.12, 0.95], "secondary", 0.16),
                    node("foliage_pad", [0.075, -0.01, 0.145], [0.0, 0.0, -6.0], [1.15, 1.05, 0.92], "secondary", 0.18),
                    node("foliage_pad", [0.0, 0.0, 0.185], [0.0, 0.0, 0.0], [1.32, 1.22, 1.02], "secondary", 0.20),
                ],
            },
        },
    },
    "shutterhop": {
        "species_id": "species_shutterhop",
        "species_slug": "shutterhop",
        "display_name": "Shutterhop",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.48,
        "crest_offset": [0.0, 0.19, 0.0],
        "crest_scale": 1.08,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "aperture_lens_iris",
            "face_mount": {"offset": [0.0, -0.010, 0.132], "scale": 1.06, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "stubby_mechanical_feet",
            "chassis_scale": 2.48,
            "torso_width_scale": 1.18,
            "torso_height_scale": 0.96,
            "torso_depth_scale": 0.88,
            "bevel_ratio": 0.14,
            "crest_style": "viewfinder_flash_crown",
            "primary_feature_detail": "Vintage 35mm Leica rangefinder camera chassis with vulcanite grip, satin top plate & front lens ring",
            "accent_feature_detail": "Sculpted optical pentaprism viewfinder hump with knurled shutter dial and red release pip",
            "specular_zone": "lens_glass",
            "primary_color_rgb": [0.14, 0.16, 0.20],
            "secondary_color_rgb": [0.84, 0.86, 0.90],
            "accent_color_rgb": [0.86, 0.26, 0.18],
            "part_graph": {
                "torso_parts": [
                    # Main vulcanite rangefinder camera body
                    node("rounded_housing", [0.0, 0.0, -0.01], [0.0, 0.0, 0.0], [1.46, 0.84, 1.05], "primary", 0.24),
                    # Satin silver Leica top deck & bottom baseplate
                    node("decorative_band_trim", [0.0, 0.0, 0.092], [0.0, 0.0, 0.0], [1.48, 0.86, 0.95], "secondary", 0.92),
                    node("decorative_band_trim", [0.0, 0.0, -0.105], [0.0, 0.0, 0.0], [1.48, 0.86, 0.65], "secondary", 0.90),
                    # Front lens mount bayonet collar (frames giant aperture_lens_iris eye!)
                    node("stepped_lens_barrel", [0.0, 0.075, -0.01], [90.0, 0.0, 0.0], [1.05, 1.05, 0.65], "secondary", 0.94),
                    # Top shutter speed & rewind knurled dials
                    node("knurled_dial", [-0.115, 0.0, 0.122], [0.0, 0.0, 0.0], [0.88, 0.88, 0.78], "secondary", 0.95),
                    node("knurled_dial", [0.125, 0.0, 0.120], [0.0, 0.0, 0.0], [0.76, 0.76, 0.75], "accent", 0.92),
                    # Rangefinder viewfinder window on front upper right
                    node("bezel_ring", [0.105, 0.092, 0.055], [90.0, 0.0, 0.0], [0.35, 0.35, 0.35], "accent", 0.95),
                ],
                "crest_parts": [
                    node("viewfinder_prism", [0.0, 0.0, 0.032], [0.0, 0.0, 0.0], [1.15, 1.05, 1.05], "secondary", 0.90),
                    node("knurled_dial", [0.072, 0.0, 0.015], [0.0, 0.0, 0.0], [0.58, 0.58, 0.60], "accent", 0.94),
                ],
            },
        },
    },
    "tockwind": {
        "species_id": "species_tockwind",
        "species_slug": "tockwind",
        "display_name": "Tockwind",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.55,
        "crest_offset": [0.0, 0.22, 0.0],
        "crest_scale": 1.08,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "watch_dial_eyes",
            "face_mount": {"offset": [0.0, 0.005, 0.105], "scale": 1.04, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "floating_orbit_parts",
            "chassis_scale": 2.55,
            "torso_width_scale": 1.04,
            "torso_height_scale": 1.04,
            "torso_depth_scale": 0.76,
            "bevel_ratio": 0.18,
            "crest_style": "rotary_shade_finial",
            "primary_feature_detail": "Turned golden brass heritage pocket watch case with enameled front dial bezel",
            "accent_feature_detail": "Fluted brass winding crown stem and open pocket-watch bow ring",
            "specular_zone": "metallic_rim",
            "primary_color_rgb": [0.85, 0.66, 0.28],
            "secondary_color_rgb": [0.95, 0.92, 0.84],
            "accent_color_rgb": [0.16, 0.34, 0.68],
            "part_graph": {
                "torso_parts": [
                    # Main circular brass pocket watch outer bezel & back case
                    node("bezel_ring", [0.0, 0.0, 0.0], [90.0, 0.0, 0.0], [1.35, 1.35, 1.35], "primary", 0.96),
                    node("convex_glass_dome", [0.0, -0.02, 0.0], [90.0, 0.0, 0.0], [1.26, 1.26, 0.85], "primary", 0.92),
                    # Enamel dial face recessed on +Y (rotates to +Z forward!)
                    node("convex_glass_dome", [0.0, 0.032, 0.0], [-90.0, 0.0, 0.0], [1.14, 1.14, 0.42], "secondary", 0.68),
                    # Side chronograph pusher buttons
                    node("knurled_dial", [0.138, 0.0, 0.072], [0.0, 0.0, -32.0], [0.58, 0.58, 0.62], "accent", 0.94, mirror_x=True),
                ],
                "crest_parts": [
                    node("knurled_dial", [0.0, 0.0, 0.020], [0.0, 0.0, 0.0], [0.85, 0.85, 0.85], "primary", 0.95),
                    node("tail_bow_loop", [0.0, 0.0, 0.088], [0.0, 0.0, 0.0], [1.18, 0.95, 1.15], "primary", 0.96),
                ],
            },
        },
    },
    "percolark": {
        "species_id": "species_percolark",
        "species_slug": "percolark",
        "display_name": "Percolark",
        "dominant_material": "metal_alloy",
        "chassis_scale": 2.52,
        "crest_offset": [0.0, 0.22, 0.0],
        "crest_scale": 1.05,
        "parametric_shell_spec": {
            "archetype_motif": "compositional_part_graph",
            "body_mode": "object_chassis",
            "face_archetype": "glowing_slot_eyes",
            "face_mount": {"offset": [0.0, 0.055, 0.132], "scale": 0.90, "rot_deg": [0.0, 0.0, 0.0]},
            "limb_kit": "stubby_mechanical_feet",
            "chassis_scale": 2.52,
            "torso_width_scale": 0.96,
            "torso_height_scale": 1.20,
            "torso_depth_scale": 0.96,
            "bevel_ratio": 0.12,
            "crest_style": "rotary_shade_finial",
            "primary_feature_detail": "Faceted octagonal Italian moka espresso pot with hourglass waist, side pouring spout & black handle",
            "accent_feature_detail": "Hinged faceted aluminum lid topped with a dark bakelite steam finial knob",
            "specular_zone": "metallic_rim",
            "primary_color_rgb": [0.82, 0.84, 0.88],
            "secondary_color_rgb": [0.14, 0.14, 0.16],
            "accent_color_rgb": [0.86, 0.44, 0.18],
            "part_graph": {
                "torso_parts": [
                    # Lower octagonal boiler base
                    node("faceted_carapace", [0.0, 0.0, -0.075], [0.0, 0.0, 0.0], [0.95, 0.95, 0.78], "primary", 0.94),
                    # Cinched waist ring with safety pressure valve
                    node("decorative_band_trim", [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.76, 0.76, 0.78], "accent", 0.92),
                    # Flared upper octagonal brew chamber
                    node("tapered_pot", [0.0, 0.0, 0.075], [0.0, 0.0, 0.0], [0.98, 0.98, 0.84], "primary", 0.95),
                    # Pouring spout on left (-X)
                    node("tapered_spout", [-0.12, 0.0, 0.09], [0.0, 0.0, 180.0], [0.86, 0.86, 0.86], "primary", 0.94),
                    # Angular black bakelite C-handle on right (+X)
                    node("arched_handle", [0.135, 0.0, 0.06], [0.0, 0.0, 0.0], [0.92, 0.82, 1.05], "secondary", 0.30),
                ],
                "crest_parts": [
                    node("faceted_carapace", [0.0, 0.0, 0.015], [0.0, 0.0, 0.0], [0.72, 0.72, 0.36], "primary", 0.94),
                    node("knurled_dial", [0.0, 0.0, 0.062], [0.0, 0.0, 0.0], [0.65, 0.65, 0.78], "secondary", 0.35),
                ],
            },
        },
    },
    "lacelope": {
        "species_id": "species_lacelope",
        "species_slug": "lacelope",
        "display_name": "Lacelope",
        "dominant_material": "organic_fibrous",
        "chassis_scale": 2.40,
        "crest_offset": [0.0, 0.16, -0.05],
        "crest_scale": 1.02,
        "parametric_shell_spec": {
            "archetype_motif": "sneaker_runner",
            "body_mode": "object_chassis",
            "face_archetype": "button_stitch_eyes",
            "face_mount": {"offset": [0.0, 0.048, 0.168], "scale": 0.90, "rot_deg": [-18.0, 0.0, 0.0]},
            "limb_kit": "stubby_mechanical_feet",
            "chassis_scale": 2.40,
            "torso_width_scale": 0.96,
            "torso_height_scale": 0.96,
            "torso_depth_scale": 1.18,
            "bevel_ratio": 0.16,
            "crest_style": "tongue_collar_fin",
            "primary_feature_detail": "Sculpted athletic running sneaker body with rocker foam midsole, heel cup & stitched lace ridge",
            "accent_feature_detail": "Padded woven sneaker tongue collar crest",
            "specular_zone": "eyelet_rivets",
            "primary_color_rgb": [0.22, 0.44, 0.78],
            "secondary_color_rgb": [0.94, 0.94, 0.92],
            "accent_color_rgb": [0.92, 0.36, 0.22],
        },
    },
}

# Also upgrade remaining discovered species in fixtures cleanly to object_chassis defaults
EXTRA_CHASSIS_MAP: Dict[str, Dict[str, Any]] = {
    "species_verdelume": {
        "body_mode": "object_chassis",
        "face_archetype": "aperture_lens_iris",
        "face_mount": {"offset": [0.0, 0.02, 0.16], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
        "limb_kit": "braided_cord_limbs",
        "chassis_scale": 2.42,
    },
    "species_strumhollow": {
        "body_mode": "object_chassis",
        "face_archetype": "acoustic_fhole_eyes",
        "face_mount": {"offset": [0.0, 0.02, 0.14], "scale": 0.98, "rot_deg": [0.0, 0.0, 0.0]},
        "limb_kit": "floating_orbit_parts",
        "chassis_scale": 2.52,
    },
    "species_sonacush": {
        "body_mode": "object_chassis",
        "face_archetype": "led_pixel_visor",
        "face_mount": {"offset": [0.0, 0.02, 0.15], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
        "limb_kit": "floating_orbit_parts",
        "chassis_scale": 2.48,
    },
    "species_brothknell": {
        "body_mode": "object_chassis",
        "face_archetype": "carved_ceramic_eyes",
        "face_mount": {"offset": [0.0, 0.0, 0.17], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
        "limb_kit": "ceramic_pot_feet",
        "chassis_scale": 2.45,
    },
    "species_platenclack": {
        "body_mode": "object_chassis",
        "face_archetype": "glowing_slot_eyes",
        "face_mount": {"offset": [0.0, 0.05, 0.17], "scale": 0.96, "rot_deg": [0.0, 0.0, 0.0]},
        "limb_kit": "stubby_mechanical_feet",
        "chassis_scale": 2.44,
    },
}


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
        "SCANMON OBJECT-IS-THE-BODY HERO CHASSIS SYNTHESIS (9 SPECIES, 8 FACES, 5 LIMB KITS, 6/6 QA PASS)",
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

    for slug, spec in HERO_SPECS.items():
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

        for suffix in ("_torso.glb", "_crest.glb", "_preview.png", "_qa_report.json"):
            src = SHELLS_OUT / f"{slug}{suffix}"
            if src.is_file():
                shutil.copy2(src, GODOT_SHELLS / src.name)

        t_info = qa["shells"]["torso"]
        c_info = qa["shells"]["crest"]
        ps = spec["parametric_shell_spec"]
        synthesized[spec["species_id"]] = {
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

    compose_contact_sheet(sheet_rows, CONTACT_SHEET)
    print(f"Saved contact sheet: {CONTACT_SHEET}")

    # Patch all 4 discovered species fixture JSON files with object_chassis metadata + exact SHA-256 hashes!
    for fname in (
        "wave11_discovered_species.json",
        "discovered_species_v1.json",
        "wave5_discovered_species.json",
        "wave6_discovered_species.json",
    ):
        fpath = FIXTURES_DIR / fname
        if not fpath.is_file():
            continue
        doc = json.loads(fpath.read_text(encoding="utf-8"))
        changed = False
        for bp in doc.get("blueprints", []):
            sid = str(bp.get("species_id", ""))
            morph = bp.get("morphology", {})
            if sid in synthesized:
                info = synthesized[sid]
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
                changed = True
            elif sid in EXTRA_CHASSIS_MAP:
                extra = EXTRA_CHASSIS_MAP[sid]
                morph["body_mode"] = extra["body_mode"]
                morph["face_archetype"] = extra["face_archetype"]
                morph["face_mount"] = extra["face_mount"]
                morph["limb_kit"] = extra["limb_kit"]
                morph["chassis_scale"] = extra["chassis_scale"]
                bp["morphology"] = morph
                changed = True

        # Also update species_template records inside discovered_species array if present
        for rec in doc.get("discovered_species", []):
            tpl = rec.get("species_template")
            if not isinstance(tpl, dict):
                continue
            sid = str(tpl.get("species_id", ""))
            if sid in synthesized:
                info = synthesized[sid]
                tpl["parametric_shell_spec"] = info["parametric_shell_spec"]
                sa = tpl.get("shell_assets", {})
                sa["torso_shell_sha256"] = info["torso_sha256"]
                sa["crest_shell_sha256"] = info["crest_sha256"]
                sa["qa_passed"] = True
                tpl["shell_assets"] = sa
                changed = True
            elif sid in EXTRA_CHASSIS_MAP and isinstance(tpl.get("parametric_shell_spec"), dict):
                extra = EXTRA_CHASSIS_MAP[sid]
                tpl["parametric_shell_spec"]["body_mode"] = extra["body_mode"]
                tpl["parametric_shell_spec"]["face_archetype"] = extra["face_archetype"]
                tpl["parametric_shell_spec"]["face_mount"] = extra["face_mount"]
                tpl["parametric_shell_spec"]["limb_kit"] = extra["limb_kit"]
                tpl["parametric_shell_spec"]["chassis_scale"] = extra["chassis_scale"]
                changed = True

        if changed:
            fpath.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
            print(f"Updated fixture: {fpath.name}")

    print("WAVE 15 OBJECT-CHASSIS SHELL RE-SYNTHESIS COMPLETE!")


if __name__ == "__main__":
    main()
