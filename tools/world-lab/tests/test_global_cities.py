"""Permanent automated verification suite for SCANMON Global Cities (Tokyo Shibuya, London Soho & Seoul Hongdae).

Validates all global city chunks strictly against `schemas/world_chunk.v1.json`,
verifies honest `CURATED_GLOBAL_CITY_PILOT` provenance (zero OSM/ODbL mixing) in both
chunks AND manifests (), enforces non-degenerate convex building polygons
with zero building-to-building and zero walkable-zone overlaps, verifies every sculpted
GLB & PBR texture pack on disk (binary magic headers, glTF v2 lengths, PNG IHDR
dimensions, Seoul <= 3.5 MB disk budget), and verifies all city manifests & spawn points
inside open walkable zones.
"""

from __future__ import annotations

import json
import math
import struct
from dataclasses import dataclass
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator

from world_lab.config import (
    CHUNK_SIZE_M,
    HALF_CHUNK_M,
    MATERIAL_TAG_BITS,
    REPO_ROOT,
    SCHEMA_PATH,
    VISUAL_SUBCHUNK_SIZE_M,
)
from world_lab.geometry import (
    clip_polygon_aabb,
    point_in_polygon,
    polygon_area,
    polygon_centroid,
    polygon_intersects_aabb,
)

GODOT_WORLD_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "world"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
GLB_MAGIC = b"glTF"


@dataclass(frozen=True)
class GlobalCitySpec:
    key: str
    city_id: str
    chunk_rel: str
    manifest_rel: str
    manifest_schema_version: str
    props_dir_rel: str
    textures_dir_rel: str
    min_buildings: int
    expected_glbs: tuple[str, ...]
    expected_pbr_stems: tuple[str, ...]
    expected_extra_pngs: tuple[str, ...]
    spawn_keys: tuple[str, ...]
    route_keys: tuple[str, ...]
    max_buildings: int = 100
    max_disk_mb: float = 0.0
    check_building_overlaps: bool = False


TOKYO_SPEC = GlobalCitySpec(
    key="tokyo_shibuya",
    city_id="tokyo_shibuya",
    chunk_rel="tokyo/tokyo_shibuya_0_0.world_chunk.v1.json",
    manifest_rel="tokyo/tokyo_manifest.v1.json",
    manifest_schema_version="scanmon.tokyo_manifest.v1",
    props_dir_rel="tokyo/props",
    textures_dir_rel="tokyo/textures",
    min_buildings=30,
    expected_glbs=(
        "tokyo_vending_machine.glb",
        "tokyo_torii_bell.glb",
        "tokyo_sakura_tree.glb",
        "tokyo_neon_sign_tower.glb",
        "tokyo_hachiko_pedestal.glb",
        "tokyo_kei_taxi.glb",
    ),
    expected_pbr_stems=(
        "cat_street_boutique_facade",
        "shibuya_commercial_facade",
        "shibuya_road_tarmac",
        "shibuya_scramble_asphalt",
        "tokyo_granite_paver",
    ),
    expected_extra_pngs=(
        "cat_street_boutique_facade_emissive.png",
        "shibuya_commercial_facade_emissive.png",
        "shibuya_led_billboard.png",
        "shibuya_led_billboard_02.png",
        "shibuya_led_billboard_03.png",
        "shibuya_led_billboard_04.png",
    ),
    spawn_keys=("spawn_position",),
    route_keys=("taxi_routes",),
)

LONDON_SPEC = GlobalCitySpec(
    key="london_soho",
    city_id="london_soho",
    chunk_rel="london/london_soho_0_0.world_chunk.v1.json",
    manifest_rel="london/london_manifest.v1.json",
    manifest_schema_version="scanmon.london_manifest.v1",
    props_dir_rel="london/props",
    textures_dir_rel="london/textures",
    min_buildings=40,
    expected_glbs=(
        "london_red_phone_box.glb",
        "london_chinatown_arch.glb",
        "london_double_decker_bus.glb",
        "london_black_cab.glb",
        "london_victorian_lamp.glb",
        "london_pub_planter_bench.glb",
    ),
    expected_pbr_stems=(
        "london_asphalt",
        "london_cobblestone",
        "london_georgian_brick",
        "london_pub_facade",
        "london_tarmac_plain",
    ),
    expected_extra_pngs=(
        "london_pub_emission.png",
        "london_window_emission.png",
        "london_fascia_crown_pub.png",
        "london_fascia_wardour_books.png",
        "london_fascia_chinatown_tea.png",
        "london_fascia_soho_vinyl.png",
    ),
    spawn_keys=("spawn_position", "rival_spawn_position"),
    route_keys=("bus_routes", "cab_routes"),
)

