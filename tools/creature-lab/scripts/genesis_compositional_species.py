#!/usr/bin/env python3
"""
SCANMON Live Claude Opus 5.5 Infinite Compositional 3D Part-Graph Proof
=================================================================================
Proves the 10-motif ceiling is DEAD by running 5 completely weird, unseen real-world objects
LIVE through `claude-opus-5-5` -> 40-Sub-Part Compositional 3D Part-Graph Grammar ->
headless Blender 5.2.3 LTS `synthesize_object_shell.py` (ZERO per-object hardcoded Blender code!) ->
6/6 Round-Trip QA PASS -> EEVEE 5-Row Turnaround Contact Sheet:

  1. Vintage Chrome Two-Slice Pop-Up Toaster (`metal_alloy`)
  2. Seven-Ply Maple Street Skateboard (`organic_fibrous`)
  3. Classical Hand-Carved Spruce Violin (`organic_fibrous`)
  4. Retro Dual-Stick Ergonomic Game Controller (`polymer_plastic`)
  5. Glazed Ceramic Bonsai Pot with Cloud-Pruned Pine (`ceramic_mineral`)

Security & Hygiene:
  - Reads `ANTHROPIC_API_KEY` quietly from env or gitignored `services/scanmon-gateway/.env`.
  - NEVER prints, logs, echoes, or writes any API key.
  - Strict Draft 2020-12 JSON Schema, 1000-pt / 4-Law validation, and SHA-256 sync to Godot.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List

from PIL import Image, ImageDraw, ImageFont

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
GATEWAY_DIR = REPO_ROOT / "services" / "scanmon-gateway"
GATEWAY_SRC = GATEWAY_DIR / "src"
SCHEMAS_DIR = REPO_ROOT / "schemas"
SHELLS_OUT_DIR = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "shells"
GODOT_SHELLS_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "shells"
FIXTURES_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures"
WAVE11_FIXTURE_PATH = FIXTURES_DIR / "wave11_discovered_species.json"
CONTACT_SHEET_PATH = SHELLS_OUT_DIR / "wave11_compositional_contact_sheet.png"

SAFE_SLUG_RE = re.compile(r"^[a-z0-9_]{1,64}$")
MAX_SHELL_TRIS = 3500


def _load_api_key_quietly() -> str:
    key = os.getenv("ANTHROPIC_API_KEY", "").strip()
    if key:
        return key
    for env_path in (GATEWAY_DIR / ".env", REPO_ROOT / ".env"):
        if env_path.is_file():
            for raw_line in env_path.read_text(encoding="utf-8").splitlines():
                line = raw_line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                if k.strip() == "ANTHROPIC_API_KEY":
                    val = v.strip().strip('"').strip("'")
                    if val:
                        return val
    raise RuntimeError("ANTHROPIC_API_KEY not found in env or .env")


def _compose_labeled_contact_sheet(
    rows: List[Dict[str, Any]],
    out_png: Path,
) -> None:
    """Stitch all 5 EEVEE 2-view turnaround previews into one crisp annotated contact sheet PNG."""
    header_h = 54
    row_label_h = 34
    pad = 12
    tile_w, tile_h = 1024, 512
    total_w = tile_w + 2 * pad
    total_h = header_h + len(rows) * (tile_h + row_label_h + pad) + pad

    canvas = Image.new("RGB", (total_w, total_h), (18, 22, 29))
    draw = ImageDraw.Draw(canvas)
    try:
        font_hdr = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 17)
        font_row = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 13)
    except OSError:
        font_hdr = ImageFont.load_default()
        font_row = ImageFont.load_default()

    draw.rectangle((0, 0, total_w, header_h), fill=(26, 32, 43))
    draw.text(
        (pad, 17),
        "SCANMON LIVE OPUS 5.5 COMPOSITIONAL 3D PART-GRAPH (5 UNSEEN OBJECTS, 6/6 QA PASS)",
        fill=(242, 245, 250),
        font=font_hdr,
    )

    y = header_h + pad
    for item in rows:
        label = (
            f"{item['index']}. {item['display_name']}  [{item['object_label']}]  |  "
            f"motif={item['motif']}  parts={item['torso_parts']}T+{item['crest_parts']}C  |  "
            f"tris={item['torso_tris']}T+{item['crest_tris']}C  |  "
            f"bytes={item['torso_bytes']//1024}KB+{item['crest_bytes']//1024}KB  |  6/6 QA PASS"
        )
        draw.rectangle((pad, y, pad + tile_w, y + row_label_h), fill=(34, 42, 56))
        draw.text((pad + 10, y + 8), label, fill=(230, 238, 248), font=font_row)
        y += row_label_h

        img = Image.open(item["preview_png"]).convert("RGB")
        if img.size != (tile_w, tile_h):
            img = img.resize((tile_w, tile_h), Image.Resampling.LANCZOS)
        canvas.paste(img, (pad, y))
        y += tile_h + pad

    out_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_png, format="PNG", optimize=True)


def main() -> None:
    if str(GATEWAY_SRC) not in sys.path:
        sys.path.insert(0, str(GATEWAY_SRC))

    import jsonschema
    from referencing import Registry, Resource

    from scanmon_gateway.domain.ability_validator import validate_ability_dag
    from scanmon_gateway.domain.models import (
        AxisEstimate,
        InferredProperties,
        IntegrityAttestation,
        LabColorEntry,
        MaterialFamilyDist,
        ObservedCues,
        PhysicalAxes,
        PhysicalIR,
        PipelineVersions,
        ProceduralMotif,
        ScaleCues,
        SilhouetteCues,
        SurfaceAppearance,
        TopologyObservation,
    )
    from scanmon_gateway.domain.species_growth import (
        build_semantic_vector,
        route_and_compile_species,
        run_blender_shell_synthesizer,
    )
    from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
    from scanmon_gateway.storage.growth_repo import GrowthRepository
    from scanmon_gateway.storage.uuidv7 import utc_now_iso

    api_key = _load_api_key_quietly()

    # Load frozen Draft 2020-12 JSON schema validators
    resources = []
    for sp in sorted(SCHEMAS_DIR.glob("*.json")):
        sdata = json.loads(sp.read_text(encoding="utf-8"))
        if sdata.get("$id"):
            resources.append((sdata["$id"], Resource.from_contents(sdata)))
    registry = Registry().with_resources(resources)
    bp_validator = jsonschema.Draft202012Validator(
        json.loads((SCHEMAS_DIR / "creature_blueprint.v1.json").read_text(encoding="utf-8")),
        registry=registry,
    )
    tpl_validator = jsonschema.Draft202012Validator(
        json.loads((SCHEMAS_DIR / "species_template.v1.json").read_text(encoding="utf-8")),
        registry=registry,
    )

    def mk_ir(
        *,
        scan_id: str,
        category: str,
        dom_mat: str,
        topos: List[tuple[str, float]],
        axes: Dict[str, float],
        palette: List[tuple[float, float, float, float]],
        patina: List[str],
        specular: float,
        roughness: float,
        longest_cm: float,
        aspect_ratio: float,
        solidity: float,
        symmetry: float,
        pattern_kind: str,
    ) -> PhysicalIR:
        pdq = hashlib.sha256(f"wave11:{scan_id}:{category}".encode("utf-8")).hexdigest()
        mat_dist = {
            "ceramic_mineral": 0.02,
            "metal_alloy": 0.02,
            "glass_crystalline": 0.02,
            "polymer_plastic": 0.02,
            "elastomer_rubber": 0.02,
            "organic_fibrous": 0.02,
            "composite_hybrid": 0.02,
        }
        mat_dist[dom_mat] = 0.88

        def ax(name: str) -> AxisEstimate:
            v = axes[name]
            return AxisEstimate(
                value=v,
                ci=(max(0.0, round(v - 0.07, 4)), min(1.0, round(v + 0.07, 4))),
                confidence=0.90,
                evidence_basis="observed_visual",
                cues=[topos[0][0]],
            )

        return PhysicalIR(
            scan_id=scan_id,
            pipeline_versions=PipelineVersions(
                vision_extractor="claude-haiku-5-5-wave11",
                prompt_version="scanmon_ir_v1.2",
                calibrator="eb_v1",
            ),
            integrity_attestation=IntegrityAttestation(
                on_device_privacy_passed=True,
                safety_verdict="safe",
                ip_risk_level="none",
                screen_recapture_risk=0.01,
                sensor_depth_available=True,
                pdq_hash_hex=pdq,
                origin_h3_cell=None,
            ),
            observed=ObservedCues(
                object_category_generic=category,
                silhouette=SilhouetteCues(
                    aspect_ratio=aspect_ratio,
                    solidity=solidity,
                    symmetry_score=symmetry,
                ),
                structural_topology=[TopologyObservation(tag=t, confidence=c) for t, c in topos],  # type: ignore[arg-type]
                surface_appearance=SurfaceAppearance(
                    specular_proxy=specular,
                    micro_roughness_proxy=roughness,
                    translucency_class="opaque",
                    patina_wear_cues=patina,  # type: ignore[arg-type]
                ),
                palette_cielab=[LabColorEntry(L=L, a=a, b=b, area_weight=w) for L, a, b, w in palette],
                procedural_motif=ProceduralMotif(
                    pattern_kind=pattern_kind,  # type: ignore[arg-type]
                    stripe_freq=0.30,
                    speckle_density=0.22,
                    weave_scale=0.18,
                    wear_intensity=0.28,
                ),
                scale_cues=ScaleCues(
                    estimated_longest_axis_cm=longest_cm,
                    scale_confidence=0.91,
                    reference_basis="depth_sensor_fused",
                ),
            ),
            inferred=InferredProperties(
                material_family_dist=MaterialFamilyDist(**mat_dist),
                physical_axes=PhysicalAxes(
                    rigidity=ax("rigidity"),
                    elasticity=ax("elasticity"),
                    inertia_mass=ax("inertia_mass"),
                    conductivity=ax("conductivity"),
                    thermal_responsiveness=ax("thermal_responsiveness"),
                    optical_reflectivity=ax("optical_reflectivity"),
                    acoustic_resonance=ax("acoustic_resonance"),
                ),
            ),
            unknown_flags=[],
        )

    weird_specs = [
        {
            "fixture_key": "vintage_toaster",
            "object_label": "Vintage Chrome 2-Slice Toaster",
            "pioneer_player_id": "ply_pioneer_toaster_nyc",
            "city_home": "nyc_manhattan_lower",
            "ir": mk_ir(
                scan_id="scn_w11_vintage_toaster",
                category="vintage chrome two-slice pop-up toaster with lever and toast slots",
                dom_mat="metal_alloy",
                topos=[("monolithic_block", 0.90), ("articulated_hinged", 0.84), ("hollow_vessel", 0.78)],
                axes={
                    "rigidity": 0.86, "elasticity": 0.42, "inertia_mass": 0.70,
                    "conductivity": 0.88, "thermal_responsiveness": 0.94,
                    "optical_reflectivity": 0.86, "acoustic_resonance": 0.52,
                },
                palette=[(78.0, 2.0, 6.0, 0.56), (26.0, 4.0, 8.0, 0.24), (66.0, 22.0, 46.0, 0.20)],
                patina=["brushed_grain", "surface_scratches"],
                specular=0.90, roughness=0.22, longest_cm=28.0,
                aspect_ratio=1.38, solidity=0.84, symmetry=0.92, pattern_kind="banded",
            ),
        },
        {
            "fixture_key": "street_skateboard",
            "object_label": "7-Ply Maple Street Skateboard",
            "pioneer_player_id": "ply_pioneer_skate_tokyo",
            "city_home": "tokyo_shibuya",
            "ir": mk_ir(
                scan_id="scn_w11_street_skateboard",
                category="seven-ply maple street skateboard with forged trucks and urethane wheels",
                dom_mat="organic_fibrous",
                topos=[("aerodynamic_vane", 0.86), ("articulated_hinged", 0.80), ("sharp_bevel", 0.72)],
                axes={
                    "rigidity": 0.76, "elasticity": 0.78, "inertia_mass": 0.56,
                    "conductivity": 0.16, "thermal_responsiveness": 0.20,
                    "optical_reflectivity": 0.28, "acoustic_resonance": 0.48,
                },
                palette=[(62.0, 14.0, 32.0, 0.52), (24.0, 1.0, 2.0, 0.28), (56.0, 48.0, 36.0, 0.20)],
                patina=["surface_scratches", "brushed_grain"],
                specular=0.38, roughness=0.62, longest_cm=80.0,
                aspect_ratio=3.20, solidity=0.76, symmetry=0.90, pattern_kind="banded",
            ),
        },
        {
            "fixture_key": "classical_violin",
            "object_label": "Classical Spruce Violin",
            "pioneer_player_id": "ply_pioneer_violin_london",
            "city_home": "london_soho",
            "ir": mk_ir(
                scan_id="scn_w11_classical_violin",
                category="hand-carved spruce classical violin with ebony scroll pegbox and four strings",
                dom_mat="organic_fibrous",
                topos=[("stringed", 0.96), ("hollow_vessel", 0.88), ("elongated_filament", 0.78)],
                axes={
                    "rigidity": 0.66, "elasticity": 0.48, "inertia_mass": 0.36,
                    "conductivity": 0.08, "thermal_responsiveness": 0.26,
                    "optical_reflectivity": 0.54, "acoustic_resonance": 0.96,
                },
                palette=[(48.0, 32.0, 38.0, 0.62), (22.0, 4.0, 6.0, 0.22), (76.0, 16.0, 34.0, 0.16)],
                patina=["brushed_grain", "clean_factory"],
                specular=0.66, roughness=0.34, longest_cm=59.0,
                aspect_ratio=2.65, solidity=0.72, symmetry=0.94, pattern_kind="ribbed",
            ),
        },
        {
            "fixture_key": "game_controller",
            "object_label": "Retro Dual-Stick Game Controller",
            "pioneer_player_id": "ply_pioneer_gamepad_seoul",
            "city_home": "seoul_hongdae",
            "ir": mk_ir(
                scan_id="scn_w11_game_controller",
                category="retro dual-stick ergonomic game controller with d-pad and face buttons",
                dom_mat="polymer_plastic",
                topos=[("articulated_hinged", 0.88), ("monolithic_block", 0.76), ("looped_handle", 0.68)],
                axes={
                    "rigidity": 0.72, "elasticity": 0.58, "inertia_mass": 0.42,
                    "conductivity": 0.74, "thermal_responsiveness": 0.34,
                    "optical_reflectivity": 0.52, "acoustic_resonance": 0.44,
                },
                palette=[(44.0, -6.0, -24.0, 0.54), (82.0, -2.0, -4.0, 0.24), (58.0, 44.0, 26.0, 0.22)],
                patina=["clean_factory", "surface_scratches"],
                specular=0.58, roughness=0.38, longest_cm=16.0,
                aspect_ratio=1.55, solidity=0.74, symmetry=0.96, pattern_kind="solid",
            ),
        },
        {
            "fixture_key": "bonsai_pot",
            "object_label": "Glazed Ceramic Bonsai Pot",
            "pioneer_player_id": "ply_pioneer_bonsai_tokyo",
            "city_home": "tokyo_shibuya",
            "ir": mk_ir(
                scan_id="scn_w11_bonsai_pot",
                category="glazed stoneware bonsai planter pot with gnarled miniature pine tree canopy",
                dom_mat="ceramic_mineral",
                topos=[("hollow_vessel", 0.90), ("porous_mesh", 0.82), ("soft_cushioned", 0.64)],
                axes={
                    "rigidity": 0.80, "elasticity": 0.36, "inertia_mass": 0.76,
                    "conductivity": 0.14, "thermal_responsiveness": 0.58,
                    "optical_reflectivity": 0.46, "acoustic_resonance": 0.40,
                },
                palette=[(46.0, -18.0, -14.0, 0.46), (48.0, -28.0, 24.0, 0.34), (44.0, 14.0, 22.0, 0.20)],
                patina=["kiln_speckle", "weathered_moss"],
                specular=0.52, roughness=0.52, longest_cm=26.0,
                aspect_ratio=0.94, solidity=0.72, symmetry=0.68, pattern_kind="speckled",
            ),
        },
    ]

    async def _run_all() -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = GrowthRepository(Path(tmp) / "wave11_growth.sqlite3")
            # Seed all prior discovered species (, 5, 6) to guarantee zero name/archetype collisions
            for prev_name in (
                "discovered_species_v1.json",
                "wave5_discovered_species.json",
                "wave6_discovered_species.json",
            ):
                p = FIXTURES_DIR / prev_name
                if p.is_file():
                    prev_doc = json.loads(p.read_text(encoding="utf-8"))
                    for item in prev_doc.get("discovered_species", []):
                        tpl_d = item.get("species_template")
                        if isinstance(tpl_d, dict) and tpl_d.get("species_id"):
                            sem_v = build_semantic_vector(
                                str(tpl_d.get("object_archetype_key", "curio")),
                                list(tpl_d.get("semantic_tokens", ["curio"])),
                            )
                            repo.save_species_and_index(
                                template_dict=tpl_d,
                                semantic_vector=sem_v,
                                encounter_kind=str(item.get("route_branch", "FIRST_DISCOVERY_GENESIS")),
                            )

            opus = OpusGenesisSynthesizer(
                api_key=api_key,
                model_id="claude-opus-5-5",
                timeout_seconds=120.0,
            )

            blueprints_out: List[Dict[str, Any]] = []
            discovered_out: List[Dict[str, Any]] = []
            sheet_rows: List[Dict[str, Any]] = []
            telemetry_rows: List[Dict[str, Any]] = []
            total_cost_micro_usd = 0
            total_latency_ms = 0
            approved_abilities = 0

            for idx, item in enumerate(weird_specs, start=1):
                print(f"\n>>> [{idx}/5 LIVE OPUS 5.5 COMPOSITIONAL GENESIS] {item['object_label']} ...")
                res = await route_and_compile_species(
                    ir=item["ir"],
                    player_id=item["pioneer_player_id"],
                    repo=repo,
                    genesis_provider=opus,
                    shell_synthesizer=run_blender_shell_synthesizer,
                    shells_out_dir=SHELLS_OUT_DIR,
                    m1_rig_compat=True,
                )

                assert res.branch == "FIRST_DISCOVERY_GENESIS", f"Expected Branch 3, got {res.branch}"
                assert res.genesis_meta is not None and not res.genesis_meta.is_mock
                assert res.shell_output is not None

                bp_dict = res.blueprint.model_dump(mode="json")
                tpl_dict = res.species_template.model_dump(mode="json")

                # Validate strictly against Draft 2020-12 JSON Schemas
                bp_validator.validate(bp_dict)
                tpl_validator.validate(tpl_dict)

                # Confirm Opus 5.5 actually composed a Compositional 3D Part-Graph (NOT legacy fallback!)
                pspec = tpl_dict["parametric_shell_spec"]
                assert pspec["archetype_motif"] == "compositional_part_graph", (
                    f"Expected compositional_part_graph, got {pspec['archetype_motif']}"
                )
                pg = pspec["part_graph"]
                assert isinstance(pg, dict) and len(pg["torso_parts"]) >= 2 and len(pg["crest_parts"]) >= 1

                # Confirm 1000-pt budget & 4/4 Counterplay Laws
                cb = res.blueprint.combat_budget
                assert cb.stats_pts == 350 and cb.passive_pts == 150
                assert 475 <= cb.abilities_pts <= 500
                assert 975 <= cb.total_pts <= 1000
                for abl in res.blueprint.abilities:
                    audit = validate_ability_dag(abl)
                    assert audit.status == "APPROVED" and not audit.violations
                    approved_abilities += 1

                # Confirm 6/6 Shell QA + <= 3,500 tris/shell + < 400 KB + safe slug
                assert res.shell_output.torso.qa_passed and res.shell_output.crest.qa_passed
                assert res.shell_output.torso.tri_count <= MAX_SHELL_TRIS
                assert res.shell_output.crest.tri_count <= MAX_SHELL_TRIS
                assert res.shell_output.torso.byte_size < 400_000
                assert res.shell_output.crest.byte_size < 400_000
                mp = res.blueprint.morphology.modular_parts
                assert SAFE_SLUG_RE.match(mp.back_shell.removeprefix("shell:"))
                assert SAFE_SLUG_RE.match(mp.head_crest.removeprefix("shell:"))

                # Byte-identical SHA-256 sync to client/godot-app/assets/creatures/shells/
                GODOT_SHELLS_DIR.mkdir(parents=True, exist_ok=True)
                sync_files = [
                    res.shell_output.torso.file_path,
                    res.shell_output.crest.file_path,
                ]
                if res.shell_output.preview_png and res.shell_output.preview_png.is_file():
                    sync_files.append(res.shell_output.preview_png)
                if res.shell_output.qa_report_path and res.shell_output.qa_report_path.is_file():
                    sync_files.append(res.shell_output.qa_report_path)
                for sf in sync_files:
                    df = GODOT_SHELLS_DIR / sf.name
                    shutil.copy2(sf, df)
                    assert hashlib.sha256(sf.read_bytes()).hexdigest() == hashlib.sha256(df.read_bytes()).hexdigest()

                meta = res.genesis_meta
                total_cost_micro_usd += meta.cost_micro_usd
                total_latency_ms += meta.latency_ms

                torso_part_names = [n["part"] for n in pg["torso_parts"]]
                crest_part_names = [n["part"] for n in pg["crest_parts"]]

                sheet_rows.append(
                    {
                        "index": idx,
                        "display_name": res.blueprint.display_name,
                        "object_label": item["object_label"],
                        "motif": pspec["archetype_motif"],
                        "torso_parts": len(pg["torso_parts"]),
                        "crest_parts": len(pg["crest_parts"]),
                        "torso_tris": res.shell_output.torso.tri_count,
                        "crest_tris": res.shell_output.crest.tri_count,
                        "torso_bytes": res.shell_output.torso.byte_size,
                        "crest_bytes": res.shell_output.crest.byte_size,
                        "preview_png": res.shell_output.preview_png,
                    }
                )
                telemetry_rows.append(
                    {
                        "fixture_key": item["fixture_key"],
                        "object_label": item["object_label"],
                        "species_id": res.blueprint.species_id,
                        "species_slug": res.shell_output.species_slug,
                        "display_name": res.blueprint.display_name,
                        "rig_archetype": res.m1_playable_rig,
                        "dominant_material": res.blueprint.taxonomy.dominant_material,
                        "total_pts": cb.total_pts,
                        "archetype_motif": pspec["archetype_motif"],
                        "torso_part_names": torso_part_names,
                        "crest_part_names": crest_part_names,
                        "torso_tris": res.shell_output.torso.tri_count,
                        "crest_tris": res.shell_output.crest.tri_count,
                        "torso_bytes": res.shell_output.torso.byte_size,
                        "crest_bytes": res.shell_output.crest.byte_size,
                        "torso_sha256": res.shell_output.torso.shell_sha256,
                        "crest_sha256": res.shell_output.crest.shell_sha256,
                        "latency_ms": meta.latency_ms,
                        "cost_micro_usd": meta.cost_micro_usd,
                        "cost_usd": round(meta.cost_micro_usd / 1_000_000.0, 6),
                        "qa_passed": True,
                    }
                )
                print(
                    f"  PASS! {res.blueprint.display_name} ({res.blueprint.species_id}) | "
                    f"rig={res.m1_playable_rig} | budget={cb.total_pts}/1000 | "
                    f"parts={len(torso_part_names)}T+{len(crest_part_names)}C {torso_part_names[:4]} | "
                    f"tris={res.shell_output.torso.tri_count}+{res.shell_output.crest.tri_count} | "
                    f"cost=${meta.cost_micro_usd / 1_000_000.0:.5f} | latency={meta.latency_ms}ms"
                )

                blueprints_out.append(bp_dict)
                discovered_out.append(
                    {
                        "fixture_key": item["fixture_key"],
                        "object_label": item["object_label"],
                        "city_home": item["city_home"],
                        "route_branch": res.branch,
                        "m1_playable_rig": res.m1_playable_rig,
                        "blueprint": bp_dict,
                        "species_template": tpl_dict,
                        "pioneer_metadata": {
                            "discovered_utc": res.species_template.provenance.discovered_utc,
                            "discovery_count": res.discovery_count,
                            "first_discoverer_player_id": item["pioneer_player_id"],
                            "genesis_cost_micro_usd": meta.cost_micro_usd,
                            "genesis_latency_ms": meta.latency_ms,
                            "genesis_model_id": meta.model_id,
                            "parent_species_id": None,
                        },
                        "shell_qa_summary": {
                            "torso_shell_id": res.shell_output.torso.shell_id,
                            "torso_tris": res.shell_output.torso.tri_count,
                            "torso_bytes": res.shell_output.torso.byte_size,
                            "torso_sha256": res.shell_output.torso.shell_sha256,
                            "crest_shell_id": res.shell_output.crest.shell_id,
                            "crest_tris": res.shell_output.crest.tri_count,
                            "crest_bytes": res.shell_output.crest.byte_size,
                            "crest_sha256": res.shell_output.crest.shell_sha256,
                            "qa_passed": True,
                        },
                    }
                )

            assert approved_abilities == 20, f"Expected 20/20 APPROVED abilities, got {approved_abilities}"
            _compose_labeled_contact_sheet(sheet_rows, CONTACT_SHEET_PATH)

            fixture_payload = {
                "schema_version": "scanmon.discovered_species_fixture.v1",
                "adr": "core spec",
                "wave": "wave11_compositional_part_graph_genesis",
                "generated_utc": utc_now_iso(),
                "species_count": len(blueprints_out),
                "live_opus_summary": {
                    "model_id": "claude-opus-5-5",
                    "compositional_catalog_size": 40,
                    "species_minted": len(blueprints_out),
                    "abilities_approved": approved_abilities,
                    "total_latency_ms": total_latency_ms,
                    "total_cost_micro_usd": total_cost_micro_usd,
                    "total_cost_usd": round(total_cost_micro_usd / 1_000_000.0, 6),
                    "contact_sheet_relpath": "tools/creature-lab/outputs/shells/wave11_compositional_contact_sheet.png",
                    "species": telemetry_rows,
                },
                "blueprints": blueprints_out,
                "discovered_species": discovered_out,
            }
            WAVE11_FIXTURE_PATH.write_text(
                json.dumps(fixture_payload, indent=2, sort_keys=True) + "\n",
                encoding="utf-8",
            )
            print("\n=====================================================================")
            print("WAVE 11 LIVE COMPOSITIONAL 3D PART-GRAPH GENESIS COMPLETE (5/5 PASS)!")
            print("=====================================================================")
            print(json.dumps(fixture_payload["live_opus_summary"], indent=2))
            print(f"Fixture written : {WAVE11_FIXTURE_PATH}")
            print(f"Contact sheet   : {CONTACT_SHEET_PATH}")

    asyncio.run(_run_all())


if __name__ == "__main__":
    main()
