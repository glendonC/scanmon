"""Automated verification suite for Scanmon Pure-NYC Geospatial World Lab (4 Manhattan Districts)."""

from __future__ import annotations

import gzip
import hashlib
import json
import math
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator

from world_lab.compile_chunk import ARCH_LANDMARK_BIN, compile_all_chunks
from world_lab.config import (
    CHUNK_SIZE_M,
    CITY_ID,
    CITY_MANIFEST_FILENAME,
    CITY_MANIFEST_SCHEMA_VERSION,
    HALF_CHUNK_M,
    LICENSE_MODE,
    MATERIAL_TAG_BITS,
    OUTPUTS_DIR,
    PILOT_CHUNKS,
    RAW_DATA_DIR,
    REPO_ROOT,
    SCHEMA_PATH,
    VISUAL_SUBCHUNK_SIZE_M,
)
from world_lab.fetch_nyc import _assert_pure_nyc_endpoint, verify_provenance_lock
from world_lab.geometry import (
    LocalEnuProjector,
    clip_polygon_aabb,
    point_in_polygon,
    polygon_area,
    polygon_centroid,
    polygon_intersects_aabb,
)

ALL_CHUNK_IDS = [c.chunk_id for c in PILOT_CHUNKS]
EXPECTED_CHUNK_FILES = [OUTPUTS_DIR / f"{cid}.world_chunk.v1.json" for cid in ALL_CHUNK_IDS]
GODOT_WORLD_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "world"


@pytest.fixture(scope="module")
def world_chunk_validator() -> Draft202012Validator:
    schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
    return Draft202012Validator(schema)


@pytest.fixture(scope="module")
def compiled_chunks() -> dict[str, dict]:
    result: dict[str, dict] = {}
    for path in EXPECTED_CHUNK_FILES:
        assert path.exists(), f"Missing compiled chunk output: {path}"
        doc = json.loads(path.read_text(encoding="utf-8"))
        result[doc["chunk_id"]] = doc
    return result


def test_provenance_lock_pure_nyc_no_osm_mixing() -> None:
    checked_dirs: set[Path] = set()
    for spec in PILOT_CHUNKS:
        snap_dir = RAW_DATA_DIR / spec.raw_subdir if spec.raw_subdir else RAW_DATA_DIR
        if snap_dir in checked_dirs:
            continue
        checked_dirs.add(snap_dir)
        lock_doc = verify_provenance_lock(snap_dir)
        assert lock_doc["license_mode"] == LICENSE_MODE
        assert lock_doc["osm_mixing"] is False
        for key in ("buildings", "hydrants", "parks", "trees"):
            entry = lock_doc["datasets"][key]
            assert entry["record_count"] > 0
            assert entry["endpoint"].startswith("https://data.cityofnewyork.us/resource/")
            lowered = json.dumps(entry).lower()
            for forbidden in ("openstreetmap", "overpass", "overture", "geofabrik", "odbl"):
                assert forbidden not in lowered

    # Guard against accidental OSM / Overture endpoint mixing
    with pytest.raises(ValueError, match="Forbidden non-NYC Open Data endpoint"):
        _assert_pure_nyc_endpoint("https://overpass-api.de/api/interpreter")
    with pytest.raises(ValueError, match="Forbidden non-NYC Open Data endpoint"):
        _assert_pure_nyc_endpoint("https://overturemaps.org/data.parquet")


def test_local_enu_projection_contiguous_4_district_grid() -> None:
    by_id = {c.chunk_id: c for c in PILOT_CHUNKS}
    wsp = by_id["nyc_wash_sq_0_0"]
    soho = by_id["nyc_soho_north_0_1"]
    wv = by_id["nyc_west_village_-1_0"]
    astor = by_id["nyc_astor_place_1_0"]

    proj = LocalEnuProjector(wsp.origin_lat, wsp.origin_lon)
    # Origin maps to (0, 0)
    ox, oz = proj.project(wsp.origin_lat, wsp.origin_lon)
    assert math.isclose(ox, 0.0, abs_tol=1e-6)
    assert math.isclose(oz, 0.0, abs_tol=1e-6)

    # Adjacent SoHo chunk center is ~256 m directly South (+Z) of Washington Square center
    sx, sz = proj.project(soho.origin_lat, soho.origin_lon)
    assert abs(sx) < 0.01
    assert 255.0 <= sz <= 257.0

    # West Village (-1, 0) center is ~256 m directly West (-X)
    wx, wz = proj.project(wv.origin_lat, wv.origin_lon)
    assert -257.5 <= wx <= -255.0
    assert abs(wz) < 0.5

    # Astor Place (+1, 0) center is ~256 m directly East (+X)
    ax, az = proj.project(astor.origin_lat, astor.origin_lon)
    assert 255.0 <= ax <= 257.5
    assert abs(az) < 0.5