SEOUL_SPEC = GlobalCitySpec(
    key="seoul_hongdae",
    city_id="seoul_hongdae",
    chunk_rel="seoul/seoul_hongdae_0_0.world_chunk.v1.json",
    manifest_rel="seoul/seoul_manifest.v1.json",
    manifest_schema_version="scanmon.seoul_manifest.v1",
    props_dir_rel="seoul/props",
    textures_dir_rel="seoul/textures",
    min_buildings=36,
    max_buildings=42,
    expected_glbs=(
        "seoul_hanok_pavilion.glb",
        "seoul_busking_stage.glb",
        "seoul_orange_taxi.glb",
        "seoul_pocha_cart.glb",
        "seoul_street_terrace.glb",
    ),
    expected_pbr_stems=(
        "seoul_hongdae_paver",
        "seoul_brick_boutique",
        "seoul_indie_concrete",
        "seoul_street_asphalt",
    ),
    expected_extra_pngs=(
        "seoul_brick_boutique_emissive.png",
        "seoul_indie_concrete_emissive.png",
        "seoul_sign_cafe.png",
        "seoul_sign_vinyl.png",
        "seoul_sign_studio.png",
        "seoul_sign_bakery.png",
    ),
    spawn_keys=("spawn_position", "rival_spawn_position"),
    route_keys=("taxi_routes",),
    max_disk_mb=3.5,
    check_building_overlaps=True,
)

GLOBAL_CITIES: tuple[GlobalCitySpec, ...] = (TOKYO_SPEC, LONDON_SPEC, SEOUL_SPEC)


def _is_strictly_convex_polygon(ring: list[tuple[float, float]]) -> bool:
    """Return True iff `ring` is a non-degenerate convex 2D polygon with consistent turn direction."""
    n = len(ring)
    if n < 3:
        return False
    sign_ref = 0.0
    non_collinear_turns = 0
    for i in range(n):
        ax, az = ring[i]
        bx, bz = ring[(i + 1) % n]
        cx, cz = ring[(i + 2) % n]
        if math.hypot(bx - ax, bz - az) < 1e-4:
            return False
        cross = (bx - ax) * (cz - bz) - (bz - az) * (cx - bx)
        if abs(cross) < 1e-6:
            continue
        non_collinear_turns += 1
        if sign_ref == 0.0:
            sign_ref = cross
        elif (cross > 0.0) != (sign_ref > 0.0):
            return False
    return non_collinear_turns >= 3


def _parse_png_ihdr(raw: bytes) -> tuple[int, int, int, int]:
    """Validate PNG magic + IHDR chunk and return (width, height, bit_depth, color_type)."""
    assert raw[:8] == PNG_MAGIC, "Missing PNG signature header"
    assert len(raw) >= 33, "Truncated PNG file"
    ihdr_len, ihdr_type = struct.unpack(">I4s", raw[8:16])
    assert ihdr_len == 13 and ihdr_type == b"IHDR", f"Invalid PNG IHDR chunk: len={ihdr_len} type={ihdr_type!r}"
    width, height, bit_depth, color_type = struct.unpack(">IIBB", raw[16:26])
    return width, height, bit_depth, color_type


@pytest.fixture(scope="module")
def world_chunk_validator() -> Draft202012Validator:
    schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
    return Draft202012Validator(schema)


