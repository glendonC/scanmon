"""Configuration, constants, and NYC Open Data registry for Scanmon World Lab.

Enforces & 100% permissive NYC Open Data in Milestone 1-2,
strictly zero OSM/ODbL mixing.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Final

# Paths
WORLD_LAB_ROOT: Final[Path] = Path(__file__).resolve().parents[2]
REPO_ROOT: Final[Path] = WORLD_LAB_ROOT.parents[1]
RAW_DATA_DIR: Final[Path] = WORLD_LAB_ROOT / "data" / "raw"
OUTPUTS_DIR: Final[Path] = WORLD_LAB_ROOT / "outputs"
SCHEMA_PATH: Final[Path] = REPO_ROOT / "schemas" / "world_chunk.v1.json"

# Architectural & Legal Invariants
SCHEMA_VERSION: Final[str] = "scanmon.world_chunk.v1"
LICENSE_MODE: Final[str] = "NYC_OPEN_DATA_ONLY"
ALLOWED_NYC_HOST: Final[str] = "data.cityofnewyork.us"

CHUNK_SIZE_M: Final[int] = 256
HALF_CHUNK_M: Final[float] = 128.0
VISUAL_SUBCHUNK_SIZE_M: Final[int] = 64

# NYC State Plane / OTI Building Footprints use US Survey Feet (1200 / 3937 m)
US_SURVEY_FOOT_TO_M: Final[float] = 1200.0 / 3937.0

# Unified 9-Bit Semantic Material Tag Table (schemas/world_chunk.v1.json)
MAT_FERROUS: Final[int] = 1
MAT_CONDUCTIVE_WET: Final[int] = 2
MAT_BRITTLE: Final[int] = 4
MAT_ELASTIC_TENSION: Final[int] = 8
MAT_RESONANT: Final[int] = 16
MAT_THERMAL_IGNITABLE: Final[int] = 32
MAT_MOVABLE_PROP: Final[int] = 64
MAT_CLIMBABLE_LAUNCH: Final[int] = 128
MAT_PRESSURIZED_WATER: Final[int] = 256

MATERIAL_TAG_BITS: Final[dict[str, int]] = {
    "MAT_FERROUS": MAT_FERROUS,
    "MAT_CONDUCTIVE_WET": MAT_CONDUCTIVE_WET,
    "MAT_BRITTLE": MAT_BRITTLE,
    "MAT_ELASTIC_TENSION": MAT_ELASTIC_TENSION,
    "MAT_RESONANT": MAT_RESONANT,
    "MAT_THERMAL_IGNITABLE": MAT_THERMAL_IGNITABLE,
    "MAT_MOVABLE_PROP": MAT_MOVABLE_PROP,
    "MAT_CLIMBABLE_LAUNCH": MAT_CLIMBABLE_LAUNCH,
    "MAT_PRESSURIZED_WATER": MAT_PRESSURIZED_WATER,
}


CITY_ID: Final[str] = "nyc_manhattan_lower"
CITY_MANIFEST_SCHEMA_VERSION: Final[str] = "scanmon.city_manifest.v1"
CITY_MANIFEST_FILENAME: Final[str] = "city_manifest.v1.json"


@dataclass(frozen=True)
class ChunkSpec:
    chunk_id: str
    district: str
    origin_lat: float
    origin_lon: float
    include_wsp_landmarks: bool = False
    include_astor_landmarks: bool = False
    district_name: str = ""
    grid_xy: tuple[int, int] = (0, 0)
    world_offset_xz: tuple[float, float] = (0.0, 0.0)
    spawn_xz: tuple[float, float] = (0.0, 0.0)
    theme_accent_hex: str = "#E47C5B"
    raw_subdir: str = ""


# Four contiguous 256 m x 256 m local-ENU Manhattan chunks (1,024 m x 512 m bounding grid):
#   ( 0, 0): Washington Square Park & surrounding Greenwich Village blocks (byte-compatible core)
#   ( 0, 1): Adjacent Northern SoHo cast-iron block immediately south (~256 m south, byte-compatible core)
#   (-1, 0): West Village / Bleecker Street brownstones (~256 m west of Washington Square Fountain)
#   (+1, 0): Astor Place / Cooper Square NYU/civic limestone & Alamo Cube (~256 m east of Wash Sq)
PILOT_CHUNKS: Final[tuple[ChunkSpec, ...]] = (
    ChunkSpec(
        chunk_id="nyc_wash_sq_0_0",
        district="washington_square_village",
        district_name="Washington Square Park",
        origin_lat=40.730823,
        origin_lon=-73.997332,
        grid_xy=(0, 0),
        world_offset_xz=(0.0, 0.0),
        spawn_xz=(8.5, -9.0),
        theme_accent_hex="#E47C5B",
        raw_subdir="",
        include_wsp_landmarks=True,
    ),
    ChunkSpec(
        chunk_id="nyc_soho_north_0_1",
        district="northern_soho",
        district_name="Northern SoHo",
        origin_lat=40.728520,
        origin_lon=-73.997332,
        grid_xy=(0, 1),
        world_offset_xz=(0.0, 256.0),
        spawn_xz=(14.0, 224.0),
        theme_accent_hex="#52C9E8",
        raw_subdir="",
        include_wsp_landmarks=False,
    ),
    ChunkSpec(
        chunk_id="nyc_west_village_-1_0",
        district="west_village_bleecker",
        district_name="West Village / Bleecker St",
        origin_lat=40.730823,
        origin_lon=-74.000370,
        grid_xy=(-1, 0),
        world_offset_xz=(-256.0, 0.0),
        spawn_xz=(-256.0, 0.0),
        theme_accent_hex="#D97F54",
        raw_subdir="districts_ew",
        include_wsp_landmarks=False,
    ),
    ChunkSpec(
        chunk_id="nyc_astor_place_1_0",
        district="astor_place_cooper",
        district_name="Astor Place / Cooper Sq",
        origin_lat=40.730823,
        origin_lon=-73.994300,
        grid_xy=(1, 0),
        world_offset_xz=(256.0, 0.0),
        spawn_xz=(256.0, 0.0),
        theme_accent_hex="#E2B96F",
        raw_subdir="districts_ew",
        include_wsp_landmarks=False,
        include_astor_landmarks=True,
    ),
)


@dataclass(frozen=True)
class NycDatasetSpec:
    key: str
    dataset_id: str
    agency: str
    name: str
    filename: str
    order_by: str

    @property
    def endpoint(self) -> str:
        return f"https://{ALLOWED_NYC_HOST}/resource/{self.dataset_id}.json"


NYC_DATASETS: Final[tuple[NycDatasetSpec, ...]] = (
    NycDatasetSpec(
        key="buildings",
        dataset_id="5zhs-2jue",
        agency="NYC OTI",
        name="Building Footprints",
        filename="buildings_5zhs-2jue.json",
        order_by="objectid",
    ),
    NycDatasetSpec(
        key="hydrants",
        dataset_id="5bgh-vtsn",
        agency="NYC DEP",
        name="Citywide Hydrants",
        filename="hydrants_5bgh-vtsn.json",
        order_by="unitid",
    ),
    NycDatasetSpec(
        key="parks",
        dataset_id="enfh-gkve",
        agency="NYC Parks",
        name="Parks Properties",
        filename="parks_enfh-gkve.json",
        order_by="objectid",
    ),
    NycDatasetSpec(
        key="trees",
        dataset_id="uvpi-gqnh",
        agency="NYC Parks",
        name="2015 Street Tree Census",
        filename="trees_uvpi-gqnh.json",
        order_by="tree_id",
    ),
)
