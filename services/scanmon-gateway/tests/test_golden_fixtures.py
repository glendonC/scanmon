"""Verify exported golden fixtures consumed by Godot against frozen schemas & Tier A parity."""

from __future__ import annotations

import json

from scanmon_gateway.config import GATEWAY_ROOT
from scanmon_gateway.domain.models import CreatureBlueprint
from scanmon_gateway.domain.reaction_graph import PropNode, ReactionStimulus, resolve_reaction_tick

FIXTURES_DIR = GATEWAY_ROOT / "fixtures"


def test_golden_blueprints_fixture_valid_and_m1_rig_ready(
    blueprint_schema_validator,
    ability_schema_validator,
):
    path = FIXTURES_DIR / "golden_blueprints.json"
    assert path.is_file(), f"Missing golden fixture: {path}"
    doc = json.loads(path.read_text(encoding="utf-8"))

    assert doc["schema_version"] == "scanmon.golden_blueprints.v1"
    blueprints = doc["blueprints"]
    assert len(blueprints) == 4

    names = [bp["display_name"] for bp in blueprints]
    assert names == ["Kilnmug", "Voltcoil", "Plushdamper", "Lumenfacet"]

    rigs = {bp["display_name"]: bp["taxonomy"]["rig_archetype"] for bp in blueprints}
    assert rigs == {
        "Kilnmug": "biped_hopper",
        "Voltcoil": "quadruped",
        "Plushdamper": "quadruped",
        "Lumenfacet": "floating_construct",
    }

    for bp in blueprints:
        blueprint_schema_validator.validate(bp)
        assert "element_primary" not in json.dumps(bp)
        parsed = CreatureBlueprint.model_validate(bp)
        assert 840 <= parsed.combat_budget.total_pts <= 1560
        for abl in bp["abilities"]:
            ability_schema_validator.validate(abl)
            assert abl["budget_audit"]["status"] == "APPROVED"


def test_golden_reaction_vectors_fixture_bit_for_bit_replay():
    path = FIXTURES_DIR / "golden_reaction_vectors.json"
    assert path.is_file(), f"Missing golden reaction fixture: {path}"
    doc = json.loads(path.read_text(encoding="utf-8"))

    assert doc["schema_version"] == "scanmon.golden_reaction_vectors.v1"
    vectors = doc["vectors"]
    assert len(vectors) == 10

    seen_channels: set[str] = set()
    seen_bits = 0

    for vec in vectors:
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
        for p in props:
            seen_bits |= p.material_mask
        stims = [
            ReactionStimulus(
                target_prop_id=s["target_prop_id"],
                channel=s["channel"],
                magnitude_milli=s["magnitude_milli"],
                hop=s["hop"],
            )
            for s in inp["stimuli"]
        ]
        for s in stims:
            seen_channels.add(s.channel)

        actual = resolve_reaction_tick(props, stims, current_tick=inp["tick"]).to_dict()
        assert actual == vec["expected"], f"Reaction vector mismatch: {vec['vector_id']}"

    # All 6 physical channels and all 9 material tag bits (0b1_1111_1111 = 511) covered!
    assert seen_channels == {"Kinetic", "Electric", "Thermal", "Acoustic", "Optical", "Fluid"}
    assert seen_bits == 511