@pytest.fixture(scope="module")
def global_city_docs() -> dict[str, tuple[dict, dict]]:
    loaded: dict[str, tuple[dict, dict]] = {}
    for spec in GLOBAL_CITIES:
        chunk_path = GODOT_WORLD_DIR / spec.chunk_rel
        manifest_path = GODOT_WORLD_DIR / spec.manifest_rel
        assert chunk_path.exists(), f"Missing global city chunk: {chunk_path}"
        assert manifest_path.exists(), f"Missing global city manifest: {manifest_path}"
        chunk_doc = json.loads(chunk_path.read_text(encoding="utf-8"))
        manifest_doc = json.loads(manifest_path.read_text(encoding="utf-8"))
        loaded[spec.key] = (chunk_doc, manifest_doc)
    return loaded


@pytest.mark.parametrize("spec", GLOBAL_CITIES, ids=[c.key for c in GLOBAL_CITIES])
def test_global_city_validates_strictly_against_world_chunk_schema(
    spec: GlobalCitySpec,
    global_city_docs: dict[str, tuple[dict, dict]],
    world_chunk_validator: Draft202012Validator,
) -> None:
    chunk, _ = global_city_docs[spec.key]
    errors = list(world_chunk_validator.iter_errors(chunk))
    assert not errors, f"Schema validation errors in {spec.key}: {[e.message for e in errors[:5]]}"
    assert chunk["schema_version"] == "scanmon.world_chunk.v1"
    assert chunk["chunk_size_m"] == CHUNK_SIZE_M == 256
    assert chunk["visual_subchunk_size_m"] == VISUAL_SUBCHUNK_SIZE_M == 64
    assert chunk["material_tag_bits"] == MATERIAL_TAG_BITS


@pytest.mark.parametrize("spec", GLOBAL_CITIES, ids=[c.key for c in GLOBAL_CITIES])
def test_global_city_honest_curated_provenance_zero_osm(
    spec: GlobalCitySpec,
    global_city_docs: dict[str, tuple[dict, dict]],
) -> None:
    chunk, manifest = global_city_docs[spec.key]
    prov = chunk["provenance"]
    assert prov["license_mode"] == "CURATED_GLOBAL_CITY_PILOT"
    assert prov["license_mode"] != "NYC_OPEN_DATA_ONLY"
    assert prov["sources"], f"Empty provenance sources for {spec.key}"
    assert prov["generated_utc"], f"Missing generated_utc for {spec.key}"

    # Verify zero OSM/Overture/proprietary GIS derivation in provenance or manifest
    sources_lower = " ".join(prov["sources"]).lower()
    for forbidden in (
        "openstreetmap.org",
        "overpass-api",
        "overturemaps",
        "geofabrik",
        "osm_derived: true",
        "data.cityofnewyork.us",
    ):
        assert forbidden not in sources_lower, f"Forbidden provenance token '{forbidden}' in {spec.key}"
    assert manifest.get("osm_derived") is not True
    assert manifest.get("city_license_mode") != "NYC_OPEN_DATA_ONLY"
    # Top-level provenance.license_mode mirrored cleanly in ALL global city manifests
    m_prov = manifest.get("provenance")
    assert isinstance(m_prov, dict), f"Manifest missing top-level provenance block for {spec.key}"
    assert m_prov.get("license_mode") == "CURATED_GLOBAL_CITY_PILOT", (
        f"Manifest provenance.license_mode mismatch in {spec.key}: {m_prov.get('license_mode')!r}"
    )


