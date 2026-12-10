# Scanmon Creature Lab - Offline Archetype Compiler & 6-Gate QA Harness

> **Architectural Role (Strict Post-Lane-I):**
> Blender **5.2.3 LTS** (`tools/creature-lab`) is strictly our **Offline Canonical Archetype & Modular Part Library Compiler + 6-Gate Automated QA Validator** - **never** a per-creature live baker. At runtime on macOS and iPhone 17 Pro, Godot 4.7.2's on-device Pipeline 3B Parametric Assembler loads these validated canonical `.glb` templates directly (`<300 ms`), drives morphology via authored blendshapes (`schemas/creature_blueprint.v1.json`) + scale-compensated bone rest offsets (never raw non-uniform parent bone shear), and shades via static-variant stylized shaders using the baked vertex-color `Color` attribute (`R=curvature, G=AO, B=accent, A=1.0`).

---

## Directory Layout

```text
tools/creature-lab/
├── README.md
├── scripts/
│   ├── build_archetypes.py          # Headless Blender 5.2 LTS canonical archetype compiler
│   └── validate_archetype.py        # Headless 6-gate true round-trip QA validator
└── outputs/
    ├── biped_hopper_template.glb    # Canonical M1 biped/hopper rig template (Kilnmug/Chimebell)
    ├── biped_hopper_template.usdz   # macOS / iPhone QuickLook preview
    ├── biped_hopper_turnaround.png  # 2x2 studio EEVEE contact sheet (Front, Hero 3/4, Side, Top)
    ├── quadruped_template.glb       # Canonical M1 quadruped rig template (Voltcoil/Plushdamper/Stonebulwark)
    ├── quadruped_template.usdz      # macOS / iPhone QuickLook preview
    ├── quadruped_turnaround.png     # 2x2 studio EEVEE contact sheet (Front, Hero 3/4, Side, Top)
    ├── colliders.json               # Root capsules, bone hurtboxes, ground pads & sockets (+Y up, +Z fwd)
    └── validation_report.json       # Full machine-readable 6-gate QA metrics
```

---

## Exact Reproduction Commands (Blender 5.2.3 LTS)

Verify Blender version (strictly pinned to `5.2.x LTS` per `core spec` / `P2-3`):
```bash
/opt/homebrew/bin/blender --version
```

### 1. Compile Both Milestone 1 Canonical Archetype Templates
```bash
/opt/homebrew/bin/blender --background --python-exit-code 1 \
  --python tools/creature-lab/scripts/build_archetypes.py -- \
  --out tools/creature-lab/outputs
```

### 2. Run All 6 Hard Automated QA Gates (True Round-Trip Re-Import)
```bash
/opt/homebrew/bin/blender --background --python-exit-code 1 \
  --python tools/creature-lab/scripts/validate_archetype.py -- \
  --dir tools/creature-lab/outputs \
  --report tools/creature-lab/outputs/validation_report.json
```
*(Exits `0` only if ALL 6 gates pass on EVERY template; exits `1` on any failure.)*

### 3. Validate a Single Template
```bash
/opt/homebrew/bin/blender --background --python-exit-code 1 \
  --python tools/creature-lab/scripts/validate_archetype.py -- \
  --glb tools/creature-lab/outputs/biped_hopper_template.glb \
  --archetype biped_hopper \
  --report tools/creature-lab/outputs/validation_report.json
```

---

## Canonical Rig, Mesh & Blendshape Contract

- **Coordinate System:** Root at `(0, 0, 0)`, `+Y` up (glTF 2.0 / Godot standard), `+Z` forward, `+X` creature-left, lowest rest-pose foot vertices strictly grounded at `y = 0.000 m (±0.005 m)`.
- **Draw Calls / Surfaces:** `2` (`Body` + `Eyes`), both closed watertight manifolds with consistent outward normals and non-overlapping `UV0 ∈ [0, 1]`.
- **Vertex Color Attribute (`Color` / `COLOR_0`):**
  - `R`: Discrete mean convex curvature `[0, 1]` (`0.5` flat, `>0.5` convex ridges, `<0.5` creases)
  - `G`: BVH hemisphere-raytraced cavity Ambient Occlusion `[0, 1]`
  - `B`: Curated anatomical seam & accent mask `[0, 1]` (crest, ears, dorsal ridge, belly/chest ruff, paws, tail tip)
  - `A`: `1.0`
- **Authored Shape Keys (exact match to `schemas/creature_blueprint.v1.json` + face emotes):**
  - Morphology (6): `torso_roundness`, `torso_elongation`, `limb_length_ratio`, `head_scale_ratio`, `crest_prominence`, `tail_volume`
  - Facial Expression (2): `face_blink`, `face_fierce`
- **Canonical Armature (`28` total bones = `25` deform + `3` non-deforming sockets):**
  - Core: `Root`, `Pelvis`, `Spine`, `Chest`, `Neck`, `Head`, `Eye_L`, `Eye_R`, `Ear_L`, `Ear_R`, `Tail_01`, `Tail_02`, `Tail_03`
  - `biped_hopper` limbs: `Leg_L/R_{Upper,Lower,Foot}`, `Arm_L/R_{Upper,Lower,Hand}`
  - `quadruped` limbs: `Leg_{FL,FR,BL,BR}_{Upper,Lower,Foot}`
  - Rigid Modular Sockets (`use_deform = False`, 0 vertex weights): `Socket_Head_Crest`, `Socket_Back_Shell`, `Socket_Tail_Tip`
- **Embedded glTF NLA Animations (5):** `Idle_Breath`, `Walk_Cycle`, `Attack_Strike`, `Hit_React`, `Stress_Squat`.

---

## Verified Local Baseline (Apple M5 Max, Blender 5.2.3 LTS)

| Metric | `biped_hopper_template.glb` | `quadruped_template.glb` | Hard Gate |
| :--- | :---: | :---: | :---: |
| **QA Status** | **PASS (6/6, 0 warnings)** | **PASS (6/6, 0 warnings)** | 6/6 |
| **Triangles (LOD0)** | `7,176` (`6,784` Body + `392` Eyes) | `6,792` (`6,400` Body + `392` Eyes) | `2,500–8,000` (`≤16k`) |
| **Bones (Deform / Total)** | `25 / 28` (`3` sockets) | `25 / 28` (`3` sockets) | `≤32` deform (`≤64` cap) |
| **Max Skin Weight Error** | `1.30e-07` (`≤4`/vert, `0` orphans) | `1.38e-07` (`≤4`/vert, `0` orphans) | `≤1e-4`, `≤4`/vert |
| **Ground Contact / Height** | `0.000 mm` / `1.0895 m` | `0.000 mm` / `0.9166 m` | `±5 mm` / `[0.4, 2.4] m` |
| **Max Deformed Edge Stretch** | `2.0879x` (`0` NaN / `0` invert) | `2.3864x` (`0` NaN / `0` invert) | `≤2.50x` |
| **Silhouette Circularity (4 Views)** | `0.202–0.405` | `0.159–0.397` | `[0.12, 0.72]` |
| **Hero 3/4 Eye Visibility** | `95.11%` | `92.90%` | `≥85.0%` |
| **GLB Size / USDZ Size** | `734.2 KB` / `941.2 KB` | `711.5 KB` / `895.6 KB` | `< 2 MB` |
| **Build / QA Wall-Clock** | `1.79 s` / `0.70 s` | `1.67 s` / `0.66 s` | Deterministic headless |
