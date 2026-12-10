"""Generate verified Claude Opus 5.5 Species & Ability Concept Enrichments for all 6 launch species.

Calls `AnthropicSpeciesEnricher` (zero raw photos; blueprint-only JSON) once per canonical species
with ephemeral prompt caching, strictly verifies blueprint immutability, saves the verified pack to:
  - services/scanmon-gateway/fixtures/species_enrichments_v1.json
  - client/godot-app/assets/fixtures/species_enrichments_v1.json (byte-identical copy)

Security invariant: NEVER prints, logs, or commits ANTHROPIC_API_KEY.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from scanmon_gateway.config import GATEWAY_ROOT, REPO_ROOT
from scanmon_gateway.domain.compiler import CANONICAL_SPECIES, compile_creature_blueprint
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
from scanmon_gateway.providers.anthropic_claude import (
    AnthropicSpeciesEnricher,
    DEFAULT_ENRICHER_MODEL,
    ENRICHER_PROMPT_VERSION,
)

HARD_ENRICH_BUDGET_CAP_MICRO_USD = 1_000_000  # $1.00 hard safety cap

CANONICAL_SPECIES_ORDER: tuple[str, ...] = (
    "species_kilnmug",
    "species_voltcoil",
    "species_lumenfacet",
    "species_chimebell",
    "species_plushdamper",
    "species_stonebulwark",
)

# Representative generic everyday object metadata for each of the 6 canonical launch species
_CANONICAL_OBJECT_SEEDS: dict[str, dict[str, Any]] = {
    "species_kilnmug": {
        "category": "glazed terracotta ceramic mug",
        "topos": [("hollow_vessel", 0.95), ("looped_handle", 0.88)],
        "mat": {"ceramic_mineral": 0.88, "glass_crystalline": 0.06, "metal_alloy": 0.02, "polymer_plastic": 0.01, "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.01},
        "transl": "opaque",
        "patina": ["kiln_speckle", "rim_chip"],
        "pattern": "speckled",
        "palette": [(56.0, 34.0, 36.0, 0.58), (84.0, 4.0, 14.0, 0.28), (36.0, 12.0, 18.0, 0.14)],
        "cm": 11.5,
    },
    "species_voltcoil": {
        "category": "coiled copper-steel tension spring",
        "topos": [("helical_coiled", 0.96), ("elongated_filament", 0.82)],
        "mat": {"ceramic_mineral": 0.02, "glass_crystalline": 0.01, "metal_alloy": 0.89, "polymer_plastic": 0.02, "elastomer_rubber": 0.02, "organic_fibrous": 0.01, "composite_hybrid": 0.03},
        "transl": "opaque",
        "patina": ["brushed_grain", "surface_scratches"],
        "pattern": "ribbed",
        "palette": [(62.0, 26.0, 38.0, 0.52), (68.0, -8.0, -22.0, 0.33), (82.0, -14.0, 42.0, 0.15)],
        "cm": 14.0,
    },
    "species_lumenfacet": {
        "category": "faceted borosilicate glass prism",
        "topos": [("faceted_polyhedron", 0.96), ("sharp_bevel", 0.90)],
        "mat": {"ceramic_mineral": 0.04, "glass_crystalline": 0.89, "metal_alloy": 0.01, "polymer_plastic": 0.03, "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.01},
        "transl": "transparent",
        "patina": ["caustic_prism"],
        "pattern": "faceted",
        "palette": [(86.0, -14.0, -22.0, 0.56), (78.0, 18.0, -20.0, 0.28), (90.0, -4.0, 24.0, 0.16)],
        "cm": 13.5,
    },
    "species_chimebell": {
        "category": "cast brass resonant handbell",
        "topos": [("hollow_bell_dome", 0.96), ("looped_handle", 0.68)],
        "mat": {"ceramic_mineral": 0.02, "glass_crystalline": 0.01, "metal_alloy": 0.89, "polymer_plastic": 0.02, "elastomer_rubber": 0.01, "organic_fibrous": 0.02, "composite_hybrid": 0.03},
        "transl": "opaque",
        "patina": ["brushed_grain", "verdigris_oxidation"],
        "pattern": "banded",
        "palette": [(74.0, 10.0, 48.0, 0.62), (48.0, -18.0, 10.0, 0.24), (32.0, 16.0, 24.0, 0.14)],
        "cm": 16.0,
    },
    "species_plushdamper": {
        "category": "knitted wool plush bolster cushion",
        "topos": [("soft_cushioned", 0.96), ("porous_mesh", 0.80)],
        "mat": {"ceramic_mineral": 0.01, "glass_crystalline": 0.01, "metal_alloy": 0.01, "polymer_plastic": 0.04, "elastomer_rubber": 0.06, "organic_fibrous": 0.85, "composite_hybrid": 0.02},
        "transl": "opaque",
        "patina": ["knitted_pile"],
        "pattern": "woven",
        "palette": [(68.0, -22.0, 16.0, 0.56), (86.0, 6.0, 18.0, 0.29), (58.0, 28.0, 14.0, 0.15)],
        "cm": 32.0,
    },
    "species_stonebulwark": {
        "category": "carved basalt stone block",
        "topos": [("monolithic_block", 0.96), ("sharp_bevel", 0.70)],
        "mat": {"ceramic_mineral": 0.90, "glass_crystalline": 0.02, "metal_alloy": 0.02, "polymer_plastic": 0.01, "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.03},
        "transl": "opaque",
        "patina": ["weathered_moss", "surface_scratches"],
        "pattern": "speckled",
        "palette": [(42.0, 2.0, 5.0, 0.65), (52.0, -12.0, 18.0, 0.22), (28.0, 1.0, 3.0, 0.13)],
        "cm": 18.0,
    },
}


def _load_dotenv_silently(dotenv_path: Path) -> None:
    if not dotenv_path.is_file():
        return
    for raw_line in dotenv_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip("\"'"))


def _build_canonical_blueprint(species_id: str):
    tpl = CANONICAL_SPECIES[species_id]
    seed = _CANONICAL_OBJECT_SEEDS[species_id]

    def ax(v: float) -> AxisEstimate:
        return AxisEstimate(
            value=v,
            ci=(round(max(0.0, v - 0.05), 4), round(min(1.0, v + 0.05), 4)),
            confidence=0.90,
            evidence_basis="observed_visual",
            cues=["canonical_species_template"],
        )

    ir = PhysicalIR(
        schema_version="scanmon.ir.v1",
        scan_id=f"scn_catalog_{species_id}",
        pipeline_versions=PipelineVersions(
            vision_extractor="canonical_catalog:v1",
            prompt_version="ir_haiku_v1.1",
            calibrator="eb_calibrator_v1.0",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict="safe",
            ip_risk_level="none",
            screen_recapture_risk=0.02,
            sensor_depth_available=True,
            pdq_hash_hex=f"{CANONICAL_SPECIES_ORDER.index(species_id) + 1:x}" * 64,
            origin_h3_cell=None,
        ),
        observed=ObservedCues(
            object_category_generic=seed["category"],
            silhouette=SilhouetteCues(aspect_ratio=1.12, solidity=0.84, symmetry_score=0.90),
            structural_topology=[
                TopologyObservation(tag=t, confidence=c) for t, c in seed["topos"]
            ],
            surface_appearance=SurfaceAppearance(
                specular_proxy=0.70 if tpl.dominant_material in ("metal_alloy", "glass_crystalline") else 0.35,
                micro_roughness_proxy=0.18 if tpl.dominant_material in ("metal_alloy", "glass_crystalline") else 0.65,
                translucency_class=seed["transl"],
                patina_wear_cues=seed["patina"],
            ),
            palette_cielab=[
                LabColorEntry(L=L, a=a, b=b, area_weight=w) for L, a, b, w in seed["palette"]
            ],
            procedural_motif=ProceduralMotif(
                pattern_kind=seed["pattern"],
                stripe_freq=0.35,
                speckle_density=0.45,
                weave_scale=0.55 if seed["pattern"] == "woven" else 0.12,
                wear_intensity=0.22,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=seed["cm"],
                scale_confidence=0.92,
                reference_basis="depth_sensor_fused",
            ),
        ),
        inferred=InferredProperties(
            material_family_dist=MaterialFamilyDist(**seed["mat"]),
            physical_axes=PhysicalAxes(
                rigidity=ax(tpl.centroid_axes["rigidity"]),
                elasticity=ax(tpl.centroid_axes["elasticity"]),
                inertia_mass=ax(tpl.centroid_axes["inertia_mass"]),
                conductivity=ax(tpl.centroid_axes["conductivity"]),
                thermal_responsiveness=ax(tpl.centroid_axes["thermal_responsiveness"]),
                optical_reflectivity=ax(tpl.centroid_axes["optical_reflectivity"]),
                acoustic_resonance=ax(tpl.centroid_axes["acoustic_resonance"]),
            ),
        ),
        unknown_flags=[],
    )
    compiled = compile_creature_blueprint(ir, specimen_id=f"spc_catalog_{species_id}")
    assert compiled.blueprint.species_id == species_id, (
        f"Expected {species_id}, compiled {compiled.blueprint.species_id}"
    )
    return compiled.blueprint, tpl


async def enrich_catalog(model_id: str) -> dict[str, Any]:
    _load_dotenv_silently(GATEWAY_ROOT / ".env")
    if not os.getenv("ANTHROPIC_API_KEY"):
        raise RuntimeError("ANTHROPIC_API_KEY must be configured in services/scanmon-gateway/.env")

    enricher = AnthropicSpeciesEnricher(model_id=model_id, max_tokens=1600, effort="medium")
    enrichments_by_id: dict[str, Any] = {}
    telemetry: list[dict[str, Any]] = []
    total_micro = 0

    print(f"=== Generating Live Species Enrichments ({model_id}) for 6 Canonical Species ===", flush=True)
    for idx, species_id in enumerate(CANONICAL_SPECIES_ORDER, start=1):
        if total_micro >= HARD_ENRICH_BUDGET_CAP_MICRO_USD:
            raise RuntimeError(f"Hard enrichment budget cap exceeded: ${total_micro / 1e6:.6f}")

        bp, tpl = _build_canonical_blueprint(species_id)
        # Include both primary 4 abilities and core_2_sidegrade so 100% of specimens have rich flavor
        extra_abls = list(tpl.abilities_primary) + [tpl.core_2_sidegrade]
        res = await enricher.enrich_species(bp, extra_abilities=extra_abls)
        m = res.meta
        total_micro += m.cost_micro_usd
        enr_dict = res.enrichment.model_dump(mode="json")
        enrichments_by_id[species_id] = enr_dict
        telemetry.append(
            {
                "species_id": species_id,
                "model_id": m.model_id,
                "latency_ms": m.latency_ms,
                "input_tokens": m.input_tokens,
                "output_tokens": m.output_tokens,
                "cache_creation_tokens": m.cache_creation_tokens,
                "cache_read_tokens": m.cache_read_tokens,
                "cost_micro_usd": m.cost_micro_usd,
                "request_id": m.request_id,
            }
        )
        print(
            f"  [{idx}/6] {species_id:22s} | {m.latency_ms:5d}ms | "
            f"in={m.input_tokens:4d} out={m.output_tokens:3d} "
            f"cw={m.cache_creation_tokens:4d} cr={m.cache_read_tokens:4d} | "
            f"${m.cost_micro_usd/1e6:.5f} | \"{res.enrichment.tagline}\"",
            flush=True,
        )

    pack = {
        "schema_version": "scanmon.species_enrichments_pack.v1",
        "generated_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "model_id": model_id,
        "prompt_version": ENRICHER_PROMPT_VERSION,
        "species_count": len(enrichments_by_id),
        "total_generation_cost_micro_usd": total_micro,
        "total_generation_cost_usd": round(total_micro / 1_000_000, 6),
        "generation_telemetry": telemetry,
        "enrichments": enrichments_by_id,
    }

    text = json.dumps(pack, indent=2, ensure_ascii=False) + "\n"
    dst_gw = GATEWAY_ROOT / "fixtures" / "species_enrichments_v1.json"
    dst_gd = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "species_enrichments_v1.json"
    dst_gw.parent.mkdir(parents=True, exist_ok=True)
    dst_gd.parent.mkdir(parents=True, exist_ok=True)
    dst_gw.write_text(text, encoding="utf-8")
    dst_gd.write_text(text, encoding="utf-8")
    assert dst_gw.read_bytes() == dst_gd.read_bytes(), "Gateway and Godot enrichment packs differ!"

    print(
        f"\n[DONE] Wrote byte-identical Opus 5.5 species_enrichments_v1.json to:\n"
        f"  - {dst_gw}\n  - {dst_gd}\n"
        f"  Total generation cost: ${total_micro / 1_000_000:.6f}",
        flush=True,
    )
    return pack


def main() -> None:
    parser = argparse.ArgumentParser(description="Enrich all 6 canonical Scanmon species via Claude Opus 5.5")
    parser.add_argument("--model", default=DEFAULT_ENRICHER_MODEL, help="Anthropic model ID (default claude-opus-5-5)")
    args = parser.parse_args()
    asyncio.run(enrich_catalog(args.model))


if __name__ == "__main__":
    main()