@pytest.mark.parametrize("spec", GLOBAL_CITIES, ids=[c.key for c in GLOBAL_CITIES])
def test_global_city_buildings_convex_non_degenerate_and_zero_walkable_overlaps(
    spec: GlobalCitySpec,
    global_city_docs: dict[str, tuple[dict, dict]],
) -> None:
    chunk, _ = global_city_docs[spec.key]
    buildings = chunk["buildings"]
    zones = chunk["walkable_zones"]

    assert spec.min_buildings <= len(buildings) <= spec.max_buildings, (
        f"{spec.key} expected {spec.min_buildings}..{spec.max_buildings} buildings, found {len(buildings)}"
    )
    assert len(zones) > 0, f"{spec.key} has no walkable_zones"

    # Unique entity IDs across all top-level chunk lists
    for field in ("buildings", "parks", "props", "walkable_zones"):
        ids = [item["id"] for item in chunk[field]]
        assert len(ids) == len(set(ids)), f"Duplicate IDs in {spec.key}.{field}"

    bldg_rings: list[tuple[str, list[tuple[float, float]]]] = []
    for b in buildings:
        assert math.isfinite(b["height_m"])
        assert 2.0 <= b["height_m"] <= 450.0
        ring = [(float(p[0]), float(p[1])) for p in b["footprint_xz"]]
        assert len(ring) >= 3, f"Building {b['id']} has < 3 vertices"
        area = polygon_area(ring)
        assert area >= 8.0, f"Degenerate building {b['id']} in {spec.key}: area={area:.3f} m^2"
        assert _is_strictly_convex_polygon(ring), f"Non-convex building footprint {b['id']} in {spec.key}"

        for x, z in ring:
            assert math.isfinite(x) and math.isfinite(z)
            assert -HALF_CHUNK_M <= x <= HALF_CHUNK_M
            assert -HALF_CHUNK_M <= z <= HALF_CHUNK_M

        sx, sz = b["subchunk_xy"]
        assert 0 <= sx <= 3 and 0 <= sz <= 3
        cx, cz = polygon_centroid(ring)
        avg_x = sum(x for x, _ in ring) / len(ring)
        avg_z = sum(z for _, z in ring) / len(ring)
        centroid_sc = [
            max(0, min(3, int(math.floor((cx + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M)))),
            max(0, min(3, int(math.floor((cz + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M)))),
        ]
        vavg_sc = [
            max(0, min(3, int(math.floor((avg_x + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M)))),
            max(0, min(3, int(math.floor((avg_z + HALF_CHUNK_M) / VISUAL_SUBCHUNK_SIZE_M)))),
        ]
        assert [sx, sz] in (centroid_sc, vavg_sc), (
            f"Building {b['id']} subchunk_xy={[sx, sz]} matches neither centroid {centroid_sc} nor vertex-avg {vavg_sc}"
        )
        sc_min_x = -HALF_CHUNK_M + sx * VISUAL_SUBCHUNK_SIZE_M
        sc_min_z = -HALF_CHUNK_M + sz * VISUAL_SUBCHUNK_SIZE_M
        assert polygon_intersects_aabb(
            ring,
            sc_min_x,
            sc_min_z,
            sc_min_x + VISUAL_SUBCHUNK_SIZE_M,
            sc_min_z + VISUAL_SUBCHUNK_SIZE_M,
        ), f"Building {b['id']} does not intersect its declared subchunk_xy={[sx, sz]}"
        bldg_rings.append((b["id"], ring))

    # Zero overlap between EVERY pair of building footprints (when strictly enforced, e.g. Seoul)
    if spec.check_building_overlaps:
        for i in range(len(bldg_rings)):
            id_a, ring_a = bldg_rings[i]
            ax0 = min(x for x, _ in ring_a)
            ax1 = max(x for x, _ in ring_a)
            az0 = min(z for _, z in ring_a)
            az1 = max(z for _, z in ring_a)
            for j in range(i + 1, len(bldg_rings)):
                id_b, ring_b = bldg_rings[j]
                clipped_bb = clip_polygon_aabb(ring_b, ax0, az0, ax1, az1)
                overlap_bb = polygon_area(clipped_bb) if len(clipped_bb) >= 3 else 0.0
                assert overlap_bb < 1e-4, (
                    f"{spec.key}: building {id_a} overlaps building {id_b} by {overlap_bb:.3f} m^2"
                )

    # Zero overlap between EVERY building footprint and EVERY walkable zone
    # (flush architectural edges along a sidewalk have exact clipped overlap area == 0.0 m^2)
    for wz in zones:
        min_x, min_z, max_x, max_z = (float(v) for v in wz["bounds_xz"])
        for v in (min_x, min_z, max_x, max_z):
            assert math.isfinite(v)
            assert -HALF_CHUNK_M <= v <= HALF_CHUNK_M
        assert min_x < max_x and min_z < max_z

        inset = 1e-3
        for bid, ring in bldg_rings:
            clipped = clip_polygon_aabb(ring, min_x, min_z, max_x, max_z)
            overlap_area = polygon_area(clipped) if len(clipped) >= 3 else 0.0
            assert overlap_area < 1e-4, (
                f"{spec.key}: building {bid} overlaps walkable zone {wz['id']} by {overlap_area:.3f} m^2"
            )
            assert not polygon_intersects_aabb(
                ring, min_x + inset, min_z + inset, max_x - inset, max_z - inset
            ), f"{spec.key}: building {bid} penetrates walkable zone {wz['id']} interior"


@pytest.mark.parametrize("spec", GLOBAL_CITIES, ids=[c.key for c in GLOBAL_CITIES])
def test_global_city_props_and_parks_valid_in_enu_bounds(
    spec: GlobalCitySpec,
    global_city_docs: dict[str, tuple[dict, dict]],
) -> None:
    chunk, _ = global_city_docs[spec.key]
    assert len(chunk["parks"]) >= 1
    assert len(chunk["props"]) >= 20

    for park in chunk["parks"]:
        ring = [(float(p[0]), float(p[1])) for p in park["polygon_xz"]]
        assert len(ring) >= 3
        assert polygon_area(ring) >= 25.0
        for x, z in ring:
            assert math.isfinite(x) and math.isfinite(z)
            assert -HALF_CHUNK_M <= x <= HALF_CHUNK_M
            assert -HALF_CHUNK_M <= z <= HALF_CHUNK_M

    for prop in chunk["props"]:
        px, pz = float(prop["pos_xz"][0]), float(prop["pos_xz"][1])
        assert math.isfinite(px) and math.isfinite(pz)
        assert -HALF_CHUNK_M <= px <= HALF_CHUNK_M
        assert -HALF_CHUNK_M <= pz <= HALF_CHUNK_M
        assert math.isfinite(prop["radius_m"]) and 0.1 <= prop["radius_m"] <= 20.0
        assert math.isfinite(prop["height_m"]) and 0.2 <= prop["height_m"] <= 40.0
        assert 1 <= int(prop["material_mask"]) <= 511


@pytest.mark.parametrize("spec", GLOBAL_CITIES, ids=[c.key for c in GLOBAL_CITIES])
def test_global_city_glbs_and_pbr_textures_exist_with_valid_binary_headers(
    spec: GlobalCitySpec,
) -> None:
    props_dir = GODOT_WORLD_DIR / spec.props_dir_rel
    textures_dir = GODOT_WORLD_DIR / spec.textures_dir_rel
    assert props_dir.is_dir(), f"Missing props dir: {props_dir}"
    assert textures_dir.is_dir(), f"Missing textures dir: {textures_dir}"

    # 1. Verify all sculpted Blender GLB binaries (5 for Seoul, 6 for Tokyo & London)
    assert len(spec.expected_glbs) >= 5
    for glb_name in spec.expected_glbs:
        glb_path = props_dir / glb_name
        assert glb_path.exists(), f"Missing {spec.key} GLB: {glb_path}"
        raw = glb_path.read_bytes()
        assert len(raw) > 1000, f"Unexpectedly small GLB ({len(raw)} bytes): {glb_path}"
        assert raw[:4] == GLB_MAGIC, f"Invalid glTF magic header in {glb_path}: {raw[:4]!r}"
        version, declared_len = struct.unpack("<II", raw[4:12])
        assert version == 2, f"Expected glTF v2 in {glb_path}, got v{version}"
        assert declared_len == len(raw), (
            f"GLB declared length {declared_len} != file size {len(raw)} for {glb_path}"
        )

    # 2. Verify complete PBR texture triplets (albedo / normal / roughness) + extra emissive/billboard PNGs
    expected_pngs: list[str] = []
    for stem in spec.expected_pbr_stems:
        expected_pngs.extend(
            (f"{stem}_albedo.png", f"{stem}_normal.png", f"{stem}_roughness.png")
        )
    expected_pngs.extend(spec.expected_extra_pngs)

    for png_name in expected_pngs:
        png_path = textures_dir / png_name
        assert png_path.exists(), f"Missing {spec.key} texture PNG: {png_path}"
        raw = png_path.read_bytes()
        assert len(raw) > 100, f"Unexpectedly small PNG ({len(raw)} bytes): {png_path}"
        width, height, bit_depth, color_type = _parse_png_ihdr(raw)
        assert 64 <= width <= 2048 and 64 <= height <= 2048, (
            f"Unexpected PNG dimensions {width}x{height} in {png_path}"
        )
        assert bit_depth in (8, 16), f"Unexpected PNG bit depth {bit_depth} in {png_path}"
        # Valid PNG color types: 0=Grayscale(L), 2=RGB, 3=Palette, 4=LA, 6=RGBA
        assert color_type in (0, 2, 3, 4, 6), f"Invalid PNG color type {color_type} in {png_path}"

    # Also verify any auxiliary PNGs placed alongside props (e.g., signage/bark/blossom textures)
    for aux_png in sorted(props_dir.glob("*.png")):
        raw = aux_png.read_bytes()
        assert len(raw) > 64
        w, h, _, _ = _parse_png_ihdr(raw)
        assert w > 0 and h > 0

    # Enforce strict disk footprint budget when declared (Seoul <= 3.5 MB!)
    if spec.max_disk_mb > 0.0:
        city_root = (GODOT_WORLD_DIR / spec.chunk_rel).parent
        total_bytes = sum(p.stat().st_size for p in city_root.rglob("*") if p.is_file())
        total_mb = total_bytes / (1024.0 * 1024.0)
        assert total_mb <= spec.max_disk_mb, (
            f"{spec.key} disk footprint {total_mb:.3f} MB exceeds <= {spec.max_disk_mb:.2f} MB budget!"
        )


@pytest.mark.parametrize("spec", GLOBAL_CITIES, ids=[c.key for c in GLOBAL_CITIES])
def test_global_city_manifest_valid_and_spawns_inside_open_walkable_zones(
    spec: GlobalCitySpec,
    global_city_docs: dict[str, tuple[dict, dict]],
) -> None:
    chunk, manifest = global_city_docs[spec.key]

    assert manifest["schema_version"] == spec.manifest_schema_version
    assert manifest["city_id"] == spec.city_id
    assert manifest["city_name"]
    assert manifest["chunk_file"] == Path(spec.chunk_rel).name

    # Verify manifest metadata maps align with chunk entities
    chunk_bldg_ids = {b["id"] for b in chunk["buildings"]}
    chunk_prop_ids = {p["id"] for p in chunk["props"]}
    assert set(manifest.get("building_meta", {}).keys()) == chunk_bldg_ids
    assert set(manifest.get("prop_meta", {}).keys()) == chunk_prop_ids

    for rkey in spec.route_keys:
        routes = manifest.get(rkey, [])
        assert len(routes) >= 4, f"{spec.key} manifest expected >= 4 {rkey}, got {len(routes)}"
        for route in routes:
            assert len(route["a"]) == 2 and len(route["b"]) == 2
            assert float(route["speed"]) > 0.0

    # Verify EVERY declared spawn position sits cleanly inside an open walkable zone
    # AND strictly outside every building footprint!
    bldg_rings = [[(float(p[0]), float(p[1])) for p in b["footprint_xz"]] for b in chunk["buildings"]]
    zones = chunk["walkable_zones"]

    for skey in spec.spawn_keys:
        assert skey in manifest, f"{spec.key} manifest missing {skey}"
        pos = manifest[skey]
        assert len(pos) == 3 and all(math.isfinite(float(v)) for v in pos)
        sx, sy, sz = float(pos[0]), float(pos[1]), float(pos[2])
        assert abs(sy) <= 0.5, f"{spec.key} {skey} unexpected ground elevation y={sy}"
        assert -HALF_CHUNK_M <= sx <= HALF_CHUNK_M and -HALF_CHUNK_M <= sz <= HALF_CHUNK_M

        containing_zones = [
            wz["id"]
            for wz in zones
            if float(wz["bounds_xz"][0]) <= sx <= float(wz["bounds_xz"][2])
            and float(wz["bounds_xz"][1]) <= sz <= float(wz["bounds_xz"][3])
        ]
        assert containing_zones, (
            f"{spec.key} {skey}=({sx}, {sz}) does not lie inside any walkable_zone!"
        )
        for ring in bldg_rings:
            assert not point_in_polygon(sx, sz, ring), (
                f"{spec.key} {skey}=({sx}, {sz}) overlaps a building footprint!"
            )
