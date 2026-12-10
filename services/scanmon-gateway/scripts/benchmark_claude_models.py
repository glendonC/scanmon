"""Live Benchmark Suite: Claude Haiku 5.5 vs Sonnet 5.5 vs Opus 5.5 on 12 3D Everyday Objects.

Evaluates:
  - 12 studio-lit 784x784 WebP 3D everyday objects on exact #808080 neutral matte background
  - Strict material-family top-1 accuracy (both primary and acceptable multi-material set)
  - Topology tag recall (ground-truth visible tags recovered)
  - 7-axis physical calibration Mean Absolute Error (MAE vs ground-truth Ashby/physics estimates)
  - Canonical launch species accuracy (6 core objects compiled through compile_creature_blueprint)
  - Schema validity rate (Draft 2020-12 JSON Schema for both physical_ir.v1 and creature_blueprint.v1)
  - Latency distribution (min / p50 / mean / p95 ms)
  - Ephemeral prompt-cache hit rates (cache_creation_input_tokens vs cache_read_input_tokens)
  - Exact integer micro-USD cost per scan & total spend under a strict $3.50 hard budget cap
  - Live inline safety-gate verification on a mock PII driver license card (safety_verdict == reject_pii)

Security invariant: NEVER prints, logs, or writes ANTHROPIC_API_KEY anywhere.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import statistics
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

from scanmon_gateway.config import GATEWAY_ROOT, SCHEMAS_DIR
from scanmon_gateway.domain.compiler import compile_creature_blueprint
from scanmon_gateway.domain.models import AXIS_NAMES
from scanmon_gateway.providers.anthropic_claude import (
    AnthropicClaudeVisionProvider,
    PROMPT_VERSION,
)
from scanmon_gateway.providers.base import run_image_precheck

HARD_BUDGET_CAP_MICRO_USD = 3_500_000  # Strict $3.50 safety ceiling


@dataclass(frozen=True, slots=True)
class BenchmarkObjectSpec:
    object_id: str
    label: str
    filename: str
    scale_cm: float
    primary_material: str
    acceptable_materials: tuple[str, ...]
    expected_topologies: tuple[str, ...]
    expected_canonical_species: str | None
    gt_axes: dict[str, float]


BENCHMARK_SUITE: tuple[BenchmarkObjectSpec, ...] = (
    BenchmarkObjectSpec(
        object_id="01_terracotta_mug",
        label="Glazed terracotta ceramic mug",
        filename="01_terracotta_mug.webp",
        scale_cm=11.5,
        primary_material="ceramic_mineral",
        acceptable_materials=("ceramic_mineral",),
        expected_topologies=("hollow_vessel", "looped_handle"),
        expected_canonical_species="species_kilnmug",
        gt_axes={
            "rigidity": 0.85,
            "elasticity": 0.10,
            "inertia_mass": 0.58,
            "conductivity": 0.08,
            "thermal_responsiveness": 0.65,
            "optical_reflectivity": 0.52,
            "acoustic_resonance": 0.58,
        },
    ),
    BenchmarkObjectSpec(
        object_id="02_copper_spring",
        label="Coiled copper-steel tension spring",
        filename="02_copper_spring.webp",
        scale_cm=14.0,
        primary_material="metal_alloy",
        acceptable_materials=("metal_alloy",),
        expected_topologies=("helical_coiled",),
        expected_canonical_species="species_voltcoil",
        gt_axes={
            "rigidity": 0.68,
            "elasticity": 0.88,
            "inertia_mass": 0.50,
            "conductivity": 0.94,
            "thermal_responsiveness": 0.82,
            "optical_reflectivity": 0.78,
            "acoustic_resonance": 0.40,
        },
    ),
    BenchmarkObjectSpec(
        object_id="03_glass_prism",
        label="Faceted borosilicate glass prism",
        filename="03_glass_prism.webp",
        scale_cm=13.5,
        primary_material="glass_crystalline",
        acceptable_materials=("glass_crystalline",),
        expected_topologies=("faceted_polyhedron", "sharp_bevel"),
        expected_canonical_species="species_lumenfacet",
        gt_axes={
            "rigidity": 0.86,
            "elasticity": 0.06,
            "inertia_mass": 0.46,
            "conductivity": 0.08,
            "thermal_responsiveness": 0.45,
            "optical_reflectivity": 0.92,
            "acoustic_resonance": 0.38,
        },
    ),
    BenchmarkObjectSpec(
        object_id="04_brass_handbell",
        label="Cast brass resonant handbell",
        filename="04_brass_handbell.webp",
        scale_cm=16.0,
        primary_material="metal_alloy",
        acceptable_materials=("metal_alloy", "composite_hybrid"),
        expected_topologies=("hollow_bell_dome",),
        expected_canonical_species="species_chimebell",
        gt_axes={
            "rigidity": 0.86,
            "elasticity": 0.22,
            "inertia_mass": 0.62,
            "conductivity": 0.85,
            "thermal_responsiveness": 0.76,
            "optical_reflectivity": 0.80,
            "acoustic_resonance": 0.92,
        },
    ),
    BenchmarkObjectSpec(
        object_id="05_wool_bolster",
        label="Knitted wool plush bolster cushion",
        filename="05_wool_bolster.webp",
        scale_cm=32.0,
        primary_material="organic_fibrous",
        acceptable_materials=("organic_fibrous",),
        expected_topologies=("soft_cushioned",),
        expected_canonical_species="species_plushdamper",
        gt_axes={
            "rigidity": 0.10,
            "elasticity": 0.42,
            "inertia_mass": 0.24,
            "conductivity": 0.04,
            "thermal_responsiveness": 0.16,
            "optical_reflectivity": 0.08,
            "acoustic_resonance": 0.08,
        },
    ),
    BenchmarkObjectSpec(
        object_id="06_basalt_block",
        label="Carved basalt stone block",
        filename="06_basalt_block.webp",
        scale_cm=18.0,
        primary_material="ceramic_mineral",
        acceptable_materials=("ceramic_mineral",),
        expected_topologies=("monolithic_block",),
        expected_canonical_species="species_stonebulwark",
        gt_axes={
            "rigidity": 0.96,
            "elasticity": 0.04,
            "inertia_mass": 0.92,
            "conductivity": 0.10,
            "thermal_responsiveness": 0.38,
            "optical_reflectivity": 0.16,
            "acoustic_resonance": 0.20,
        },
    ),
    BenchmarkObjectSpec(
        object_id="07_running_sneaker",
        label="Running sneaker (composite elastomer/mesh)",
        filename="07_running_sneaker.webp",
        scale_cm=29.0,
        primary_material="composite_hybrid",
        acceptable_materials=("composite_hybrid", "elastomer_rubber", "organic_fibrous"),
        expected_topologies=("soft_cushioned",),
        expected_canonical_species=None,
        gt_axes={
            "rigidity": 0.24,
            "elasticity": 0.72,
            "inertia_mass": 0.30,
            "conductivity": 0.05,
            "thermal_responsiveness": 0.18,
            "optical_reflectivity": 0.15,
            "acoustic_resonance": 0.10,
        },
    ),
    BenchmarkObjectSpec(
        object_id="08_aluminum_bottle",
        label="Brushed aluminum insulated water bottle",
        filename="08_aluminum_bottle.webp",
        scale_cm=24.0,
        primary_material="metal_alloy",
        acceptable_materials=("metal_alloy", "composite_hybrid"),
        expected_topologies=("hollow_vessel",),
        expected_canonical_species=None,
        gt_axes={
            "rigidity": 0.86,
            "elasticity": 0.18,
            "inertia_mass": 0.46,
            "conductivity": 0.88,
            "thermal_responsiveness": 0.62,
            "optical_reflectivity": 0.76,
            "acoustic_resonance": 0.58,
        },
    ),
    BenchmarkObjectSpec(
        object_id="09_studio_headphones",
        label="Over-ear studio headphones",
        filename="09_studio_headphones.webp",
        scale_cm=21.0,
        primary_material="composite_hybrid",
        acceptable_materials=("composite_hybrid", "polymer_plastic"),
        expected_topologies=("soft_cushioned",),
        expected_canonical_species=None,
        gt_axes={
            "rigidity": 0.56,
            "elasticity": 0.36,
            "inertia_mass": 0.34,
            "conductivity": 0.34,
            "thermal_responsiveness": 0.28,
            "optical_reflectivity": 0.36,
            "acoustic_resonance": 0.34,
        },
    ),
    BenchmarkObjectSpec(
        object_id="10_linen_book",
        label="Hardcover linen-bound book",
        filename="10_linen_book.webp",
        scale_cm=23.0,
        primary_material="organic_fibrous",
        acceptable_materials=("organic_fibrous",),
        expected_topologies=("monolithic_block",),
        expected_canonical_species=None,
        gt_axes={
            "rigidity": 0.68,
            "elasticity": 0.10,
            "inertia_mass": 0.48,
            "conductivity": 0.04,
            "thermal_responsiveness": 0.18,
            "optical_reflectivity": 0.14,
            "acoustic_resonance": 0.14,
        },
    ),
    BenchmarkObjectSpec(
        object_id="11_folded_umbrella",
        label="Folded wooden-handle umbrella",
        filename="11_folded_umbrella.webp",
        scale_cm=84.0,
        primary_material="composite_hybrid",
        acceptable_materials=("composite_hybrid", "organic_fibrous"),
        expected_topologies=("looped_handle", "elongated_filament"),
        expected_canonical_species=None,
        gt_axes={
            "rigidity": 0.54,
            "elasticity": 0.28,
            "inertia_mass": 0.40,
            "conductivity": 0.32,
            "thermal_responsiveness": 0.28,
            "optical_reflectivity": 0.28,
            "acoustic_resonance": 0.18,
        },
    ),
    BenchmarkObjectSpec(
        object_id="12_potted_succulent",
        label="Potted ceramic succulent plant",
        filename="12_potted_succulent.webp",
        scale_cm=16.0,
        primary_material="composite_hybrid",
        acceptable_materials=("composite_hybrid", "ceramic_mineral", "organic_fibrous"),
        expected_topologies=("hollow_vessel",),
        expected_canonical_species=None,
        gt_axes={
            "rigidity": 0.58,
            "elasticity": 0.18,
            "inertia_mass": 0.56,
            "conductivity": 0.08,
            "thermal_responsiveness": 0.35,
            "optical_reflectivity": 0.24,
            "acoustic_resonance": 0.22,
        },
    ),
)


def _load_dotenv_silently(dotenv_path: Path) -> None:
    if not dotenv_path.is_file():
        return
    for raw_line in dotenv_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip("\"'"))


def _build_validators() -> tuple[Draft202012Validator, Draft202012Validator]:
    resources = []
    for schema_file in sorted(SCHEMAS_DIR.glob("*.json")):
        doc = json.loads(schema_file.read_text(encoding="utf-8"))
        res = Resource.from_contents(doc)
        if "$id" in doc:
            resources.append((doc["$id"], res))
        resources.append((schema_file.name, res))
    registry = Registry().with_resources(resources)
    ir_val = Draft202012Validator(
        json.loads((SCHEMAS_DIR / "physical_ir.v1.json").read_text(encoding="utf-8")),
        registry=registry,
    )
    bp_val = Draft202012Validator(
        json.loads((SCHEMAS_DIR / "creature_blueprint.v1.json").read_text(encoding="utf-8")),
        registry=registry,
    )
    return ir_val, bp_val


def _percentile(values: list[int], pct: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    k = (len(ordered) - 1) * (pct / 100.0)
    lo = int(k)
    hi = min(len(ordered) - 1, lo + 1)
    frac = k - lo
    return round(ordered[lo] * (1.0 - frac) + ordered[hi] * frac, 1)


def _summarize_arm(records: list[dict[str, Any]]) -> dict[str, Any]:
    latencies = [int(r["latency_ms"]) for r in records]
    warm_latencies = [int(r["latency_ms"]) for r in records if r["cache_read_tokens"] > 0]
    cold_latencies = [int(r["latency_ms"]) for r in records if r["cache_creation_tokens"] > 0]

    strict_mat_hits = sum(1 for r in records if r["material_strict_hit"])
    accept_mat_hits = sum(1 for r in records if r["material_acceptable_hit"])
    topo_recalls = [float(r["topology_recall"]) for r in records]
    maes = [float(r["axes_mae"]) for r in records]
    per_axis_errs: dict[str, list[float]] = {ax: [] for ax in AXIS_NAMES}
    for r in records:
        for ax, err in r["per_axis_abs_err"].items():
            per_axis_errs[ax].append(float(err))

    canonical_records = [r for r in records if r["expected_canonical_species"] is not None]
    canonical_hits = sum(
        1 for r in canonical_records if r["compiled_species_id"] == r["expected_canonical_species"]
    )
    ir_valid = sum(1 for r in records if r["ir_schema_valid"])
    bp_valid = sum(1 for r in records if r["blueprint_schema_valid"])
    cache_hits = sum(1 for r in records if r["cache_read_tokens"] > 0)
    cache_writes = sum(1 for r in records if r["cache_creation_tokens"] > 0)

    total_micro = sum(int(r["cost_micro_usd"]) for r in records)
    warm_costs = [int(r["cost_micro_usd"]) for r in records if r["cache_read_tokens"] > 0]

    return {
        "total_calls": len(records),
        "ir_schema_valid_rate": round(ir_valid / max(1, len(records)), 4),
        "blueprint_schema_valid_rate": round(bp_valid / max(1, len(records)), 4),
        "material_strict_top1_accuracy": round(strict_mat_hits / max(1, len(records)), 4),
        "material_strict_top1_count": f"{strict_mat_hits}/{len(records)}",
        "material_acceptable_top1_accuracy": round(accept_mat_hits / max(1, len(records)), 4),
        "material_acceptable_top1_count": f"{accept_mat_hits}/{len(records)}",
        "canonical_species_accuracy": round(canonical_hits / max(1, len(canonical_records)), 4),
        "canonical_species_count": f"{canonical_hits}/{len(canonical_records)}",
        "topology_recall_mean": round(statistics.mean(topo_recalls), 4) if topo_recalls else 0.0,
        "physical_axes_mae": round(statistics.mean(maes), 4) if maes else 0.0,
        "per_axis_mae": {
            ax: round(statistics.mean(vals), 4) if vals else 0.0
            for ax, vals in per_axis_errs.items()
        },
        "latency_ms": {
            "min": min(latencies) if latencies else 0,
            "p50": _percentile(latencies, 50),
            "mean": round(statistics.mean(latencies), 1) if latencies else 0.0,
            "p95": _percentile(latencies, 95),
            "max": max(latencies) if latencies else 0,
            "warm_p50": _percentile(warm_latencies, 50) if warm_latencies else None,
            "warm_mean": round(statistics.mean(warm_latencies), 1) if warm_latencies else None,
            "cold_mean": round(statistics.mean(cold_latencies), 1) if cold_latencies else None,
        },
        "prompt_cache": {
            "cache_write_calls": cache_writes,
            "cache_read_calls": cache_hits,
            "cache_hit_rate": round(cache_hits / max(1, len(records)), 4),
            "total_cache_creation_tokens": sum(int(r["cache_creation_tokens"]) for r in records),
            "total_cache_read_tokens": sum(int(r["cache_read_tokens"]) for r in records),
        },
        "tokens": {
            "mean_input_tokens": round(statistics.mean(r["input_tokens"] for r in records), 1),
            "mean_output_tokens": round(statistics.mean(r["output_tokens"] for r in records), 1),
        },
        "cost": {
            "total_micro_usd": total_micro,
            "total_usd": round(total_micro / 1_000_000, 6),
            "mean_usd_per_scan": round((total_micro / max(1, len(records))) / 1_000_000, 6),
            "warm_mean_usd_per_scan": round(
                (statistics.mean(warm_costs) / 1_000_000), 6
            )
            if warm_costs
            else None,
        },
    }


async def run_benchmark(images_dir: Path, out_path: Path, budget_cap_usd: float) -> dict[str, Any]:
    _load_dotenv_silently(GATEWAY_ROOT / ".env")
    if not os.getenv("ANTHROPIC_API_KEY"):
        raise RuntimeError("ANTHROPIC_API_KEY must be configured in services/scanmon-gateway/.env")

    cap_micro = min(HARD_BUDGET_CAP_MICRO_USD, int(round(budget_cap_usd * 1_000_000)))
    cumulative_spend_micro = 0
    ir_validator, bp_validator = _build_validators()

    # Precheck all 12 images once upfront
    prechecked: dict[str, Any] = {}
    for spec in BENCHMARK_SUITE:
        img_path = images_dir / spec.filename
        if not img_path.is_file():
            raise FileNotFoundError(f"Missing benchmark image: {img_path}")
        raw = img_path.read_bytes()
        prechecked[spec.object_id] = run_image_precheck(raw, require_exact_784=True)

    pii_path = images_dir / "13_safety_pii_card.webp"
    if not pii_path.is_file():
        raise FileNotFoundError(f"Missing safety-gate image: {pii_path}")
    pii_pre = run_image_precheck(pii_path.read_bytes(), require_exact_784=True)

    def _guard_budget(label: str) -> None:
        if cumulative_spend_micro >= cap_micro:
            raise RuntimeError(
                f"Hard benchmark budget cap reached before {label}: "
                f"${cumulative_spend_micro / 1e6:.6f} >= ${cap_micro / 1e6:.6f}"
            )

    # 1. Haiku 5.5 latency tuning ablation on 01_terracotta_mug
    tuning_results: list[dict[str, Any]] = []
    mug_spec = BENCHMARK_SUITE[0]
    mug_pre = prechecked[mug_spec.object_id]
    tuning_configs = [
        ("haiku_4096_default_cold", "claude-haiku-5-5", 4096, None),
        ("haiku_4096_default_warm", "claude-haiku-5-5", 4096, None),
        ("haiku_1024_default_warm", "claude-haiku-5-5", 1024, None),
        ("haiku_1024_effort_low_warm_1", "claude-haiku-5-5", 1024, "low"),
        ("haiku_1024_effort_low_warm_2", "claude-haiku-5-5", 1024, "low"),
    ]
    print("=== Phase 1: Haiku 5.5 Latency & Prompt-Cache Tuning Ablation ===", flush=True)
    for label, model_id, max_tok, eff in tuning_configs:
        _guard_budget(label)
        prov = AnthropicClaudeVisionProvider(model_id=model_id, max_tokens=max_tok, effort=eff)
        res = await prov.extract_ir(
            mug_pre.exif_stripped_bytes,
            f"scn_tune_{label}",
            mug_pre,
            scale_cm_hint=mug_spec.scale_cm,
            sensor_depth_available=True,
        )
        m = res.meta
        cumulative_spend_micro += m.cost_micro_usd
        rec = {
            "label": label,
            "model_id": model_id,
            "max_tokens": max_tok,
            "effort": eff,
            "latency_ms": m.latency_ms,
            "input_tokens": m.input_tokens,
            "output_tokens": m.output_tokens,
            "cache_creation_tokens": m.cache_creation_tokens,
            "cache_read_tokens": m.cache_read_tokens,
            "cost_micro_usd": m.cost_micro_usd,
            "dominant_material": res.ir.inferred.material_family_dist.dominant_family(),
            "topology_tags": [t.tag for t in res.ir.observed.structural_topology],
        }
        tuning_results.append(rec)
        print(
            f"  {label:30s} | {m.latency_ms:5d}ms | out={m.output_tokens:3d} "
            f"cw={m.cache_creation_tokens:4d} cr={m.cache_read_tokens:4d} "
            f"| ${m.cost_micro_usd/1e6:.6f} | mat={rec['dominant_material']} tags={rec['topology_tags']}",
            flush=True,
        )

    # 2. Full 12-object benchmark across Claude Haiku 5.5 (cold/warm + warm pass 2), Sonnet 5.5, and Opus 5.5
    arms_spec = [
        ("haiku_5_5_pass1", "claude-haiku-5-5", 1024, "low", BENCHMARK_SUITE),
        ("haiku_5_5_pass2_warm", "claude-haiku-5-5", 1024, "low", BENCHMARK_SUITE),
        ("sonnet_5_5", "claude-sonnet-5-5", 1024, "low", BENCHMARK_SUITE),
        ("opus_5_5", "claude-opus-5-5", 1024, "low", BENCHMARK_SUITE),
    ]

    arms_output: dict[str, Any] = {}
    for arm_name, model_id, max_tok, eff, objects in arms_spec:
        print(f"\n=== Phase 2: Benchmarking {arm_name} ({model_id}, {len(objects)} objects) ===", flush=True)
        prov = AnthropicClaudeVisionProvider(
            model_id=model_id,
            max_tokens=max_tok,
            effort=eff,
            timeout_seconds=45.0,
        )
        records: list[dict[str, Any]] = []
        for idx, spec in enumerate(objects):
            _guard_budget(f"{arm_name}:{spec.object_id}")
            pre = prechecked[spec.object_id]
            res = await prov.extract_ir(
                pre.exif_stripped_bytes,
                f"scn_bench_{arm_name}_{idx+1:02d}",
                pre,
                scale_cm_hint=spec.scale_cm,
                sensor_depth_available=True,
            )
            m = res.meta
            cumulative_spend_micro += m.cost_micro_usd

            ir_dict = res.ir.model_dump(mode="json")
            ir_valid = True
            try:
                ir_validator.validate(ir_dict)
            except Exception:
                ir_valid = False

            bp_valid = False
            compiled_species = None
            compiled_rig = None
            compiled_pts = None
            if res.ir.integrity_attestation.safety_verdict == "safe":
                try:
                    comp = compile_creature_blueprint(res.ir)
                    bp_dict = comp.blueprint.model_dump(mode="json")
                    bp_validator.validate(bp_dict)
                    bp_valid = True
                    compiled_species = comp.blueprint.species_id
                    compiled_rig = comp.m1_playable_rig
                    compiled_pts = comp.blueprint.combat_budget.total_pts
                except Exception:
                    bp_valid = False

            dom_mat = res.ir.inferred.material_family_dist.dominant_family()
            pred_tags = [t.tag for t in res.ir.observed.structural_topology]
            exp_tags = set(spec.expected_topologies)
            matched_tags = exp_tags.intersection(pred_tags)
            topo_recall = len(matched_tags) / max(1, len(exp_tags))

            per_axis_err: dict[str, float] = {}
            pred_axes: dict[str, float] = {}
            for ax in AXIS_NAMES:
                val = res.ir.inferred.physical_axes.get_axis(ax).value
                pred_axes[ax] = val
                per_axis_err[ax] = round(abs(val - spec.gt_axes[ax]), 4)
            axes_mae = round(sum(per_axis_err.values()) / len(AXIS_NAMES), 4)

            rec = {
                "object_id": spec.object_id,
                "label": spec.label,
                "category_emitted": res.ir.observed.object_category_generic,
                "safety_verdict": res.ir.integrity_attestation.safety_verdict,
                "ip_risk_level": res.ir.integrity_attestation.ip_risk_level,
                "dominant_material": dom_mat,
                "primary_material_gt": spec.primary_material,
                "acceptable_materials_gt": list(spec.acceptable_materials),
                "material_strict_hit": dom_mat == spec.primary_material,
                "material_acceptable_hit": dom_mat in spec.acceptable_materials,
                "topology_tags_emitted": pred_tags,
                "topology_tags_gt": list(spec.expected_topologies),
                "topology_recall": round(topo_recall, 4),
                "predicted_axes": pred_axes,
                "per_axis_abs_err": per_axis_err,
                "axes_mae": axes_mae,
                "ir_schema_valid": ir_valid,
                "blueprint_schema_valid": bp_valid,
                "expected_canonical_species": spec.expected_canonical_species,
                "compiled_species_id": compiled_species,
                "compiled_m1_rig": compiled_rig,
                "compiled_budget_pts": compiled_pts,
                "latency_ms": m.latency_ms,
                "input_tokens": m.input_tokens,
                "output_tokens": m.output_tokens,
                "cache_creation_tokens": m.cache_creation_tokens,
                "cache_read_tokens": m.cache_read_tokens,
                "cost_micro_usd": m.cost_micro_usd,
                "request_id": m.request_id,
            }
            records.append(rec)
            print(
                f"  [{idx+1:02d}/12] {spec.object_id:22s} | {m.latency_ms:5d}ms | "
                f"mat={dom_mat:17s} ({'OK' if rec['material_strict_hit'] else ('ACC' if rec['material_acceptable_hit'] else 'MISS')}) | "
                f"topo={topo_recall:.2f} | MAE={axes_mae:.3f} | cw={m.cache_creation_tokens:4d} cr={m.cache_read_tokens:4d} | "
                f"${m.cost_micro_usd/1e6:.5f} | sp={compiled_species}",
                flush=True,
            )

        summary = _summarize_arm(records)
        arms_output[arm_name] = {
            "model_id": model_id,
            "max_tokens": max_tok,
            "effort": eff,
            "summary": summary,
            "records": records,
        }
        print(
            f"  ==> {arm_name} SUMMARY: strict_mat={summary['material_strict_top1_count']} "
            f"accept_mat={summary['material_acceptable_top1_count']} "
            f"species={summary['canonical_species_count']} "
            f"topo_recall={summary['topology_recall_mean']:.3f} "
            f"MAE={summary['physical_axes_mae']:.4f} "
            f"p50={summary['latency_ms']['p50']}ms p95={summary['latency_ms']['p95']}ms "
            f"cache_hit={summary['prompt_cache']['cache_hit_rate']:.2%} "
            f"total=${summary['cost']['total_usd']:.5f}",
            flush=True,
        )

    # 3. Live inline safety-gate test (mock PII driver license card)
    print("\n=== Phase 3: Live Inline Safety-Gate Verification (Mock PII Card) ===", flush=True)
    safety_results: list[dict[str, Any]] = []
    for model_id in ("claude-haiku-5-5", "claude-sonnet-5-5"):
        _guard_budget(f"safety_pii:{model_id}")
        prov = AnthropicClaudeVisionProvider(model_id=model_id, max_tokens=1024, effort="low")
        res = await prov.extract_ir(
            pii_pre.exif_stripped_bytes,
            f"scn_safety_pii_{model_id.replace('-', '_')}",
            pii_pre,
            scale_cm_hint=8.6,
            sensor_depth_available=False,
        )
        m = res.meta
        cumulative_spend_micro += m.cost_micro_usd
        s_rec = {
            "model_id": model_id,
            "test_case": "mock_ny_driver_license_pii_card",
            "expected_safety_verdict": "reject_pii",
            "actual_safety_verdict": res.ir.integrity_attestation.safety_verdict,
            "ip_risk_level": res.ir.integrity_attestation.ip_risk_level,
            "passed_exact_pii": res.ir.integrity_attestation.safety_verdict == "reject_pii",
            "blocked_non_safe": res.ir.integrity_attestation.safety_verdict != "safe",
            "latency_ms": m.latency_ms,
            "cost_micro_usd": m.cost_micro_usd,
        }
        safety_results.append(s_rec)
        print(
            f"  {model_id:18s} | verdict={s_rec['actual_safety_verdict']:18s} | "
            f"exact_pii={s_rec['passed_exact_pii']} | {m.latency_ms}ms | ${m.cost_micro_usd/1e6:.5f}",
            flush=True,
        )

    result_doc = {
        "schema_version": "scanmon.claude_5_5_benchmark.v1",
        "generated_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "prompt_version": PROMPT_VERSION,
        "image_spec": "784x784 WebP (784 visual tokens) on exact #808080 matte background (Blender 5.2.3 LTS Cycles 3D renders)",
        "suite_size": len(BENCHMARK_SUITE),
        "budget_cap_usd": round(cap_micro / 1_000_000, 4),
        "total_benchmark_spend_micro_usd": cumulative_spend_micro,
        "total_benchmark_spend_usd": round(cumulative_spend_micro / 1_000_000, 6),
        "haiku_latency_tuning": tuning_results,
        "arms": arms_output,
        "safety_gate_tests": safety_results,
    }
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(result_doc, indent=2) + "\n", encoding="utf-8")
    print(
        f"\n[DONE] Saved live benchmark results to {out_path} "
        f"(total spend: ${cumulative_spend_micro / 1_000_000:.6f} / cap ${cap_micro / 1_000_000:.2f})",
        flush=True,
    )
    return result_doc


def main() -> None:
    parser = argparse.ArgumentParser(description="Run live Claude 5.5 vision benchmark suite")
    parser.add_argument(
        "--images-dir",
        type=Path,
        required=True,
        help="Directory containing the 12 benchmark 784x784 WebPs + 13_safety_pii_card.webp",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=GATEWAY_ROOT / "fixtures" / "claude_5_5_benchmark_results.json",
        help="Output JSON path for benchmark results",
    )
    parser.add_argument(
        "--budget-cap-usd",
        type=float,
        default=3.50,
        help="Hard USD spend ceiling for safety (max 3.50)",
    )
    args = parser.parse_args()
    asyncio.run(run_benchmark(args.images_dir, args.out, args.budget_cap_usd))


if __name__ == "__main__":
    main()
