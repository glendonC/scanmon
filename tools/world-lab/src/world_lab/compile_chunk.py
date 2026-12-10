"""Pure-NYC City IR Compiler for Scanmon World Lab.

Compiles verified offline NYC Open Data snapshots (zero OSM mixing) into
schema-validated 256 m x 256 m local-ENU world chunks with 64 m visual sub-chunks,
9-bit semantic material masks, real DEP hydrants & street trees, curated
Washington Square Park landmark overrides, and data-driven non-overlapping
walkable zones.
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
import time
from collections import Counter
from pathlib import Path
from typing import Any

from jsonschema import Draft202012Validator

from world_lab.config import (
    CHUNK_SIZE_M,
    CITY_ID,
    CITY_MANIFEST_FILENAME,
    CITY_MANIFEST_SCHEMA_VERSION,
    HALF_CHUNK_M,
    LICENSE_MODE,
    MAT_BRITTLE,
    MAT_CLIMBABLE_LAUNCH,
    MAT_FERROUS,
    MAT_MOVABLE_PROP,
    MAT_PRESSURIZED_WATER,
    MAT_RESONANT,
    MAT_THERMAL_IGNITABLE,
    MATERIAL_TAG_BITS,
    OUTPUTS_DIR,
    PILOT_CHUNKS,
    RAW_DATA_DIR,
    SCHEMA_PATH,
    SCHEMA_VERSION,
    US_SURVEY_FOOT_TO_M,
    VISUAL_SUBCHUNK_SIZE_M,
    ChunkSpec,
)
from world_lab.fetch_nyc import verify_provenance_lock
from world_lab.geometry import (
    LocalEnuProjector,
    Point2D,
    clip_polygon_aabb,
    point_in_polygon,
    polygon_area,
    polygon_centroid,
    simplify_polygon_collinear,
    synthesize_walkable_zones,
)

# Historical / Civic Landmark BINs in Washington Square Park Pilot:
#   1088400: Washington Square Arch (suppressed as raw box extrusion; rendered via sculpted wsp_override_arch_landmark)
#   1008717: Judson Memorial Church (1893, Stanford White)
ARCH_LANDMARK_BIN: str = "1088400"
LANDMARK_BINS: frozenset[str] = frozenset({ARCH_LANDMARK_BIN, "1008717"})

# Filtering & simplification thresholds
MIN_BUILDING_AREA_M2 = 8.0
MIN_PARK_AREA_M2 = 25.0
COLLINEAR_TOL_M = 0.22
MIN_EDGE_M = 0.22
HOUSTON_SOHO_LAT_THRESHOLD = 40.7296


def _clamp(val: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, val))


def _round_pt(pt: Point2D) -> list[float]:
    return [round(pt[0], 3), round(pt[1], 3)]


def _compute_subchunk_xy(cx: float, cz: float) -> list[int]:
    """Map local-ENU (x, z) in [-128, 128] to 4x4 visual sub-chunk index [0..3, 0..3]."""
    sx = int(math.floor((cx + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M))
    sz = int(math.floor((cz + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M))
    return [max(0, min(3, sx)), max(0, min(3, sz))]


def _parse_int_or_none(value: Any) -> int | None:
    if value is None or value == "":
        return None
    try:
        parsed = int(float(value))
        return parsed if parsed > 0 else None
    except (TypeError, ValueError):
        return None


def _parse_height_m(record: dict[str, Any]) -> float:
    raw = record.get("height_roof")
    if raw is None or raw == "":
        raw = record.get("heightroof")
    try:
        feet = float(raw)
        if not math.isfinite(feet) or feet <= 0.0:
            return 12.0
        meters = feet * US_SURVEY_FOOT_TO_M
        return round(_clamp(meters, 2.0, 450.0), 3)
    except (TypeError, ValueError):
        return 12.0


def _classify_building(
    bin_id: str | None,
    construction_year: int | None,
    height_m: float,
    area_m2: float,
    centroid_lat: float,
    district: str,
) -> tuple[str, int]:
    """Deterministically assign architectural style_archetype & semantic material_mask."""
    if bin_id and bin_id in LANDMARK_BINS:
        return ("landmark_override", MAT_BRITTLE | MAT_RESONANT)

    yr = construction_year

    # Post-1955 modern steel/glass/concrete midrises & NYU towers
    if yr is not None and yr >= 1956:
        return ("modern_midrise", MAT_FERROUS | MAT_BRITTLE)

    # Northern SoHo Cast-Iron Historic District & Bleecker/Mercer/Sullivan pre-1925 lofts
    if district == "northern_soho" or centroid_lat < HOUSTON_SOHO_LAT_THRESHOLD:
        if yr is not None and 1850 <= yr <= 1925:
            return ("soho_cast_iron", MAT_FERROUS)
        if yr is not None and yr < 1850:
            return ("village_brownstone", MAT_BRITTLE)
        if yr is not None and yr <= 1955:
            return ("limestone_civic", MAT_BRITTLE)
        return ("soho_cast_iron", MAT_FERROUS)

    # West Village / Bleecker Street - iconic Greenwich Village brownstones & low-rise townhouses
    if district == "west_village_bleecker":
        if yr is not None and yr >= 1965 and height_m >= 24.0:
            return ("modern_midrise", MAT_FERROUS | MAT_BRITTLE)
        if yr is not None and yr <= 1945 and height_m < 28.0:
            return ("village_brownstone", MAT_BRITTLE)
        if height_m >= 28.0:
            return ("limestone_civic", MAT_BRITTLE)
        return ("village_brownstone", MAT_BRITTLE)

    # Astor Place / Cooper Square - NYU & Cooper Union civic limestone + institutional facades
    if district == "astor_place_cooper":
        if yr is not None and yr >= 1965:
            return ("modern_midrise", MAT_FERROUS | MAT_BRITTLE)
        if yr is not None and 1860 <= yr <= 1915 and area_m2 >= 500.0 and height_m < 30.0:
            return ("soho_cast_iron", MAT_FERROUS)
        if yr is not None and yr <= 1960:
            if height_m >= 18.0 or area_m2 >= 320.0:
                return ("limestone_civic", MAT_BRITTLE)
            return ("village_brownstone", MAT_BRITTLE)
        if height_m >= 24.0:
            return ("limestone_civic", MAT_BRITTLE)
        return ("limestone_civic", MAT_BRITTLE)

    # Greenwich Village / Washington Square North-South-East-West
    if yr is not None and yr <= 1935:
        if height_m >= 25.0 or (yr >= 1900 and area_m2 >= 450.0):
            return ("limestone_civic", MAT_BRITTLE)
        return ("village_brownstone", MAT_BRITTLE)

    if yr is not None and yr <= 1955:
        return ("limestone_civic", MAT_BRITTLE)

    # Fallback when construction_year is absent
    if height_m >= 32.0:
        return ("modern_midrise", MAT_FERROUS | MAT_BRITTLE)
    return ("village_brownstone", MAT_BRITTLE)


def _curated_wsp_props(
    building_rings: list[list[Point2D]],
    park_rings: list[list[Point2D]],
    arch_pos_xz: Point2D = (0.0, 0.0),
) -> list[dict[str, Any]]:
    """Curated authored landmark & combat props on the real Washington Square Park plaza.

    Explicitly labeled with `wsp_override_` IDs and verified clear of all buildings.
    Places `wsp_override_arch_landmark` at real NYC OTI BIN 1088400's exact geographic ENU
    centroid so (0, 0) remains open for the sculpted Washington Square Fountain.
    """
    candidates: list[dict[str, Any]] = [
        # Washington Square Arch landmark override placed at exact real BIN 1088400 ENU centroid
        {
            "id": "wsp_override_arch_landmark",
            "kind": "arch_landmark",
            "pos_xz": [round(arch_pos_xz[0], 3), round(arch_pos_xz[1], 3)],
            "radius_m": 7.5,
            "height_m": 23.5,
            "material_mask": MAT_BRITTLE | MAT_RESONANT | MAT_CLIMBABLE_LAUNCH,
            "initial_state": "NORMAL",
        },
        # 8 ferrous cast-iron park lampposts flanking the plaza promenade & fountain ring
        *[
            {
                "id": f"wsp_override_cast_iron_lamp_{idx:02d}",
                "kind": "cast_iron_lamp",
                "pos_xz": [x, z],
                "radius_m": 0.35,
                "height_m": 4.2,
                "material_mask": MAT_FERROUS,
                "initial_state": "NORMAL",
            }
            for idx, (x, z) in enumerate(
                [
                    (-18.0, -14.0),
                    (18.0, -14.0),
                    (-18.0, 14.0),
                    (18.0, 14.0),
                    (-36.0, -8.0),
                    (36.0, -8.0),
                    (-36.0, 18.0),
                    (36.0, 18.0),
                ],
                start=1,
            )
        ],
        # 6 stone planters providing destructible/movable low cover around the arena
        *[
            {
                "id": f"wsp_override_stone_planter_{idx:02d}",
                "kind": "stone_planter",
                "pos_xz": [x, z],
                "radius_m": 1.1,
                "height_m": 0.9,
                "material_mask": MAT_BRITTLE | MAT_MOVABLE_PROP,
                "initial_state": "NORMAL",
            }
            for idx, (x, z) in enumerate(
                [
                    (-12.5, 0.0),
                    (12.5, 0.0),
                    (0.0, -16.0),
                    (0.0, 16.0),
                    (-26.0, 6.0),
                    (26.0, 6.0),
                ],
                start=1,
            )
        ],
        # 4 acoustic/ferrous bronze bell pylons enabling resonance + electric chains
        *[
            {
                "id": f"wsp_override_bronze_bell_pylon_{idx:02d}",
                "kind": "bronze_bell_pylon",
                "pos_xz": [x, z],
                "radius_m": 0.65,
                "height_m": 2.6,
                "material_mask": MAT_RESONANT | MAT_FERROUS,
                "initial_state": "NORMAL",
            }
            for idx, (x, z) in enumerate(
                [
                    (-22.0, -22.0),
                    (22.0, -22.0),
                    (-22.0, 22.0),
                    (22.0, 22.0),
                ],
                start=1,
            )
        ],
        # 4 classic wood-and-iron park benches along plaza walkways
        *[
            {
                "id": f"wsp_override_park_bench_{idx:02d}",
                "kind": "park_bench",
                "pos_xz": [x, z],
                "radius_m": 0.9,
                "height_m": 0.85,
                "material_mask": MAT_FERROUS | MAT_THERMAL_IGNITABLE | MAT_MOVABLE_PROP,
                "initial_state": "NORMAL",
            }
            for idx, (x, z) in enumerate(
                [
                    (-28.0, -14.0),
                    (28.0, -14.0),
                    (-28.0, 20.0),
                    (28.0, 20.0),
                ],
                start=1,
            )
        ],
    ]

    verified: list[dict[str, Any]] = []
    for prop in candidates:
        px, pz = prop["pos_xz"]
        if any(point_in_polygon(px, pz, ring) for ring in building_rings):
            raise RuntimeError(
                f"Curated Washington Square prop {prop['id']} at ({px}, {pz}) overlaps a building!"
            )
        if park_rings and not any(point_in_polygon(px, pz, ring) for ring in park_rings):
            raise RuntimeError(
                f"Curated Washington Square prop {prop['id']} at ({px}, {pz}) is outside park plaza!"
            )
        verified.append(prop)
    return verified


def _curated_soho_sidewalk_props(
    walkable_zones: list[dict[str, Any]],
    building_rings: list[list[Point2D]],
) -> list[dict[str, Any]]:
    """Place a small set of explicitly labeled cast-iron lamps & planters on open SoHo sidewalks."""
    sidewalk_zones = [z for z in walkable_zones if z["kind"] == "sidewalk"]
    # Pick largest distinct sidewalk corridors for deterministic placement
    sidewalk_zones.sort(
        key=lambda z: (
            -((z["bounds_xz"][2] - z["bounds_xz"][0]) * (z["bounds_xz"][3] - z["bounds_xz"][1])),
            z["id"],
        )
    )

    authored: list[dict[str, Any]] = []
    lamp_count = 0
    planter_count = 0
    used_positions: list[Point2D] = []

    for zone in sidewalk_zones:
        min_x, min_z, max_x, max_z = zone["bounds_xz"]
        cx = round(0.5 * (min_x + max_x), 3)
        cz = round(0.5 * (min_z + max_z), 3)
        if not (-124.0 <= cx <= 124.0 and -124.0 <= cz <= 124.0):
            continue
        if any(math.hypot(cx - ux, cz - uz) < 28.0 for ux, uz in used_positions):
            continue
        if any(point_in_polygon(cx, cz, ring) for ring in building_rings):
            continue

        if lamp_count < 6:
            lamp_count += 1
            authored.append(
                {
                    "id": f"soho_override_cast_iron_lamp_{lamp_count:02d}",
                    "kind": "cast_iron_lamp",
                    "pos_xz": [cx, cz],
                    "radius_m": 0.35,
                    "height_m": 4.2,
                    "material_mask": MAT_FERROUS,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        elif planter_count < 4:
            planter_count += 1
            authored.append(
                {
                    "id": f"soho_override_stone_planter_{planter_count:02d}",
                    "kind": "stone_planter",
                    "pos_xz": [cx, cz],
                    "radius_m": 1.0,
                    "height_m": 0.9,
                    "material_mask": MAT_BRITTLE | MAT_MOVABLE_PROP,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        if lamp_count >= 6 and planter_count >= 4:
            break

    return authored


def _curated_west_village_props(
    walkable_zones: list[dict[str, Any]],
    building_rings: list[list[Point2D]],
) -> list[dict[str, Any]]:
    """Place authored Greenwich Village cast-iron lamps, benches & planters on open sidewalks/parks."""
    candidates_zones = [z for z in walkable_zones if z["kind"] in ("sidewalk", "park_plaza")]
    candidates_zones.sort(
        key=lambda z: (
            0 if z["kind"] == "sidewalk" else 1,
            -((z["bounds_xz"][2] - z["bounds_xz"][0]) * (z["bounds_xz"][3] - z["bounds_xz"][1])),
            z["id"],
        )
    )

    authored: list[dict[str, Any]] = []
    lamp_count = 0
    planter_count = 0
    bench_count = 0
    used_positions: list[Point2D] = []

    for zone in candidates_zones:
        min_x, min_z, max_x, max_z = zone["bounds_xz"]
        cx = round(0.5 * (min_x + max_x), 3)
        cz = round(0.5 * (min_z + max_z), 3)
        if not (-120.0 <= cx <= 120.0 and -120.0 <= cz <= 120.0):
            continue
        if any(math.hypot(cx - ux, cz - uz) < 26.0 for ux, uz in used_positions):
            continue
        if any(point_in_polygon(cx, cz, ring) for ring in building_rings):
            continue

        if lamp_count < 8:
            lamp_count += 1
            authored.append(
                {
                    "id": f"wv_override_cast_iron_lamp_{lamp_count:02d}",
                    "kind": "cast_iron_lamp",
                    "pos_xz": [cx, cz],
                    "radius_m": 0.35,
                    "height_m": 4.2,
                    "material_mask": MAT_FERROUS,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        elif planter_count < 4:
            planter_count += 1
            authored.append(
                {
                    "id": f"wv_override_stone_planter_{planter_count:02d}",
                    "kind": "stone_planter",
                    "pos_xz": [cx, cz],
                    "radius_m": 1.0,
                    "height_m": 0.9,
                    "material_mask": MAT_BRITTLE | MAT_MOVABLE_PROP,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        elif bench_count < 4:
            bench_count += 1
            authored.append(
                {
                    "id": f"wv_override_park_bench_{bench_count:02d}",
                    "kind": "park_bench",
                    "pos_xz": [cx, cz],
                    "radius_m": 0.9,
                    "height_m": 0.85,
                    "material_mask": MAT_FERROUS | MAT_THERMAL_IGNITABLE | MAT_MOVABLE_PROP,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        if lamp_count >= 8 and planter_count >= 4 and bench_count >= 4:
            break

    return authored


def _curated_astor_place_props(
    walkable_zones: list[dict[str, Any]],
    building_rings: list[list[Point2D]],
) -> list[dict[str, Any]]:
    """Place the iconic Astor Place Alamo Cube landmark + civic streetlamps, planters & benches.

    `astor_override_alamo_cube` carries `MAT_RESONANT | MAT_FERROUS` (17) and uses schema-valid
    kind `bronze_bell_pylon`; `NYCChunkLoader` mounts `nyc_alamo_cube.glb` for this landmark ID.
    """
    authored: list[dict[str, Any]] = []
    used_positions: list[Point2D] = []

    # Open Astor Place Plaza centerpiece near (0, 0) verified >= 9m clear of every NYC OTI building
    alamo_pos: Point2D = (-10.0, -4.0)
    if any(point_in_polygon(alamo_pos[0], alamo_pos[1], ring) for ring in building_rings):
        raise RuntimeError(f"Astor Place Alamo Cube at {alamo_pos} overlaps a building!")

    authored.append(
        {
            "id": "astor_override_alamo_cube",
            "kind": "bronze_bell_pylon",
            "pos_xz": [alamo_pos[0], alamo_pos[1]],
            "radius_m": 1.8,
            "height_m": 4.9,
            "material_mask": MAT_RESONANT | MAT_FERROUS,
            "initial_state": "NORMAL",
        }
    )
    used_positions.append(alamo_pos)

    # Framing lamps & benches around open Astor Place sidewalks/plaza
    sidewalk_zones = [z for z in walkable_zones if z["kind"] in ("sidewalk", "park_plaza")]
    sidewalk_zones.sort(
        key=lambda z: (
            -((z["bounds_xz"][2] - z["bounds_xz"][0]) * (z["bounds_xz"][3] - z["bounds_xz"][1])),
            z["id"],
        )
    )

    lamp_count = 0
    planter_count = 0
    bench_count = 0

    for zone in sidewalk_zones:
        min_x, min_z, max_x, max_z = zone["bounds_xz"]
        cx = round(0.5 * (min_x + max_x), 3)
        cz = round(0.5 * (min_z + max_z), 3)
        if not (-120.0 <= cx <= 120.0 and -120.0 <= cz <= 120.0):
            continue
        if any(math.hypot(cx - ux, cz - uz) < 24.0 for ux, uz in used_positions):
            continue
        if any(point_in_polygon(cx, cz, ring) for ring in building_rings):
            continue

        if lamp_count < 8:
            lamp_count += 1
            authored.append(
                {
                    "id": f"astor_override_cast_iron_lamp_{lamp_count:02d}",
                    "kind": "cast_iron_lamp",
                    "pos_xz": [cx, cz],
                    "radius_m": 0.35,
                    "height_m": 4.2,
                    "material_mask": MAT_FERROUS,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        elif planter_count < 4:
            planter_count += 1
            authored.append(
                {
                    "id": f"astor_override_stone_planter_{planter_count:02d}",
                    "kind": "stone_planter",
                    "pos_xz": [cx, cz],
                    "radius_m": 1.0,
                    "height_m": 0.9,
                    "material_mask": MAT_BRITTLE | MAT_MOVABLE_PROP,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        elif bench_count < 4:
            bench_count += 1
            authored.append(
                {
                    "id": f"astor_override_park_bench_{bench_count:02d}",
                    "kind": "park_bench",
                    "pos_xz": [cx, cz],
                    "radius_m": 0.9,
                    "height_m": 0.85,
                    "material_mask": MAT_FERROUS | MAT_THERMAL_IGNITABLE | MAT_MOVABLE_PROP,
                    "initial_state": "NORMAL",
                }
            )
            used_positions.append((cx, cz))
        if lamp_count >= 8 and planter_count >= 4 and bench_count >= 4:
            break

    return authored


def compile_single_chunk(
    spec: ChunkSpec,
    lock_doc: dict[str, Any],
    raw_buildings: list[dict[str, Any]],
    raw_hydrants: list[dict[str, Any]],
    raw_parks: list[dict[str, Any]],
    raw_trees: list[dict[str, Any]],
    validator: Draft202012Validator,
) -> tuple[dict[str, Any], dict[str, Any]]:
    """Compile one 256 m x 256 m NYC world chunk and return (chunk_doc, metrics)."""
    t0 = time.perf_counter()
    projector = LocalEnuProjector(spec.origin_lat, spec.origin_lon)

    # 1. Buildings (5zhs-2jue)
    buildings_out: list[dict[str, Any]] = []
    building_rings_for_nav: list[list[Point2D]] = []
    raw_building_vertices = 0
    simplified_building_vertices = 0
    archetype_counts: Counter[str] = Counter()
    subchunk_counts: Counter[str] = Counter()
    arch_centroid_xz: Point2D | None = None

    for b_idx, rec in enumerate(raw_buildings):
        geom = rec.get("the_geom") or {}
        gtype = geom.get("type")
        if gtype == "MultiPolygon":
            polygons = geom.get("coordinates", [])
        elif gtype == "Polygon":
            polygons = [geom.get("coordinates", [])]
        else:
            continue

        bin_val = str(rec["bin"]).strip() if rec.get("bin") not in (None, "") else None
        base_id = (
            f"bldg_bin_{bin_val}"
            if bin_val
            else f"bldg_oid_{rec.get('objectid', b_idx)}"
        )
        height_m = _parse_height_m(rec)
        year = _parse_int_or_none(rec.get("construction_year"))

        for part_idx, poly in enumerate(polygons):
            if not poly or not poly[0]:
                continue
            outer_lonlat = poly[0]
            projected_ring = [projector.project(lat, lon) for lon, lat in outer_lonlat]
            clipped = clip_polygon_aabb(
                projected_ring,
                -HALF_CHUNK_M,
                -HALF_CHUNK_M,
                HALF_CHUNK_M,
                HALF_CHUNK_M,
            )
            if len(clipped) < 3:
                continue
            area = polygon_area(clipped)
            if area < MIN_BUILDING_AREA_M2:
                continue

            simplified = simplify_polygon_collinear(
                clipped,
                collinear_tol_m=COLLINEAR_TOL_M,
                min_edge_m=MIN_EDGE_M,
            )
            if len(simplified) < 3 or polygon_area(simplified) < MIN_BUILDING_AREA_M2:
                simplified = clipped

            rounded_ring: list[Point2D] = [(round(x, 3), round(z, 3)) for x, z in simplified]
            cx, cz = polygon_centroid(rounded_ring)

            # P1-5: Extract real BIN 1088400 (Washington Square Arch) geographic ENU centroid
            # and suppress its raw solid box extrusion so the sculpted wsp_override_arch_landmark
            # sits at its exact real-world position without duplicating the Arch or blocking its span.
            if spec.include_wsp_landmarks and bin_val == ARCH_LANDMARK_BIN:
                arch_centroid_xz = (round(cx, 3), round(cz, 3))
                continue

            raw_building_vertices += len(clipped)
            simplified_building_vertices += len(rounded_ring)
            subchunk_xy = _compute_subchunk_xy(cx, cz)
            # Estimate real latitude of clipped building centroid from origin + z_south
            est_centroid_lat = spec.origin_lat - (cz / 111048.4)
            style_archetype, material_mask = _classify_building(
                bin_id=bin_val,
                construction_year=year,
                height_m=height_m,
                area_m2=area,
                centroid_lat=est_centroid_lat,
                district=spec.district,
            )

            bldg_id = base_id if part_idx == 0 else f"{base_id}_p{part_idx}"
            buildings_out.append(
                {
                    "id": bldg_id,
                    "bin": bin_val,
                    "subchunk_xy": subchunk_xy,
                    "footprint_xz": [_round_pt(p) for p in rounded_ring],
                    "height_m": height_m,
                    "construction_year": year,
                    "style_archetype": style_archetype,
                    "material_mask": material_mask,
                }
            )
            building_rings_for_nav.append(rounded_ring)
            archetype_counts[style_archetype] += 1
            subchunk_counts[f"{subchunk_xy[0]}_{subchunk_xy[1]}"] += 1

    # Ensure unique deterministic building IDs (some BINs can have split feature records)
    seen_bldg_ids: Counter[str] = Counter()
    for b in buildings_out:
        orig = b["id"]
        seen_bldg_ids[orig] += 1
        if seen_bldg_ids[orig] > 1:
            b["id"] = f"{orig}_{seen_bldg_ids[orig]}"
    buildings_out.sort(key=lambda b: b["id"])

    # 2. Parks (enfh-gkve)
    parks_out: list[dict[str, Any]] = []
    park_rings_for_nav: list[list[Point2D]] = []
    for p_idx, rec in enumerate(raw_parks):
        geom = rec.get("multipolygon") or rec.get("the_geom") or {}
        gtype = geom.get("type")
        if gtype == "MultiPolygon":
            polygons = geom.get("coordinates", [])
        elif gtype == "Polygon":
            polygons = [geom.get("coordinates", [])]
        else:
            continue

        prop_num = str(rec.get("gispropnum") or rec.get("objectid") or p_idx).strip()
        park_name = str(rec.get("signname") or rec.get("name311") or f"NYC Park {prop_num}").strip()

        for part_idx, poly in enumerate(polygons):
            if not poly or not poly[0]:
                continue
            projected_ring = [projector.project(lat, lon) for lon, lat in poly[0]]
            clipped = clip_polygon_aabb(
                projected_ring,
                -HALF_CHUNK_M,
                -HALF_CHUNK_M,
                HALF_CHUNK_M,
                HALF_CHUNK_M,
            )
            if len(clipped) < 3 or polygon_area(clipped) < MIN_PARK_AREA_M2:
                continue
            simplified = simplify_polygon_collinear(clipped, collinear_tol_m=0.35, min_edge_m=0.35)
            if len(simplified) < 3:
                simplified = clipped
            rounded_ring = [(round(x, 3), round(z, 3)) for x, z in simplified]
            pid = f"park_{prop_num}" if part_idx == 0 else f"park_{prop_num}_p{part_idx}"
            parks_out.append(
                {
                    "id": pid,
                    "name": park_name,
                    "polygon_xz": [_round_pt(p) for p in rounded_ring],
                }
            )
            park_rings_for_nav.append(rounded_ring)

    parks_out.sort(key=lambda p: p["id"])

    # 3. Real NYC DEP Fire Hydrants (5bgh-vtsn) -> MAT_PRESSURIZED_WATER | MAT_FERROUS (257)
    props_out: list[dict[str, Any]] = []
    seen_hydrants: set[str] = set()
    real_hydrant_count = 0
    for h_idx, rec in enumerate(raw_hydrants):
        coords = (rec.get("the_geom") or {}).get("coordinates")
        if coords and len(coords) >= 2:
            lon, lat = float(coords[0]), float(coords[1])
        elif rec.get("latitude") and rec.get("longitude"):
            lat, lon = float(rec["latitude"]), float(rec["longitude"])
        else:
            continue

        x, z = projector.project(lat, lon)
        if not (-HALF_CHUNK_M <= x <= HALF_CHUNK_M and -HALF_CHUNK_M <= z <= HALF_CHUNK_M):
            continue
        unit_id = str(rec.get("unitid") or f"h{h_idx}").strip()
        if unit_id in seen_hydrants:
            continue
        seen_hydrants.add(unit_id)

        props_out.append(
            {
                "id": f"dep_hydrant_{unit_id}",
                "kind": "dep_hydrant",
                "pos_xz": [round(x, 3), round(z, 3)],
                "radius_m": 0.35,
                "height_m": 0.85,
                "material_mask": MAT_PRESSURIZED_WATER | MAT_FERROUS,
                "initial_state": "NORMAL",
            }
        )
        real_hydrant_count += 1

    # 4. Real NYC Street Trees (uvpi-gqnh) -> MAT_THERMAL_IGNITABLE (32)
    seen_trees: set[str] = set()
    real_tree_count = 0
    for t_idx, rec in enumerate(raw_trees):
        if str(rec.get("status", "")).strip().lower() != "alive":
            continue
        if rec.get("latitude") is None or rec.get("longitude") is None:
            continue
        lat = float(rec["latitude"])
        lon = float(rec["longitude"])
        x, z = projector.project(lat, lon)
        if not (-HALF_CHUNK_M <= x <= HALF_CHUNK_M and -HALF_CHUNK_M <= z <= HALF_CHUNK_M):
            continue
        tree_id = str(rec.get("tree_id") or f"t{t_idx}").strip()
        if tree_id in seen_trees:
            continue
        seen_trees.add(tree_id)

        dbh_in = float(rec.get("tree_dbh") or 8.0)
        radius_m = round(_clamp(0.45 + dbh_in * 0.06, 0.5, 2.5), 3)
        height_m = round(_clamp(3.8 + dbh_in * 0.42, 3.8, 15.0), 3)
        props_out.append(
            {
                "id": f"street_tree_{tree_id}",
                "kind": "street_tree",
                "pos_xz": [round(x, 3), round(z, 3)],
                "radius_m": radius_m,
                "height_m": height_m,
                "material_mask": MAT_THERMAL_IGNITABLE,
                "initial_state": "NORMAL",
            }
        )
        real_tree_count += 1

    # 5. Synthesize data-driven non-overlapping walkable_zones from park/building negative space
    walkable_zones = synthesize_walkable_zones(
        building_rings=building_rings_for_nav,
        park_rings=park_rings_for_nav,
        half_extent_m=HALF_CHUNK_M,
        cell_size_m=4.0,
        building_clearance_m=0.5,
        min_courtyard_area_m2=160.0,
        min_zone_area_m2=48.0,
    )

    # 6. Curated landmark & combat props (explicitly labeled as authored overrides)
    if spec.include_wsp_landmarks:
        resolved_arch_xz = arch_centroid_xz if arch_centroid_xz is not None else (0.0, 0.0)
        authored_props = _curated_wsp_props(
            building_rings_for_nav,
            park_rings_for_nav,
            arch_pos_xz=resolved_arch_xz,
        )
    elif spec.include_astor_landmarks:
        authored_props = _curated_astor_place_props(walkable_zones, building_rings_for_nav)
    elif spec.district == "west_village_bleecker":
        authored_props = _curated_west_village_props(walkable_zones, building_rings_for_nav)
    else:
        authored_props = _curated_soho_sidewalk_props(walkable_zones, building_rings_for_nav)
    props_out.extend(authored_props)
    props_out.sort(key=lambda p: p["id"])

    # 7. Provenance metadata (strictly NYC_OPEN_DATA_ONLY, zero OSM mixing)
    ds = lock_doc["datasets"]
    sources = [
        f"NYC OTI Building Footprints (5zhs-2jue) sha256:{ds['buildings']['sha256'][:16]}",
        f"NYC DEP Citywide Hydrants (5bgh-vtsn) sha256:{ds['hydrants']['sha256'][:16]}",
        f"NYC Parks Properties (enfh-gkve) sha256:{ds['parks']['sha256'][:16]}",
        f"NYC Parks Street Trees (uvpi-gqnh) sha256:{ds['trees']['sha256'][:16]}",
    ]
    if spec.include_wsp_landmarks:
        sources.append(
            "Scanmon Authored Landmark Overrides (Washington Square Park Plaza; "
            f"NYC OTI BIN {ARCH_LANDMARK_BIN} rendered via sculpted wsp_override_arch_landmark)"
        )
    elif spec.include_astor_landmarks:
        sources.append(
            "Scanmon Authored Landmark Overrides (Astor Place Plaza; sculpted astor_override_alamo_cube)"
        )
    elif spec.district == "west_village_bleecker":
        sources.append("Scanmon Authored Sidewalk Combat Overrides (West Village / Bleecker Street)")
    else:
        sources.append("Scanmon Authored Sidewalk Combat Overrides (Northern SoHo)")

    chunk_doc: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "chunk_id": spec.chunk_id,
        "district": spec.district,
        "provenance": {
            "license_mode": LICENSE_MODE,
            "sources": sources,
            "generated_utc": lock_doc["fetched_utc"],
        },
        "origin_wgs84": {
            "lat": spec.origin_lat,
            "lon": spec.origin_lon,
        },
        "chunk_size_m": CHUNK_SIZE_M,
        "visual_subchunk_size_m": VISUAL_SUBCHUNK_SIZE_M,
        "material_tag_bits": dict(MATERIAL_TAG_BITS),
        "buildings": buildings_out,
        "parks": parks_out,
        "props": props_out,
        "walkable_zones": walkable_zones,
    }

    # Strict JSON Schema validation before returning
    errors = sorted(validator.iter_errors(chunk_doc), key=lambda e: list(e.path))
    if errors:
        formatted = "\n".join(
            f"  - {'.'.join(str(p) for p in err.path) or '<root>'}: {err.message}"
            for err in errors[:10]
        )
        raise ValueError(f"Schema validation failed for {spec.chunk_id}:\n{formatted}")

    elapsed_ms = (time.perf_counter() - t0) * 1000.0

    # Walkable area breakdown
    walkable_area_by_kind: dict[str, float] = {"park_plaza": 0.0, "sidewalk": 0.0, "crosswalk": 0.0}
    walkable_count_by_kind: Counter[str] = Counter()
    for wz in walkable_zones:
        min_x, min_z, max_x, max_z = wz["bounds_xz"]
        area = (max_x - min_x) * (max_z - min_z)
        walkable_area_by_kind[wz["kind"]] += area
        walkable_count_by_kind[wz["kind"]] += 1

    prop_kind_counts = Counter(p["kind"] for p in props_out)

    metrics: dict[str, Any] = {
        "chunk_id": spec.chunk_id,
        "district": spec.district,
        "origin_wgs84": chunk_doc["origin_wgs84"],
        "building_count": len(buildings_out),
        "building_raw_vertices": raw_building_vertices,
        "building_simplified_vertices": simplified_building_vertices,
        "building_vertex_reduction_pct": (
            round(100.0 * (1.0 - simplified_building_vertices / raw_building_vertices), 2)
            if raw_building_vertices
            else 0.0
        ),
        "building_archetypes": dict(sorted(archetype_counts.items())),
        "building_subchunk_occupancy": dict(sorted(subchunk_counts.items())),
        "park_count": len(parks_out),
        "real_dep_hydrant_count": real_hydrant_count,
        "real_street_tree_count": real_tree_count,
        "authored_override_prop_count": len(authored_props),
        "total_prop_count": len(props_out),
        "prop_kinds": dict(sorted(prop_kind_counts.items())),
        "walkable_zone_count": len(walkable_zones),
        "walkable_zones_by_kind": dict(sorted(walkable_count_by_kind.items())),
        "walkable_area_m2_by_kind": {k: round(v, 1) for k, v in walkable_area_by_kind.items()},
        "compile_ms": round(elapsed_ms, 2),
    }
    return chunk_doc, metrics


def _pick_verified_spawn_xz(spec: ChunkSpec, walkable_zones: list[dict[str, Any]]) -> list[float]:
    """Return a deterministic walkable world-space spawn [x, z] for a district chunk."""
    ox, oz = spec.world_offset_xz
    # Preserve exact authored spawn coordinates for core Wash Sq & SoHo chunks
    if spec.chunk_id in ("nyc_wash_sq_0_0", "nyc_soho_north_0_1"):
        return [round(spec.spawn_xz[0], 3), round(spec.spawn_xz[1], 3)]

    # For new districts, pick the walkable sidewalk/park_plaza center closest to local (0, 0)
    # (for Astor Place, stay cleanly clear of Alamo Cube at (-10, -4))
    best_dist = float("inf")
    best_pt: Point2D = (0.0, 0.0)
    for wz in walkable_zones:
        if wz["kind"] not in ("sidewalk", "park_plaza"):
            continue
        x0, z0, x1, z1 = wz["bounds_xz"]
        cx = 0.5 * (x0 + x1)
        cz = 0.5 * (z0 + z1)
        if spec.include_astor_landmarks and math.hypot(cx - (-10.0), cz - (-4.0)) < 5.0:
            continue
        d = math.hypot(cx, cz)
        if d < best_dist:
            best_dist = d
            best_pt = (cx, cz)
    return [round(ox + best_pt[0], 3), round(oz + best_pt[1], 3)]


def compile_all_chunks(
    raw_dir: Path = RAW_DATA_DIR,
    outputs_dir: Path = OUTPUTS_DIR,
    schema_path: Path = SCHEMA_PATH,
) -> dict[str, Any]:
    """Verify offline provenance locks, compile all 4 Manhattan chunks, emit city_manifest.v1.json & report."""
    wall_t0 = time.perf_counter()
    schema = json.loads(schema_path.read_text(encoding="utf-8"))
    validator = Draft202012Validator(schema)

    # Load and verify each distinct raw snapshot directory once (preserves byte-identical Wash Sq + SoHo!)
    raw_cache: dict[str, tuple[dict[str, Any], dict[str, list[dict[str, Any]]]]] = {}
    for spec in PILOT_CHUNKS:
        subdir_key = spec.raw_subdir
        if subdir_key in raw_cache:
            continue
        snap_dir = raw_dir / subdir_key if subdir_key else raw_dir
        lock_doc = verify_provenance_lock(snap_dir)
        ds = lock_doc["datasets"]
        raw_tables = {
            "buildings": json.loads((snap_dir / ds["buildings"]["filename"]).read_text(encoding="utf-8")),
            "hydrants": json.loads((snap_dir / ds["hydrants"]["filename"]).read_text(encoding="utf-8")),
            "parks": json.loads((snap_dir / ds["parks"]["filename"]).read_text(encoding="utf-8")),
            "trees": json.loads((snap_dir / ds["trees"]["filename"]).read_text(encoding="utf-8")),
        }
        raw_cache[subdir_key] = (lock_doc, raw_tables)

    outputs_dir.mkdir(parents=True, exist_ok=True)

    chunk_reports: list[dict[str, Any]] = []
    manifest_chunks: list[dict[str, Any]] = []
    for spec in PILOT_CHUNKS:
        lock_doc, raw_tables = raw_cache[spec.raw_subdir]
        chunk_doc, metrics = compile_single_chunk(
            spec=spec,
            lock_doc=lock_doc,
            raw_buildings=raw_tables["buildings"],
            raw_hydrants=raw_tables["hydrants"],
            raw_parks=raw_tables["parks"],
            raw_trees=raw_tables["trees"],
            validator=validator,
        )
        out_path = outputs_dir / f"{spec.chunk_id}.world_chunk.v1.json"
        payload_bytes = (json.dumps(chunk_doc, indent=2) + "\n").encode("utf-8")
        out_path.write_bytes(payload_bytes)
        gz_bytes = gzip.compress(payload_bytes, compresslevel=9, mtime=0)
        sha256_hex = hashlib.sha256(payload_bytes).hexdigest()

        metrics["output_file"] = out_path.name
        metrics["json_bytes"] = len(payload_bytes)
        metrics["gzip_bytes"] = len(gz_bytes)
        metrics["output_sha256"] = sha256_hex
        chunk_reports.append(metrics)

        manifest_chunks.append(
            {
                "chunk_id": spec.chunk_id,
                "district": spec.district,
                "district_name": spec.district_name or spec.district,
                "grid_xy": [spec.grid_xy[0], spec.grid_xy[1]],
                "world_offset_xz": [spec.world_offset_xz[0], spec.world_offset_xz[1]],
                "spawn_xz": _pick_verified_spawn_xz(spec, chunk_doc["walkable_zones"]),
                "theme_accent_hex": spec.theme_accent_hex,
                "file_path": f"res://assets/world/{out_path.name}",
                "output_file": out_path.name,
                "sha256": sha256_hex,
                "building_count": metrics["building_count"],
                "hydrant_count": metrics["real_dep_hydrant_count"],
                "tree_count": metrics["real_street_tree_count"],
                "park_count": metrics["park_count"],
                "walkable_zone_count": metrics["walkable_zone_count"],
            }
        )

    total_wall_ms = round((time.perf_counter() - wall_t0) * 1000.0, 2)

    # Emit scalable multi-city manifest (`city_manifest.v1.json`)
    city_manifest: dict[str, Any] = {
        "schema_version": CITY_MANIFEST_SCHEMA_VERSION,
        "city_id": CITY_ID,
        "city_name": "Lower Manhattan, New York City",
        "license_mode": LICENSE_MODE,
        "osm_mixing": False,
        "chunk_size_m": CHUNK_SIZE_M,
        "grid_bounds_m": {
            "width_m": 1024,
            "depth_m": 512,
            "min_grid_xy": [min(c.grid_xy[0] for c in PILOT_CHUNKS), min(c.grid_xy[1] for c in PILOT_CHUNKS)],
            "max_grid_xy": [max(c.grid_xy[0] for c in PILOT_CHUNKS), max(c.grid_xy[1] for c in PILOT_CHUNKS)],
        },
        "default_focus_chunk_id": "nyc_wash_sq_0_0",
        "chunks": manifest_chunks,
    }
    manifest_bytes = (json.dumps(city_manifest, indent=2) + "\n").encode("utf-8")
    manifest_path = outputs_dir / CITY_MANIFEST_FILENAME
    manifest_path.write_bytes(manifest_bytes)
    manifest_sha256 = hashlib.sha256(manifest_bytes).hexdigest()

    primary_lock = raw_cache[""][0]
    raw_source_totals = {
        k: sum(lock["datasets"][k]["record_count"] for lock, _ in raw_cache.values())
        for k in ("buildings", "hydrants", "parks", "trees")
    }

    report: dict[str, Any] = {
        "schema_version": "scanmon.world_compile_report.v1",
        "license_mode": LICENSE_MODE,
        "osm_mixing": False,
        "city_id": CITY_ID,
        "city_manifest_file": CITY_MANIFEST_FILENAME,
        "city_manifest_sha256": manifest_sha256,
        "provenance_fetched_utc": primary_lock["fetched_utc"],
        "raw_source_counts": raw_source_totals,
        "chunks": chunk_reports,
        "totals": {
            "chunk_count": len(chunk_reports),
            "building_count": sum(c["building_count"] for c in chunk_reports),
            "building_raw_vertices": sum(c["building_raw_vertices"] for c in chunk_reports),
            "building_simplified_vertices": sum(c["building_simplified_vertices"] for c in chunk_reports),
            "park_count": sum(c["park_count"] for c in chunk_reports),
            "real_dep_hydrant_count": sum(c["real_dep_hydrant_count"] for c in chunk_reports),
            "real_street_tree_count": sum(c["real_street_tree_count"] for c in chunk_reports),
            "authored_override_prop_count": sum(c["authored_override_prop_count"] for c in chunk_reports),
            "total_prop_count": sum(c["total_prop_count"] for c in chunk_reports),
            "walkable_zone_count": sum(c["walkable_zone_count"] for c in chunk_reports),
            "json_bytes": sum(c["json_bytes"] for c in chunk_reports),
            "gzip_bytes": sum(c["gzip_bytes"] for c in chunk_reports),
            "total_wall_ms": total_wall_ms,
        },
    }

    report_path = outputs_dir / "compile_report.json"
    report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return report


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Compile locked Pure-NYC Open Data snapshots into world_chunk.v1.json files."
    )
    parser.add_argument("--raw-dir", type=Path, default=RAW_DATA_DIR)
    parser.add_argument("--outputs-dir", type=Path, default=OUTPUTS_DIR)
    parser.add_argument("--schema", type=Path, default=SCHEMA_PATH)
    args = parser.parse_args()

    report = compile_all_chunks(
        raw_dir=args.raw_dir,
        outputs_dir=args.outputs_dir,
        schema_path=args.schema,
    )
    print(f"Compiled {report['totals']['chunk_count']} Pure-NYC chunks in {report['totals']['total_wall_ms']} ms")
    for c in report["chunks"]:
        print(
            f"  - {c['chunk_id']}: "
            f"{c['building_count']} bldgs ({c['building_raw_vertices']}->{c['building_simplified_vertices']} verts), "
            f"{c['park_count']} parks, {c['real_dep_hydrant_count']} DEP hydrants, "
            f"{c['real_street_tree_count']} trees, {c['authored_override_prop_count']} authored overrides, "
            f"{c['walkable_zone_count']} walkable zones | "
            f"{c['json_bytes']} B raw / {c['gzip_bytes']} B gzip | {c['compile_ms']} ms"
        )
    print(f"Report written to {args.outputs_dir / 'compile_report.json'}")


if __name__ == "__main__":
    main()