@pytest.mark.parametrize("chunk_id", ALL_CHUNK_IDS)
def test_chunk_validates_strictly_against_frozen_schema(
    chunk_id: str,
    compiled_chunks: dict[str, dict],
    world_chunk_validator: Draft202012Validator,
) -> None:
    chunk = compiled_chunks[chunk_id]
    errors = list(world_chunk_validator.iter_errors(chunk))
    assert not errors, f"Schema validation errors in {chunk_id}: {[e.message for e in errors[:5]]}"
    assert chunk["provenance"]["license_mode"] == "NYC_OPEN_DATA_ONLY"
    assert chunk["chunk_size_m"] == CHUNK_SIZE_M == 256
    assert chunk["visual_subchunk_size_m"] == VISUAL_SUBCHUNK_SIZE_M == 64
    assert chunk["material_tag_bits"] == MATERIAL_TAG_BITS

    sources_blob = " ".join(chunk["provenance"]["sources"]).lower()
    assert "osm" not in sources_blob
    assert "overture" not in sources_blob


@pytest.mark.parametrize("chunk_id", ALL_CHUNK_IDS)
def test_coordinates_finite_and_within_enu_bounds(
    chunk_id: str,
    compiled_chunks: dict[str, dict],
) -> None:
    chunk = compiled_chunks[chunk_id]

    for b in chunk["buildings"]:
        assert math.isfinite(b["height_m"])
        assert 2.0 <= b["height_m"] <= 450.0
        ring = [(p[0], p[1]) for p in b["footprint_xz"]]
        assert len(ring) >= 3
        assert polygon_area(ring) >= 8.0
        for x, z in ring:
            assert math.isfinite(x) and math.isfinite(z)
            assert -HALF_CHUNK_M <= x <= HALF_CHUNK_M
            assert -HALF_CHUNK_M <= z <= HALF_CHUNK_M

        sx, sz = b["subchunk_xy"]
        assert 0 <= sx <= 3 and 0 <= sz <= 3
        cx, cz = polygon_centroid(ring)
        expected_sx = max(0, min(3, int(math.floor((cx + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M))))
        expected_sz = max(0, min(3, int(math.floor((cz + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M))))
        assert [sx, sz] == [expected_sx, expected_sz]

    for p in chunk["parks"]:
        ring = [(pt[0], pt[1]) for pt in p["polygon_xz"]]
        assert len(ring) >= 3
        assert polygon_area(ring) >= 25.0
        for x, z in ring:
            assert math.isfinite(x) and math.isfinite(z)
            assert -HALF_CHUNK_M <= x <= HALF_CHUNK_M
            assert -HALF_CHUNK_M <= z <= HALF_CHUNK_M

    for prop in chunk["props"]:
        px, pz = prop["pos_xz"]
        assert math.isfinite(px) and math.isfinite(pz)
        assert -HALF_CHUNK_M <= px <= HALF_CHUNK_M
        assert -HALF_CHUNK_M <= pz <= HALF_CHUNK_M
        assert math.isfinite(prop["radius_m"]) and math.isfinite(prop["height_m"])

    for wz in chunk["walkable_zones"]:
        min_x, min_z, max_x, max_z = wz["bounds_xz"]
        for v in (min_x, min_z, max_x, max_z):
            assert math.isfinite(v)
            assert -HALF_CHUNK_M <= v <= HALF_CHUNK_M
        assert min_x < max_x and min_z < max_z


@pytest.mark.parametrize("chunk_id", ALL_CHUNK_IDS)
def test_real_nyc_buildings_hydrants_trees_and_semantic_tags(
    chunk_id: str,
    compiled_chunks: dict[str, dict],
) -> None:
    chunk = compiled_chunks[chunk_id]

    assert len(chunk["buildings"]) >= 20
    assert len(chunk["parks"]) >= 1

    hydrants = [p for p in chunk["props"] if p["kind"] == "dep_hydrant"]
    trees = [p for p in chunk["props"] if p["kind"] == "street_tree"]
    assert len(hydrants) >= 10
    assert len(trees) >= 30

    # DEP hydrants strictly carry MAT_PRESSURIZED_WATER | MAT_FERROUS (256 | 1 = 257)
    for h in hydrants:
        assert (h["material_mask"] & 257) == 257
        assert h["id"].startswith("dep_hydrant_")

    # Real NYC street trees carry MAT_THERMAL_IGNITABLE (32)
    for t in trees:
        assert (t["material_mask"] & 32) == 32
        assert t["id"].startswith("street_tree_")

    # Unique IDs within every entity list
    for field in ("buildings", "parks", "props", "walkable_zones"):
        ids = [item["id"] for item in chunk[field]]
        assert len(ids) == len(set(ids)), f"Duplicate IDs in {chunk_id}.{field}"


def test_four_district_domain_semantics(
    compiled_chunks: dict[str, dict],
) -> None:
    # 1. Washington Square Park (exact backward-compatible counts!)
    wsp = compiled_chunks["nyc_wash_sq_0_0"]
    assert len(wsp["buildings"]) == 39
    assert len([p for p in wsp["props"] if p["kind"] == "dep_hydrant"]) == 16
    assert len([p for p in wsp["props"] if p["kind"] == "street_tree"]) == 61
    park_names = {p["name"] for p in wsp["parks"]}
    assert "Washington Square Park" in park_names

    props_by_id = {p["id"]: p for p in wsp["props"]}
    arch = props_by_id["wsp_override_arch_landmark"]
    assert arch["kind"] == "arch_landmark"
    assert math.hypot(arch["pos_xz"][0], arch["pos_xz"][1]) > 20.0

    lamps = [p for p in wsp["props"] if p["kind"] == "cast_iron_lamp"]
    planters = [p for p in wsp["props"] if p["kind"] == "stone_planter"]
    bells = [p for p in wsp["props"] if p["kind"] == "bronze_bell_pylon"]
    assert len(lamps) >= 4 and all((p["material_mask"] & 1) == 1 for p in lamps)
    assert len(planters) >= 4 and all((p["material_mask"] & 68) == 68 for p in planters)
    assert len(bells) >= 2 and all((p["material_mask"] & 17) == 17 for p in bells)

    assert any(
        wz["kind"] == "park_plaza"
        and wz["bounds_xz"][0] <= 0.0 <= wz["bounds_xz"][2]
        and wz["bounds_xz"][1] <= 0.0 <= wz["bounds_xz"][3]
        for wz in wsp["walkable_zones"]
    )

    # 2. Northern SoHo (exact backward-compatible counts!)
    soho = compiled_chunks["nyc_soho_north_0_1"]
    assert len(soho["buildings"]) == 40
    assert len([p for p in soho["props"] if p["kind"] == "dep_hydrant"]) == 18
    assert len([p for p in soho["props"] if p["kind"] == "street_tree"]) == 67
    cast_iron = [b for b in soho["buildings"] if b["style_archetype"] == "soho_cast_iron"]
    assert len(cast_iron) >= 10
    assert all((b["material_mask"] & 1) == 1 for b in cast_iron)

    # 3. West Village / Bleecker Street (-1, 0) - rich Greenwich Village brownstones
    wv = compiled_chunks["nyc_west_village_-1_0"]
    brownstones = [b for b in wv["buildings"] if b["style_archetype"] == "village_brownstone"]
    assert len(brownstones) >= 60
    assert len([p for p in wv["props"] if p["kind"] == "dep_hydrant"]) >= 15
    assert len([p for p in wv["props"] if p["kind"] == "street_tree"]) >= 60

    # 4. Astor Place / Cooper Square (+1, 0) - civic limestone + iconic Alamo Cube landmark!
    astor = compiled_chunks["nyc_astor_place_1_0"]
    civic = [b for b in astor["buildings"] if b["style_archetype"] == "limestone_civic"]
    assert len(civic) >= 15
    astor_props = {p["id"]: p for p in astor["props"]}
    assert "astor_override_alamo_cube" in astor_props
    alamo = astor_props["astor_override_alamo_cube"]
    # Resonant bronze + ferrous (16 | 1 = 17)
    assert (alamo["material_mask"] & 17) == 17
    ax, az = alamo["pos_xz"]
    for b in astor["buildings"]:
        ring = [(p[0], p[1]) for p in b["footprint_xz"]]
        assert not point_in_polygon(ax, az, ring), "Alamo Cube must not overlap any building!"


def test_p1_5_washington_square_arch_not_duplicated_and_at_real_bin_centroid(
    compiled_chunks: dict[str, dict],
) -> None:
    """Regression test for P1-5: BIN 1088400 is never duplicated as both building and prop,
    and wsp_override_arch_landmark sits within 1.0 m of real NYC OTI BIN 1088400's ENU centroid.
    """
    wsp = compiled_chunks["nyc_wash_sq_0_0"]

    bldg_bins = {str(b.get("bin")) for b in wsp["buildings"] if b.get("bin") is not None}
    bldg_ids = {b["id"] for b in wsp["buildings"]}
    assert ARCH_LANDMARK_BIN not in bldg_bins
    assert f"bldg_bin_{ARCH_LANDMARK_BIN}" not in bldg_ids

    arch_props = [p for p in wsp["props"] if p["kind"] == "arch_landmark"]
    assert len(arch_props) == 1
    arch = arch_props[0]
    assert arch["id"] == "wsp_override_arch_landmark"
    sources_text = " ".join(wsp["provenance"]["sources"])
    assert ARCH_LANDMARK_BIN in sources_text
    assert "wsp_override_arch_landmark" in sources_text

    lock_doc = verify_provenance_lock(RAW_DATA_DIR)
    raw_buildings = json.loads(
        (RAW_DATA_DIR / lock_doc["datasets"]["buildings"]["filename"]).read_text(encoding="utf-8")
    )
    wsp_spec = PILOT_CHUNKS[0]
    proj = LocalEnuProjector(wsp_spec.origin_lat, wsp_spec.origin_lon)
    real_arch_centroid: tuple[float, float] | None = None
    for rec in raw_buildings:
        if str(rec.get("bin", "")).strip() == ARCH_LANDMARK_BIN:
            geom = rec.get("the_geom") or {}
            polys = geom.get("coordinates", []) if geom.get("type") == "MultiPolygon" else [geom.get("coordinates", [])]
            for poly in polys:
                if poly and poly[0]:
                    ring = [proj.project(lat, lon) for lon, lat in poly[0]]
                    clipped = clip_polygon_aabb(ring, -HALF_CHUNK_M, -HALF_CHUNK_M, HALF_CHUNK_M, HALF_CHUNK_M)
                    if len(clipped) >= 3:
                        real_arch_centroid = polygon_centroid(clipped)
                        break
    assert real_arch_centroid is not None, "BIN 1088400 missing from locked NYC OTI dataset"

    ax, az = arch["pos_xz"]
    dist_m = math.hypot(ax - real_arch_centroid[0], az - real_arch_centroid[1])
    assert dist_m < 1.0

    assert any(
        wz["kind"] == "park_plaza"
        and wz["bounds_xz"][0] <= ax <= wz["bounds_xz"][2]
        and wz["bounds_xz"][1] <= az <= wz["bounds_xz"][3]
        for wz in wsp["walkable_zones"]
    )


@pytest.mark.parametrize("chunk_id", ALL_CHUNK_IDS)
def test_walkable_zones_are_non_overlapping_and_building_free(
    chunk_id: str,
    compiled_chunks: dict[str, dict],
) -> None:
    chunk = compiled_chunks[chunk_id]
    zones = chunk["walkable_zones"]
    assert len(zones) > 0
    assert any(z["kind"] == "sidewalk" for z in zones)

    # 1. Strictly pairwise non-overlapping (disjoint interiors)
    for i in range(len(zones)):
        ax0, az0, ax1, az1 = zones[i]["bounds_xz"]
        for j in range(i + 1, len(zones)):
            bx0, bz0, bx1, bz1 = zones[j]["bounds_xz"]
            disjoint = (ax1 <= bx0) or (bx1 <= ax0) or (az1 <= bz0) or (bz1 <= az0)
            assert disjoint, (
                f"Overlapping walkable zones in {chunk_id}: "
                f"{zones[i]['id']}={zones[i]['bounds_xz']} vs "
                f"{zones[j]['id']}={zones[j]['bounds_xz']}"
            )

    # 2. Zero overlap between walkable zones and compiled building footprints
    bldg_rings = [[(p[0], p[1]) for p in b["footprint_xz"]] for b in chunk["buildings"]]
    for wz in zones:
        min_x, min_z, max_x, max_z = wz["bounds_xz"]
        for ring in bldg_rings:
            assert not polygon_intersects_aabb(ring, min_x, min_z, max_x, max_z), (
                f"Walkable zone {wz['id']}={wz['bounds_xz']} overlaps a building footprint in {chunk_id}"
            )


def test_city_manifest_v1_valid_and_synced_to_godot(
    compiled_chunks: dict[str, dict],
) -> None:
    manifest_path = OUTPUTS_DIR / CITY_MANIFEST_FILENAME
    assert manifest_path.exists(), f"Missing {manifest_path}"
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes.decode("utf-8"))

    assert manifest["schema_version"] == CITY_MANIFEST_SCHEMA_VERSION == "scanmon.city_manifest.v1"
    assert manifest["city_id"] == CITY_ID == "nyc_manhattan_lower"
    assert manifest["license_mode"] == LICENSE_MODE == "NYC_OPEN_DATA_ONLY"
    assert manifest["osm_mixing"] is False
    assert manifest["chunk_size_m"] == CHUNK_SIZE_M == 256
    assert len(manifest["chunks"]) == 4

    seen_ids = set()
    for entry in manifest["chunks"]:
        cid = entry["chunk_id"]
        seen_ids.add(cid)
        assert entry["district_name"]
        assert len(entry["grid_xy"]) == 2
        assert len(entry["world_offset_xz"]) == 2
        assert len(entry["spawn_xz"]) == 2
        assert entry["theme_accent_hex"].startswith("#")
        assert entry["file_path"] == f"res://assets/world/{cid}.world_chunk.v1.json"

        chunk_file = OUTPUTS_DIR / f"{cid}.world_chunk.v1.json"
        chunk_bytes = chunk_file.read_bytes()
        assert entry["sha256"] == hashlib.sha256(chunk_bytes).hexdigest()

        chunk_doc = compiled_chunks[cid]
        assert entry["building_count"] == len(chunk_doc["buildings"])
        assert entry["hydrant_count"] == len([p for p in chunk_doc["props"] if p["kind"] == "dep_hydrant"])
        assert entry["tree_count"] == len([p for p in chunk_doc["props"] if p["kind"] == "street_tree"])

        # Verify spawn_xz lies in building-free local space
        sx = entry["spawn_xz"][0] - entry["world_offset_xz"][0]
        sz = entry["spawn_xz"][1] - entry["world_offset_xz"][1]
        for b in chunk_doc["buildings"]:
            ring = [(p[0], p[1]) for p in b["footprint_xz"]]
            assert not point_in_polygon(sx, sz, ring), f"Spawn for {cid} overlaps building!"

        # Verify byte-identical sync in client/godot-app/assets/world/
        godot_chunk_path = GODOT_WORLD_DIR / f"{cid}.world_chunk.v1.json"
        assert godot_chunk_path.exists(), f"Missing Godot synced chunk: {godot_chunk_path}"
        assert godot_chunk_path.read_bytes() == chunk_bytes

    assert seen_ids == set(ALL_CHUNK_IDS)
    godot_manifest_path = GODOT_WORLD_DIR / CITY_MANIFEST_FILENAME
    assert godot_manifest_path.exists(), f"Missing Godot synced manifest: {godot_manifest_path}"
    assert godot_manifest_path.read_bytes() == manifest_bytes


def test_offline_recompile_is_byte_deterministic_and_report_accurate(tmp_path: Path) -> None:
    report_live = compile_all_chunks(
        raw_dir=RAW_DATA_DIR,
        outputs_dir=tmp_path,
        schema_path=SCHEMA_PATH,
    )
    committed_report_path = OUTPUTS_DIR / "compile_report.json"
    assert committed_report_path.exists()
    committed_report = json.loads(committed_report_path.read_text(encoding="utf-8"))

    assert report_live["license_mode"] == "NYC_OPEN_DATA_ONLY"
    assert report_live["osm_mixing"] is False
    assert report_live["totals"]["chunk_count"] == 4

    for chunk_meta in committed_report["chunks"]:
        fname = chunk_meta["output_file"]
        committed_bytes = (OUTPUTS_DIR / fname).read_bytes()
        recompiled_bytes = (tmp_path / fname).read_bytes()
        assert committed_bytes == recompiled_bytes, f"Non-deterministic output for {fname}"
        assert hashlib.sha256(committed_bytes).hexdigest() == chunk_meta["output_sha256"]
        assert len(committed_bytes) == chunk_meta["json_bytes"]
        assert len(gzip.compress(committed_bytes, compresslevel=9, mtime=0)) == chunk_meta["gzip_bytes"]

    assert (OUTPUTS_DIR / CITY_MANIFEST_FILENAME).read_bytes() == (tmp_path / CITY_MANIFEST_FILENAME).read_bytes()
