# Scanmon World Lab - Pure-NYC Geospatial City IR Compiler

Offline deterministic geospatial ingestion and compilation pipeline for Scanmon's NYC pilot chunks ([`core spec`](../../architecture docs)).

## Architectural Invariants

- **100% Pure NYC Open Data (`NYC_OPEN_DATA_ONLY`, Zero OSM Mixing - P2-1):** Strictly queries permissive NYC municipal SODA APIs (`https://data.cityofnewyork.us/resource/...`) and locks every fetched snapshot in `data/raw/sources.sha256.json`. Non-NYC/OSM/Overture endpoints are rejected at code level.
- **256 m Local-ENU Chunks + 64 m Visual Sub-Chunks (P1-1):** Exact WGS84 ECEF → local-ENU projection (`+X` East, `+Y` Up, `+Z` South, `x, z ∈ [-128, +128]`), assigning every building to a `4 × 4` visual sub-chunk `[0..3, 0..3]` to respect Godot 4.7 `Mobile`'s 8-light-per-mesh cap.
- **Unified 9-Bit Semantic Material Tags (P0-2):** Tags real NYC DEP fire hydrants (`MAT_PRESSURIZED_WATER | MAT_FERROUS = 257`), real NYC street trees (`MAT_THERMAL_IGNITABLE = 32`), buildings (`soho_cast_iron` ferrous, `village_brownstone`/`limestone_civic` brittle, `landmark_override` brittle+resonant), and curated Washington Square Park landmark/combat props (`arch_landmark`, `cast_iron_lamp`, `stone_planter`, `bronze_bell_pylon`, `park_bench`).
- **Data-Driven `walkable_zones` Only (P1-5):** Synthesizes strictly pairwise non-overlapping, building-free `park_plaza`, `sidewalk`, and `crosswalk` rectangles directly from real NYC park polygons and building footprint negative space (never baked from visual building meshes).
- **Schema-Validated Contract:** Every compiled chunk validates strictly against [`schemas/world_chunk.v1.json`](../../schemas/world_chunk.v1.json).

## Pure-NYC Open Data Sources

| Dataset | Agency | SODA ID | Role in City IR |
| :--- | :--- | :--- | :--- |
| Building Footprints | NYC OTI | `5zhs-2jue` | Footprints (`the_geom`), `height_roof` (US Survey ft → m), `construction_year`, `bin` |
| Citywide Hydrants | NYC DEP | `5bgh-vtsn` | Exact hydrant coordinates & `unitid` (`MAT_PRESSURIZED_WATER \| MAT_FERROUS = 257`) |
| Parks Properties | NYC Parks | `enfh-gkve` | Park polygons (`Washington Square Park`, `Fiorello La Guardia Park`, `Mercer Playground`) |
| 2015 Street Tree Census | NYC Parks | `uvpi-gqnh` | Alive street tree coordinates & DBH-scaled canopy/height (`MAT_THERMAL_IGNITABLE = 32`) |

## Usage (Python 3.15 + `uv`)

```bash
cd tools/world-lab
uv sync

# 1. Fetch live NYC Open Data snapshots and write data/raw/sources.sha256.json
uv run world-lab-fetch

# 2. Verify SHA-256 provenance lock and deterministically compile offline
uv run world-lab-compile

# 3. Run full automated schema, bounds, semantic tag, walkable-zone & determinism tests
uv run pytest -v
```

## Pilot Chunks & Measured Outputs

Two contiguous `256 m × 256 m` local-ENU chunks anchored on Washington Square Park and immediately south into Northern SoHo:

| Chunk | Origin (WGS84) | Buildings (Verts Raw → Simplified) | Parks | Real DEP Hydrants | Real Trees | Authored Overrides | Walkable Zones | Size (JSON / Gzip) | Compile Time |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `nyc_wash_sq_0_0` | `40.730823, -73.997332` | 40 (`289 → 229`) | 1 | 16 | 61 | 23 | 170 | 77,402 B / 7,313 B | 57.90 ms |
| `nyc_soho_north_0_1` | `40.728520, -73.997332` | 40 (`528 → 359`) | 2 | 18 | 67 | 10 | 214 | 90,492 B / 9,081 B | 109.01 ms |
| **Total (2 Chunks)** | - | **80 (`817 → 588`)** | **3** | **34** | **128** | **33** | **384** | **167,894 B / 16,394 B** | **176.45 ms** |

Outputs are written to:
- `outputs/nyc_wash_sq_0_0.world_chunk.v1.json`
- `outputs/nyc_soho_north_0_1.world_chunk.v1.json`
- `outputs/compile_report.json`
