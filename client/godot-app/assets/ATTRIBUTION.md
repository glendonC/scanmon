# Scanmon NYC 3D World & PBR Asset Attribution Ledger

All external assets bundled or derived in `client/godot-app/assets/world/` are strictly **CC0 1.0 Universal (Public Domain)**, fetched reproducibly via [`tools/world-lab/scripts/fetch_cc0_assets.py`](../../../tools/world-lab/scripts/fetch_cc0_assets.py) and compiled/calibrated via [`tools/world-lab/scripts/build_nyc_assets.py`](../../../tools/world-lab/scripts/build_nyc_assets.py) using **Blender 5.2.3 LTS**.

No proprietary, CC-BY-NC, or restricted third-party assets are included.

---

## 1. Verified External CC0 1.0 PBR Texture Sources

| Slot / Target | Provider | Asset ID | Author(s) | License | Source URL | Usage |
|---|---|---|---|---|---|---|
| `plaza_granite` | Poly Haven | `granite_tile` | Charlotte Baglioni | CC0 1.0 Universal | https://polyhaven.com/a/granite_tile | Washington Square Plaza granite paving tiles (calibrated to ~0.60 sRGB luminance) |
| `park_grass` | ambientCG | `Grass004` | Lennart Demes (ambientCG) | CC0 1.0 Universal | https://ambientcg.com/view?id=Grass004 | Washington Square Park lawn grass with earthy micro-detail |
| `nyc_asphalt` | Poly Haven | `asphalt_02` | Rob Tuytel | CC0 1.0 Universal | https://polyhaven.com/a/asphalt_02 | Manhattan roadway weathered asphalt (calibrated dark warm charcoal `#52565E`) |
| `sidewalk_concrete` | Poly Haven | `concrete_pavement_02` | Charlotte Baglioni | CC0 1.0 Universal | https://polyhaven.com/a/concrete_pavement_02 | NYC brushed concrete sidewalk slabs with expansion joints |
| `roof_tar_gravel` | Poly Haven | `gravel_concrete` | Charlotte Baglioni, Dario Barresi | CC0 1.0 Universal | https://polyhaven.com/a/gravel_concrete | Urban Manhattan gravel/tar rooftop deck material |
| `limestone_marble` | ambientCG | `Travertine009` | Lennart Demes (ambientCG) | CC0 1.0 Universal | https://ambientcg.com/view?id=Travertine009 | Warm carved travertine/limestone for Washington Square Arch, Fountain & facades |
| `base_red_brick` | Poly Haven | `red_brick_03` | Rob Tuytel | CC0 1.0 Universal | https://polyhaven.com/a/red_brick_03 | Masonry base layer composited into `brownstone_facade` PBR atlas |
| `base_sandstone` | Poly Haven | `white_sandstone_blocks_02` | Rob Tuytel | CC0 1.0 Universal | https://polyhaven.com/a/white_sandstone_blocks_02 | Ashlar stone base layer composited into `limestone_civic_facade` PBR atlas |
| `base_metal_plate` | Poly Haven | `metal_plate` | Rob Tuytel | CC0 1.0 Universal | https://polyhaven.com/a/metal_plate | Cast-iron base grain composited into `soho_cast_iron_facade` & iron roughness |
| `tree_bark_platanus` | Poly Haven | `bark_platanus` | Dimitrios Savva | CC0 1.0 Universal | https://polyhaven.com/a/bark_platanus | London Plane (*Platanus*) furrowed bark packed into `nyc_leafy_tree_a/b.glb` |
| `bench_wood_planks` | Poly Haven | `brown_planks_04` | Rob Tuytel | CC0 1.0 Universal | https://polyhaven.com/a/brown_planks_04 | Wood slat grain packed into `nyc_park_bench.glb` |
| `pedestrian_wool` | Poly Haven | `caban` | Rico Cilliers, colormass | CC0 1.0 Universal | https://polyhaven.com/a/caban | Woven wool normal/roughness/albedo (desaturated neutral maskable) packed into `nyc_pedestrian.glb` |
| `pedestrian_denim` | Poly Haven | `denim_fabric_03` | Rico Cilliers, colormass | CC0 1.0 Universal | https://polyhaven.com/a/denim_fabric_03 | Indigo-charcoal twill trouser PBR fabric packed into `nyc_pedestrian.glb` |

