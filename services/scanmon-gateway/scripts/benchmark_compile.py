"""Benchmark compilation latency & verify golden fixtures against frozen /schemas/*.v1.json."""

from __future__ import annotations

import json
import statistics
import time

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

from scanmon_gateway.config import GATEWAY_ROOT, SCHEMAS_DIR
from scanmon_gateway.domain.compiler import compile_creature_blueprint
from scanmon_gateway.domain.reaction_graph import PropNode, ReactionStimulus, resolve_reaction_tick

import sys
sys.path.insert(0, str(GATEWAY_ROOT / "scripts"))
from export_golden_fixtures import build_golden_irs


def _registry() -> Registry:
    resources = []
    for f in sorted(SCHEMAS_DIR.glob("*.json")):
        doc = json.loads(f.read_text(encoding="utf-8"))
        res = Resource.from_contents(doc)
        if "$id" in doc:
            resources.append((doc["$id"], res))
        resources.append((f.name, res))
    return Registry().with_resources(resources)


def main() -> None:
    registry = _registry()
    bp_schema = json.loads((SCHEMAS_DIR / "creature_blueprint.v1.json").read_text(encoding="utf-8"))
    abl_schema = json.loads((SCHEMAS_DIR / "ability_dag.v1.json").read_text(encoding="utf-8"))
    bp_validator = Draft202012Validator(bp_schema, registry=registry)
    abl_validator = Draft202012Validator(abl_schema, registry=registry)

    # 1. Validate exported golden_blueprints.json
    gb_path = GATEWAY_ROOT / "fixtures" / "golden_blueprints.json"
    gb_doc = json.loads(gb_path.read_text(encoding="utf-8"))
    assert len(gb_doc["blueprints"]) == 3
    for bp in gb_doc["blueprints"]:
        bp_validator.validate(bp)
        for abl in bp["abilities"]:
            abl_validator.validate(abl)
    print(f"[OK] Validated {len(gb_doc['blueprints'])} golden blueprints & 12 abilities against frozen schemas")

    # 2. Validate exported golden_reaction_vectors.json replay bit-for-bit
    rx_path = GATEWAY_ROOT / "fixtures" / "golden_reaction_vectors.json"
    rx_doc = json.loads(rx_path.read_text(encoding="utf-8"))
    assert len(rx_doc["vectors"]) == 10
    for vec in rx_doc["vectors"]:
        inp = vec["input"]
        props = [
            PropNode(
                id=p["id"],
                pos_mm=(p["pos_mm"][0], p["pos_mm"][1]),
                radius_mm=p["radius_mm"],
                material_mask=p["material_mask"],
                state=p["state"],
                last_reacted_tick=p["last_reacted_tick"],
                state_ttl_ticks=p["state_ttl_ticks"],
            )
            for p in inp["props"]
        ]
        stims = [
            ReactionStimulus(
                target_prop_id=s["target_prop_id"],
                channel=s["channel"],
                magnitude_milli=s["magnitude_milli"],
                hop=s["hop"],
            )
            for s in inp["stimuli"]
        ]
        actual = resolve_reaction_tick(props, stims, current_tick=inp["tick"]).to_dict()
        assert actual == vec["expected"], f"Mismatch on {vec['vector_id']}"
    print(f"[OK] Verified all {len(rx_doc['vectors'])} golden reaction vectors bit-for-bit")

    # 3. Compilation Latency Benchmark (300 runs across the 3 golden IRs)
    golden_irs = build_golden_irs()
    # Warm-up
    for spec_id, ir in golden_irs:
        compile_creature_blueprint(ir, specimen_id=spec_id)

    compile_ms: list[float] = []
    for i in range(300):
        spec_id, ir = golden_irs[i % len(golden_irs)]
        t0 = time.perf_counter()
        compile_creature_blueprint(ir, specimen_id=f"{spec_id}_{i}")
        compile_ms.append((time.perf_counter() - t0) * 1000.0)

    compile_ms.sort()
    p50 = statistics.median(compile_ms)
    p95 = compile_ms[int(0.95 * len(compile_ms))]
    p99 = compile_ms[int(0.99 * len(compile_ms))]
    mean = statistics.mean(compile_ms)
    print(
        f"[BENCH] compile_creature_blueprint (n=300): mean={mean:.3f}ms p50={p50:.3f}ms p95={p95:.3f}ms p99={p99:.3f}ms"
    )

    # 4. Reaction Graph Tick Latency Benchmark (1000 runs on worst-case 10-prop cluster)
    cluster_vec = rx_doc["vectors"][3]
    cluster_props = [
        PropNode(
            id=p["id"],
            pos_mm=(p["pos_mm"][0], p["pos_mm"][1]),
            radius_mm=p["radius_mm"],
            material_mask=p["material_mask"],
        )
        for p in cluster_vec["input"]["props"]
    ]
    cluster_stim = [ReactionStimulus("post_00", "Electric", 3500, hop=0)]
    rx_us: list[float] = []
    for i in range(1000):
        t0 = time.perf_counter()
        resolve_reaction_tick(cluster_props, cluster_stim, current_tick=100 + i)
        rx_us.append((time.perf_counter() - t0) * 1_000_000.0)
    rx_us.sort()
    print(
        f"[BENCH] resolve_reaction_tick 10-prop cluster (n=1000): "
        f"mean={statistics.mean(rx_us):.1f}us p50={statistics.median(rx_us):.1f}us p99={rx_us[990]:.1f}us"
    )


if __name__ == "__main__":
    main()