### Source Download Checksums (SHA-256, 1K PNG Originals)

| Asset ID | Map | Download URL | SHA-256 |
|---|---|---|---|
| `granite_tile` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/granite_tile/*` | `cae3fceb...3384` / `461e2561...52d8` / `7ddf8550...957e` |
| `asphalt_02` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/asphalt_02/*` | `68f85c76...6bd3` / `b2069741...a959` / `aa820bd7...8300` |
| `concrete_pavement_02` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/concrete_pavement_02/*` | `ec040544...6bbf` / `7105764f...56c1` / `c6def6c3...40c1a` |
| `gravel_concrete` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/gravel_concrete/*` | `db4a08d0...46cb` / `5a6cad38...15db` / `a06e5ad7...71d0` |
| `red_brick_03` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/red_brick_03/*` | `f275e0ba...00af` / `02bb550a...88e7` / `71586f98...474a5` |
| `white_sandstone_blocks_02` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/white_sandstone_blocks_02/*` | `139b4841...838a` / `35bb805b...58e1` / `c85b2389...220c` |
| `metal_plate` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/metal_plate/*` | `00401b4c...c2e9` / `d858021e...6741` / `aa6e4947...ed2e` |
| `bark_platanus` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/bark_platanus/*` | `127a6926...73ff` / `fb0a69f2...4d4d0` / `df195190...66e9` |
| `brown_planks_04` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/brown_planks_04/*` | `cd3eb9e3...f815` / `bb18bf32...e65d` / `d436073e...a150` |
| `caban` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/caban/*` | `dd023538...7826` / `8a266ba7...08a8` / `45027a10...9ccb` |
| `denim_fabric_03` | Diffuse / NormalGL / Rough | `https://dl.polyhaven.org/file/ph-assets/Textures/png/1k/denim_fabric_03/*` | `92f3cf85...1e86` / `6c03c82b...fb94` / `ea875f1d...a5fb` |
| `Grass004` | 1K-PNG ZIP (`Color`, `NormalGL`, `Roughness`) | `https://ambientcg.com/get?file=Grass004_1K-PNG.zip` | ZIP: `9bdb8a28536f437e910824096dd8a3d8276d5186a27ad067dea4e2e762a6981b` |
| `Travertine009` | 1K-PNG ZIP (`Color`, `NormalGL`, `Roughness`) | `https://ambientcg.com/get?file=Travertine009_1K-PNG.zip` | ZIP: `015567980a19c2af6e41aa2817871f9f0327c4fa12104fba61bffc5a68649bf8` |

---

## 2. Baked NYC Architectural Facade PBR Tile Atlases (1024×1024)

Synthesized deterministically in `tools/world-lab/scripts/build_nyc_assets.py` by compositing the CC0 masonry/metal base sets above with multi-story NYC architectural window reveals, lintels, sills, pilasters, cornices, cast-iron fire escapes, Sobel/RNM OpenGL normal maps, and physically distinct glass (`0.10–0.13`) vs. masonry (`0.74–0.90`) roughness maps:

- `world/textures/brownstone_facade_{albedo,normal,roughness}.png` - Greenwich Village brownstone/brick townhouse (3 stories × 4 sash-window bays) - **CC0 / Original Project Asset**
- `world/textures/soho_cast_iron_facade_{albedo,normal,roughness}.png` - Northern SoHo Cast-Iron Historic District (3 stories × 4 arched loft bays, fluted pilasters, dentil cornices, wrought-iron fire escape) - **CC0 / Original Project Asset**
- `world/textures/limestone_civic_facade_{albedo,normal,roughness}.png` - NYU / Washington Square monumental limestone civic bays (3 stories × 4 bays, rusticated stone piers, bronze mullions) - **CC0 / Original Project Asset**
- `world/textures/modern_midrise_facade_{albedo,normal,roughness}.png` - Manhattan precast spandrel & recessed tinted curtain-wall grid (4 stories × 4 bays) - **CC0 / Original Project Asset**

---

## 3. Original Sculpted & Rigged 3D `.glb` Assets (Blender 5.2.3 LTS)

All 3D models below were authored deterministically from scratch in `tools/world-lab/scripts/build_nyc_assets.py` (original project assets under project license / CC0-compatible), packing only the verified CC0 PBR textures above and procedural alpha-cutout foliage/taxi-livery maps:

| File | Category | Triangles | Dimensions (W×H×D m, glTF +Y up) | Key Features |
|---|---|---:|---|---|
| `world/props/washington_square_arch.glb` | Landmark | 3,784 | 20.15 × 23.50 × 8.04 | 9.0m × 14.0m open walk-under coffered barrel vault, radial voussoirs, keystone, 8 fluted pilasters, dentil cornice, granite plinths |
| `world/props/washington_square_fountain.glb` | Landmark | 2,762 | 13.00 × 3.20 × 13.00 | Stepped granite curb, molded limestone coping basin, shimmering water disk, fluted marble bowl, tiered bronze urn & finial |
| `world/props/nyc_dep_hydrant.glb` | Street Prop | 1,329 | 0.48 × 0.88 × 0.46 | Fluted sand-cast iron barrel, bolted flange, brass hose/steamer nozzles, pentagon caps, hanging chains, deep NYC crimson bonnet |
| `world/props/nyc_cast_iron_lamp.glb` | Street Prop | 1,118 | 0.54 × 4.40 × 0.54 | Octagonal plinth, tapered fluted NYC Parks cast-iron shaft, acanthus capital, 4-rib lantern cradle, luminous frosted globe & bronze finial |
| `world/props/nyc_park_bench.glb` | Street Prop | 1,328 | 1.90 × 0.87 × 0.60 | 1939 World's Fair wrought-iron double-circle scrollwork frames, curved armrests, 9 beveled CC0 wood slats |
| `world/props/nyc_stone_planter.glb` | Street Prop | 1,640 | 2.01 × 0.94 × 1.32 | Carved beveled limestone basin, recessed soil bed, lush multi-frond layered green shrubs & anchored marigold blossoms |
| `world/props/nyc_bronze_bell_pylon.glb` | Street Prop | 1,250 | 1.30 × 2.60 × 0.78 | Carved limestone plinth, wrought-iron arched resonance frame, flared patinated bronze bell w/ verdigris bands & hanging clapper |
| `world/props/nyc_leafy_tree_a.glb` | Street Tree | 2,282 | 8.20 × 7.52 × 7.84 | Rooted London Plane trunk (CC0 `bark_platanus`), 5 primary + 15 secondary limbs, ~260 alpha-scissor (`MASK`) cupped leafy branchlet sprigs |
| `world/props/nyc_leafy_tree_b.glb` | Street Tree | 2,282 | 8.92 × 9.14 × 7.57 | Taller mature American Elm / Plane silhouette (distinct branch seed), CC0 `bark_platanus`, alpha-scissor (`MASK`) dappled canopy |
| `world/props/nyc_yellow_cab.glb` | Vehicle | 2,764 | 2.08 × 1.62 × 4.64 | Sculpted NYC sedan silhouette, painted A/C pillars framing tinted glass, checkered side livery, glowing amber `TAXI` roof medallion, 5-spoke wheels |
| `world/characters/nyc_pedestrian.glb` | Rigged Character | 2,526 | 0.65 × 1.72 × 0.34 | 19-bone humanoid `Armature`, smooth `<=4` skinning, neutral maskable `PedestrianCoat` (CC0 `caban`), CC0 denim, knit scarf, leather crossbody bag, 4 NLA clips (`Idle`, `Walk`, `Flee`, `Spectate`) |

### Extra Sculpted NYC Street-Life `.glb` Props (`tools/world-lab/scripts/build_nyc_extra_props.py`, Blender 5.2.3 LTS)

Authored deterministically from scratch (original project assets under project license / CC0-compatible), packing only verified CC0 granite/marble/cast-iron PBR maps above plus procedural NYC signage/canvas/feather atlases:

| File | Category | Triangles | Dimensions (W×H×D m, glTF +Y up) | Key Features |
|---|---|---:|---|---|
| `world/props/nyc_alamo_cube.glb` | Landmark | 480 | 3.84 × 4.92 × 3.74 | Iconic Astor Place weathered-bronze tilted Alamo Cube balanced on its corner pivot over stepped octagonal CC0 granite plinth & brass plaque |
| `world/props/nyc_subway_entrance.glb` | Street Prop | 940 | 2.28 × 3.21 × 3.42 | Classic heritage-green cast-iron Manhattan subway stair railing, descending granite steps, glowing half-green/half-white globes & Vignelli `SUBWAY` header sign |
| `world/props/nyc_cafe_awning_set.glb` | Street Prop | 884 | 3.43 × 2.88 × 1.62 | Greenwich Village terracotta-and-cream striped canvas cafe awning with scalloped valance, 2 brass-rimmed CC0 marble bistro tables & 4 wrought-iron chairs |
| `world/props/nyc_traffic_signal.glb` | Street Prop | 612 | 2.43 × 5.52 × 0.59 | NYC steel corner mast arm with `W 4TH ST` street blade, yellow 3-aspect hanging signal with hooded glowing R/A/G lenses & crosswalk signal box |
| `world/props/nyc_pigeon.glb` | Ambient Wildlife | 247 | 0.64 × 0.15 × 0.48 | Stylized low-poly gliding Manhattan rock pigeon with iridescent emerald-violet neck ring, twin charcoal wingbars & fanned tail (MultiMesh flock) |


---

## Second Global City World (`CURATED_GLOBAL_CITY_PILOT` - Tokyo: Shibuya Scramble & Cat Street)

**Provenance Disclosure ():** All Tokyo Shibuya world geometry (`world/tokyo/tokyo_shibuya_0_0.world_chunk.v1.json`) is explicitly tagged `license_mode: "CURATED_GLOBAL_CITY_PILOT"` (original parametric curated Shibuya pilot authored in `tools/world-lab/scripts/build_tokyo_shibuya.py`, `0` OpenStreetMap data, strictly separated from `NYC_OPEN_DATA_ONLY` Manhattan chunks). All 6 sculpted `.glb` models and 18 procedural PBR `.png` textures below are 100% original CC0-equivalent assets generated in-repo with Blender 5.2.3 LTS and Python/Pillow.

### Tokyo Sculpted 3D Props (`world/tokyo/props/*.glb`)
| Asset | Category | Generator | Notes |
|---|---|---|---|
| `world/tokyo/props/tokyo_vending_machine.glb` | Interactive Prop (`MAT_FLUID_CONTAINER \| MAT_FERROUS`) | `build_tokyo_shibuya.py` (Blender 5.2.3 LTS) | Japanese beverage vending machine with illuminated display bays & chilled bottle rack |
| `world/tokyo/props/tokyo_torii_bell.glb` | Interactive Landmark (`MAT_RESONANT`) | `build_tokyo_shibuya.py` (Blender 5.2.3 LTS) | Vermilion pocket-shrine Torii gate with suspended resonant bronze Suzu bell |
| `world/tokyo/props/tokyo_sakura_tree.glb` | Foliage MultiMesh | `build_tokyo_shibuya.py` (Blender 5.2.3 LTS) | Branching sculpted Japanese cherry blossom (`Somei-Yoshino`) tree with layered pink canopy |
| `world/tokyo/props/tokyo_neon_sign_tower.glb` | Interactive Prop (`MAT_TRANSPARENT \| MAT_FERROUS`) | `build_tokyo_shibuya.py` (Blender 5.2.3 LTS) | Vertical backlit Shibuya neon blade sign tower with steel frame |
| `world/tokyo/props/tokyo_hachiko_pedestal.glb` | Plaza Landmark (`MAT_BRITTLE`) | `build_tokyo_shibuya.py` (Blender 5.2.3 LTS) | Tiered stone Hachiko Plaza memorial pedestal & stylized bronze hound silhouette |
| `world/tokyo/props/tokyo_kei_taxi.glb` | Ambient Traffic | `build_tokyo_shibuya.py` (Blender 5.2.3 LTS) | Sculpted Japanese Crown/Kei urban taxi with illuminated roof lantern |

### Tokyo PBR Textures (`world/tokyo/textures/*.png`)
- `shibuya_scramble_asphalt_{albedo,normal,roughness}.png` - Diagonal Shibuya Scramble crosswalk & Japanese tarmac PBR set (procedural, original)
- `shibuya_road_tarmac_{albedo,normal,roughness}.png` - Perimeter Tokyo urban roadway tarmac PBR set (procedural, original)
- `tokyo_granite_paver_{albedo,normal,roughness}.png` - Hachiko Plaza & Cat Street interlocking granite pavers PBR set (procedural, original)
- `shibuya_commercial_facade_{albedo,normal,roughness,emissive}.png` - Shibuya glass-curtain commercial tower facade & twilight window emission mask (procedural, original)
- `cat_street_boutique_facade_{albedo,normal,roughness,emissive}.png` - Warm Harajuku/Cat Street boutique townhouse facade & evening window glow mask (procedural, original)
- `shibuya_led_billboard.png` - Stylized non-trademarked geometric Shibuya QFRONT LED billboard artwork (procedural, original)

### Custom App Icon (`icons/`)
- `icons/scanmon_app_icon_1024.png` - Original 2× supersampled 1024×1024 Scanmon iOS App Icon generated via `tools/generate_app_icon.py` (Direction A terracotta/cobalt optical viewfinder + Kilnmug silhouette).

---

# Scanmon London (Soho & Chinatown Courtyard) 3D World & PBR Asset Attribution Ledger

All 3D models, PBR texture atlases, and world chunk datasets bundled under `client/godot-app/assets/world/london/` are **100% original in-house procedural assets** authored deterministically via [`tools/world-lab/scripts/build_london_soho.py`](../../../tools/world-lab/scripts/build_london_soho.py) using **Blender 5.2.3 LTS** and pure NumPy texture synthesis.

- **Provenance License Mode:** `CURATED_GLOBAL_CITY_PILOT`
- **Source Dataset:** `curated_london_soho_chinatown_pilot_v1`
- **OSM / ODbL Derived:** `false` (zero OpenStreetMap, Overpass, Overture, or proprietary GIS geometry)
- **External Third-Party Assets:** None (rigged pedestrian base `world/characters/nyc_pedestrian.glb` is already documented in [`ATTRIBUTION.md`](ATTRIBUTION.md) using CC0 Poly Haven fabrics).
- **Total Asset Pack Footprint (iPhone 17 Pro Mobile Budget `< 5.0 MB`):** **4.245 MB** across all 6 GLBs, 17 PBR PNGs, and 2 JSON manifests.

---

## 1. Original Sculpted 3D `.glb` London Hero Assets (Blender 5.2.3 LTS)

All `.glb` models are exported `+Y` up (`export_yup=True`), seated flush at `Y = 0.0`, with embedded procedural textures and strict mobile triangle budgets:

| File | Category | Triangles | Budget | Size (KB) | Dimensions (W×H×D m, glTF) | Key Features |
|---|---|---:|---:|---:|---|---|
| `world/london/props/london_red_phone_box.glb` | Hero Interactive Prop | 714 | ≤ 1,800 | 54.4 | 0.98 × 2.51 × 0.98 | Authentic K6 Jubilee red telephone box: crimson cast-iron corner piers, 3×6 multi-pane window muntin grids, warm amber interior glow, illuminated `"TELEPHONE"` opal transoms, domed cross-vault roof & embossed golden Tudor crowns |
| `world/london/props/london_chinatown_arch.glb` | Hero Landmark Prop | 2,770 | ≤ 4,500 | 143.7 | 11.75 × 8.16 × 2.34 | Four-pillar, three-tier Qing-style London Chinatown Paifang Gate (`5.1 m` open walkable central span): carved stone guardian plinths, crimson lacquer pillars, dougong brackets, upturned glazed jade-green pagoda roofs, golden dragon ridges, `"CHINATOWN"` gilded plaque & 5 glowing red silk palace lanterns |
| `world/london/props/london_double_decker_bus.glb` | Cruising Vehicle | 1,452 | ≤ 2,500 | 103.9 | 2.81 × 4.38 × 9.70 | Iconic Red London Routemaster Double-Decker Bus: twin decks, cream waistband, chrome vertical front radiator grille, smoked warmly-lit upper/lower windows, illuminated `"19 SOHO · PICCADILLY"` destination blinds, West End side banner, rear boarding platform & 4 sculpted wheels |
| `world/london/props/london_black_cab.glb` | Cruising Vehicle | 1,220 | ≤ 1,800 | 75.0 | 2.02 × 1.79 × 4.68 | Sculpted Austin FX4 / TX4 London Hackney Black Cab: glossy jet-black curved upright body, vertical chrome grille, sculpted front fenders w/ twin round chrome headlights, glowing amber `"TAXI"` roof sign, three-window greenhouse & UK rear yellow plate |
| `world/london/props/london_victorian_lamp.glb` | Interactive Street Prop | 540 | ≤ 900 | 36.2 | 0.76 × 4.37 × 0.52 | Westminster/Soho fluted black cast-iron Victorian gas streetlamp: octagonal stepped plinth, brass collar rings, lamplighter ladder-rest crossbar, hexagonal glazed gas lantern w/ 6 dark iron ribs, pitched ventilator hood & spire finial |
| `world/london/props/london_pub_planter_bench.glb` | Interactive Street Prop | 828 | ≤ 1,000 | 53.4 | 2.40 × 0.95 × 0.68 | Classic London cast-iron & weathered oak slatted street bench integrated with a carved Portland stone window-box planter filled with layered green foliage & scarlet English geranium blossom clusters |

EEVEE 3×2 studio inspection contact sheet: [`tools/world-lab/outputs/london_props_contact_sheet.png`](../../../tools/world-lab/outputs/london_props_contact_sheet.png).

---

## 2. Seamless Baked London PBR Texture Sets

Synthesized deterministically in pure NumPy inside `tools/world-lab/scripts/build_london_soho.py` (original project assets, CC0-compatible) with Sobel OpenGL tangent-space normal maps and physically calibrated roughness contrast:

| Texture Set | Resolution | Maps Bundled | Usage |
|---|---|---|---|
| `london_cobblestone` | 512×512 | `albedo`, `normal`, `roughness` | Soho & Chinatown Courtyard granite setts with damp micro-puddle specular roughness contrast (`0.16–0.78` stone crowns vs `0.86–0.94` mortar) |
| `london_georgian_brick` | 1024×1024 | `albedo`, `normal`, `roughness` + `london_window_emission.png` | Soot-kissed Georgian London red/ochre Flemish-bond townhouse brick, cream stucco pilasters, Portland stone lintels/keystones, 3×4 white 6-over-6 sash windows & cozy warm amber flat window glow mask |
| `london_pub_facade` | 1024×1024 | `albedo`, `normal`, `roughness` + `london_pub_emission.png` | Victorian London pub ground-floor burgundy/forest-green mahogany paneling, gilded brass trims, `"THE CROWN / SOHO PUB"` fascia & glowing arched diamond-leaded stained-glass bay windows and double pub doors |
| `london_asphalt` | 512×512 | `albedo`, `normal`, `roughness` | Wet-sheen London dark tarmac pedestrian crossing panels with crisp white thermoplastic `"LOOK RIGHT"` lettering, directional arrow & Pelican crossing studs |
| `london_tarmac_plain` | 512×512 | `albedo`, `normal`, `roughness` | Seamless wet-sheen London carriageway tarmac for Shaftesbury Ave, Regent St, Charing Cross Rd & Brewer St |

---

## 3. Compiled World Data & Manifests

- `world/london/london_soho_0_0.world_chunk.v1.json` - `scanmon.world_chunk.v1` chunk (`256 m × 256 m`, 40 non-overlapping convex buildings, 3 courtyards/plazas, 34 interactive Tier-A props, 11 contiguous walkable zones, 0 overlaps).
- `world/london/london_manifest.v1.json` - `scanmon.london_manifest.v1` architectural & ambient metadata (Victorian pub colorways, 7 Gerrard St hanging red lantern spans / 45 lanterns, 4 Double-Decker Bus routes, 6 Black Cab routes, spawn coordinates).


---

## Fourth Global City World (`CURATED_GLOBAL_CITY_PILOT` - Seoul: Hongdae Neon Alley & Hanok Courtyard), Neutral Rig & Opus 5.5 Shells

**Provenance Disclosure ():** All Seoul Hongdae world geometry (`world/seoul/seoul_hongdae_0_0.world_chunk.v1.json`) and manifest (`world/seoul/seoul_manifest.v1.json`) carry explicit `provenance.license_mode: "CURATED_GLOBAL_CITY_PILOT"` (`0` OpenStreetMap / ODbL data; original in-house procedural assets authored via `tools/world-lab/scripts/build_seoul_hongdae.py` using Blender 5.2.3 LTS + Python/NumPy/Pillow). Total Seoul pack footprint on disk is **1.144 MB** (`<= 3.5 MB` mobile budget).

### Seoul Sculpted 3D Hero Props (`world/seoul/props/*.glb`)
| File | Category | Triangles | Size (KB) | Key Features |
|---|---|---:|---:|---|
| `world/seoul/props/seoul_hanok_pavilion.glb` | Hero Landmark | 3,276 | 214.8 | Curved giwa-tiled hip-and-gable Korean Hanok courtyard pavilion, crimson columns, dancheong eaves, open 5.4 m walkable span |
| `world/seoul/props/seoul_busking_stage.glb` | Interactive Prop (`MAT_FERROUS \| MAT_RESONANT`) | 1,516 | 101.1 | Hongdae aluminum truss busking arch, glowing `HONGDAE LIVE` header, twin Marshall speaker stacks & fairy lights |
| `world/seoul/props/seoul_orange_taxi.glb` | Cruising Vehicle | 840 | 60.7 | Iconic Seoul Haechi orange-and-silver sedan taxi with `SEOUL TAXI` door livery & roof sign |
| `world/seoul/props/seoul_pocha_cart.glb` | Interactive Prop (`MAT_THERMAL_SOURCE`) | 1,002 | 65.9 | Korean orange-tarpaulin street-food pocha canopy cart, interior lantern, tteokbokki/odeng steam counter & stools |
| `world/seoul/props/seoul_street_terrace.glb` | Interactive Prop (`MAT_BRITTLE`) | 888 | 59.5 | Hongdae cedar café terrace deck, striped umbrella, marble bistro table & pastel terrazzo planter bollards |

### Seoul PBR Textures & Global City Signage Polish (`world/seoul/textures/`, `world/tokyo/textures/`, `world/london/textures/`)
- `world/seoul/textures/seoul_{hongdae_paver,brick_boutique,indie_concrete,street_asphalt}_{albedo,normal,roughness,emissive}.png` - 512×512 procedural Seoul Hongdae PBR sets (original CC0-equivalent).
- `world/seoul/textures/seoul_sign_{cafe,vinyl,studio,bakery}.png` - 4 distinct stylized Hongdae storefront signs (original).
- `world/tokyo/textures/shibuya_led_billboard_{02,03,04}.png` - 3 additional distinct Shibuya LED billboard designs (`tools/world-lab/scripts/polish_global_city_signage.py`, original).
- `world/london/textures/london_fascia_{crown_pub,wardour_books,chinatown_tea,soho_vinyl}.png` - 4 distinct Victorian Soho storefront fascias (`polish_global_city_signage.py`, original).
- **Godot Auto-Extracted Embedded GLB Textures Note ():** Any `*.png` files located directly inside `world/tokyo/props/`, `world/london/props/`, or `world/seoul/props/` (`*_tex.png` / `*_Image_0.png`) are automatically extracted by Godot 4.7.2's glTF importer from the embedded textures inside the original `.glb` models documented above; they are not separate external third-party files.

### Sculpted Creature Assets (`creatures/`)
- `creatures/biped_neutral_template.glb` - Original sleek satin neutral biped rig (`9,416` tris, 29 bones, `0.000 mm` ground contact, `98.58%` eye visibility, 6/6 Blender QA PASS) authored in `tools/creature-lab/scripts/build_archetypes.py` so custom Compounding Species biped shells mount flush with zero mug rim/handle remnants.
- `creatures/shells/{percolark,brothknell,platenclack}_{torso,crest}.glb` - 6 sculpted rigid Object-DNA shells authored in Blender 5.2.3 LTS (`tools/creature-lab/scripts/genesis_culinary_species.py`) for the 3 live `claude-opus-5-5` species (`Percolark` Italian Moka Pot, `Brothknell` Ramen Bowl, `Platenclack` Vintage Typewriter).

---

## Custom Human Hero Trainer, 4 Towering `12–13 m` Object-DNA Kaiju Raid Bosses & Re-Sculpted `Voltcoil` (Blender 5.2.3 LTS)

All character, Kaiju boss, and upgraded starter `.glb` models below are **100% original in-house assets** sculpted deterministically in **Blender 5.2.3 LTS** (zero external third-party meshes, zero raw Godot primitives, `44/44` SHA-256 parity with `tools/creature-lab/outputs/`):

| File | Category | Triangles | Size | Dimensions / Height | Key Features & QA Status |
|---|---|---:|---:|---|---|
| `creatures/trainer/hero_trainer.glb` | Playable Hero Trainer (`build_hero_trainer.py`) | 6,228 total (`3,632` active) | 683 KB | `1.720 m` (`0.000 mm` ground) | Articulated humanoid scout rig, 5 modular `Hair_*` meshes, 5 modular `Outfit_*` silhouettes, crossbody Leica optical scanner (`3` metallic finishes), 7 NLA clips (`Idle`, `Walk`, `Sprint`, `Toss_Deploy`, `Command_Point`, `Camera_Aim`, `Cheer`) - **Trainer QA PASS** |
| `creatures/bosses/boss_nyc_boiler_hydrant.glb` | NYC Kaiju Raid Boss (`build_kaiju_bosses.py`) | 17,112 | 1.3 MB | `12.0 m` | **`BOILER-HYDRANT LEVIATHAN`**: cast-iron NYC DEP hydrant & pressurized copper espresso-boiler titan, twin bronze nozzle cannons, hydraulic legs, 2 destructible emissive weakpoints (`SteamValve`, `BoilerCore`), 5 NLA clips - **6/6 Kaiju QA PASS** |
| `creatures/bosses/boss_tokyo_jihanki_rex.glb` | Tokyo Kaiju Raid Boss (`build_kaiju_bosses.py`) | 11,016 | 926 KB | `13.0 m` | **`JIHANKI-REX`**: Japanese beverage vending-machine mech, illuminated glass drink-bay chest, coin-slot visor, twin chilled-can gatling pods, 2 destructible weakpoints (`DrinkBay`, `CoinCore`), 5 NLA clips - **6/6 Kaiju QA PASS** |
| `creatures/bosses/boss_london_chrono_box.glb` | London Kaiju Raid Boss (`build_kaiju_bosses.py`) | 13,712 | 1.2 MB | `12.2 m` | **`CHRONO-BOX SOVEREIGN`**: crimson K6 Jubilee phone-box & Westminster brass pocket-watch colossus, illuminated `"TELEPHONE"` opal crown, spinning clock-gear torso, pendulum hammer, 2 destructible weakpoints (`OpalCrown`, `ClockCore`), 5 NLA clips - **6/6 Kaiju QA PASS** |
| `creatures/bosses/boss_seoul_ampstack_kaiju.glb` | Seoul Kaiju Raid Boss (`build_kaiju_bosses.py`) | 12,540 | 1.1 MB | `12.2 m` | **`AMPSTACK-KAIJU`**: Marshall guitar-amp tower & boombox cassette-deck colossus, LED VU-meter visor, twin speaker-horn fists, 2 destructible weakpoints (`Subwoofer`, `CassetteCore`), 5 NLA clips - **6/6 Kaiju QA PASS** |
| `creatures/quadruped_template.glb` (Re-Sculpt) | Core Starter Rig (`build_archetypes.py`) | ≤ 14,000 | 1.1 MB | Quadruped (`0.000 mm` ground) | Re-sculpted **`Voltcoil`** into an unmistakable living 3.65-turn brushed-copper helical tension spring & 3-rib porcelain spark-plug collar with matte dark-rubber shock boots, brass terminal prongs & J-hook tail (`96.16%` eye visibility) - **6/6 Blender QA PASS** |
