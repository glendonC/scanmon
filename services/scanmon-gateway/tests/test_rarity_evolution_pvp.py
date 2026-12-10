"""Automated Tests: Vision-Driven Rarity Tiers, Real Power Scaling, Passive Traits,
First-Discovery Pioneer Independence, 3-Stage Evolution, PvP Normalized Bracket & Refactored APIs.
"""

from __future__ import annotations

from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from scanmon_gateway.api import join_web, rooms
from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.domain.compiler import compile_creature_blueprint
from scanmon_gateway.domain.models import RarityAssessment
from scanmon_gateway.domain.species_growth import (
    make_mock_shell_synthesizer,
    route_and_compile_species,
)
from scanmon_gateway.domain.taxonomy import (
    EVOLUTION_STAGES,
    RARITY_POWER_TIERS,
    apply_evolution_stage_to_blueprint,
    compute_evolution_xp_cost,
)
from scanmon_gateway.providers.opus_genesis import DeterministicMockOpusGenesisProvider
from scanmon_gateway.storage.growth_repo import GrowthRepository
from tests.conftest import make_species_ir


@pytest.mark.parametrize(
    "base_key,category,assessment_tuple,expected_tier,min_pts,max_pts,expects_passive",
    [
        ("kilnmug", "plain ceramic coffee mug", (14, 20, 22, 18), "common", 840, 930, False),
        ("plushdamper", "woven wool cushion", (16, 22, 20, 20), "common", 840, 930, False),
        ("voltcoil", "coiled copper induction spring", (44, 52, 48, 46), "uncommon", 940, 1060, False),
        ("chimebell", "vintage rangefinder camera", (66, 72, 64, 68), "rare", 1080, 1220, True),
        ("lumenfacet", "brass skeleton pocket watch", (80, 86, 80, 82), "epic", 1240, 1380, True),
        ("lumenfacet", "antique heirloom brass astrolabe", (96, 94, 92, 96), "mythic", 1400, 1560, True),
    ],
)
def test_vision_driven_rarity_tiers_power_ceilings_and_passives(
    base_key: str,
    category: str,
    assessment_tuple: tuple[int, int, int, int],
    expected_tier: str,
    min_pts: int,
    max_pts: int,
    expects_passive: bool,
) -> None:
    ir = make_species_ir(base_key)
    ir.observed.object_category_generic = category
    ir.inferred.rarity_assessment = RarityAssessment(
        real_world_scarcity=assessment_tuple[0],
        craftsmanship_complexity=assessment_tuple[1],
        material_preciousness=assessment_tuple[2],
        specimen_uniqueness=assessment_tuple[3],
        rationale=f"Test vision classification for {category}",
    )
    bp = compile_creature_blueprint(ir).blueprint
    assert bp.taxonomy.rarity_tier == expected_tier
    assert bp.combat_budget.rarity_tier == expected_tier
    assert min_pts <= bp.combat_budget.total_pts <= max_pts
    assert bp.taxonomy.rarity_breakdown is not None
    assert bp.taxonomy.rarity_breakdown.real_world_scarcity >= 0

    if expects_passive:
        assert bp.combat_budget.rarity_passive_id is not None
        assert bp.combat_budget.rarity_passive_label is not None
        assert bp.combat_budget.rarity_passive_desc is not None
    else:
        assert bp.combat_budget.rarity_passive_id is None

    if expected_tier == "mythic":
        assert bp.shader_uniforms.iridescence_weight >= 0.78


async def test_first_discovery_pioneer_badge_is_independent_of_object_rarity(tmp_path: Path) -> None:
    """A never-before-seen plastic ladle gets ★ First Discovery (Pioneer), NOT fake Mythic power!"""
    repo = GrowthRepository(tmp_path / "pioneer_common.db")
    mock_opus = DeterministicMockOpusGenesisProvider()
    mock_shell = make_mock_shell_synthesizer(tmp_path / "shells")

    ir = make_species_ir("kilnmug", scan_id="scn_plastic_ladle_001")
    ir.observed.object_category_generic = "molded plastic soup ladle"
    ir.inferred.rarity_assessment = RarityAssessment(
        real_world_scarcity=12,
        craftsmanship_complexity=16,
        material_preciousness=14,
        specimen_uniqueness=18,
        rationale="Everyday mass-produced kitchen plastic ladle.",
    )

    res = await route_and_compile_species(
        ir=ir,
        player_id="ply_pioneer_1",
        repo=repo,
        genesis_provider=mock_opus,
        shell_synthesizer=mock_shell,
        shells_out_dir=tmp_path / "shells",
    )
    assert res.branch == "FIRST_DISCOVERY_GENESIS"
    assert res.blueprint.taxonomy.is_first_discovery is True
    assert res.blueprint.taxonomy.rarity_tier == "common"
    assert 840 <= res.blueprint.combat_budget.total_pts <= 930
    assert res.blueprint.combat_budget.xp_curve_mult == pytest.approx(0.75)


def test_three_stage_evolution_growth_and_fast_common_curve() -> None:
    """Stage I (1.00x) -> Stage II (+12%) -> Stage III (+24%); Ascended Common rivals unevolved Rare."""
    ir_common = make_species_ir("kilnmug", scan_id="scn_evo_common_01")
    ir_common.observed.object_category_generic = "plain ceramic coffee mug"
    bp_s1 = compile_creature_blueprint(ir_common).blueprint
    assert bp_s1.taxonomy.rarity_tier == "common"
    assert bp_s1.taxonomy.evolution_stage == 1
    assert compute_evolution_xp_cost(2, "common") < compute_evolution_xp_cost(2, "rare")
    assert compute_evolution_xp_cost(3, "common") < compute_evolution_xp_cost(3, "mythic")

    bp_s2 = apply_evolution_stage_to_blueprint(bp_s1, 2)
    bp_s3 = apply_evolution_stage_to_blueprint(bp_s1, 3)

    assert bp_s2.taxonomy.evolution_stage == 2
    assert bp_s2.combat_budget.evolution_stat_mult == pytest.approx(EVOLUTION_STAGES[2].stat_mult)
    assert bp_s2.combat_budget.stats.total_sum() > bp_s1.combat_budget.stats.total_sum()

    assert bp_s3.taxonomy.evolution_stage == 3
    assert bp_s3.combat_budget.evolution_stat_mult == pytest.approx(1.24)
    ratio = bp_s3.combat_budget.stats.total_sum() / float(bp_s1.combat_budget.stats.total_sum())
    assert 1.22 <= ratio <= 1.26

    # Ascended Common stat sum (~372) cleanly exceeds Stage I Uncommon (350)!
    assert bp_s3.combat_budget.stats.total_sum() >= 368


def test_room_pvp_authentic_power_vs_normalized_bracket_toggle(tmp_path: Path) -> None:
    """Open Room PvP uses authentic Rarity+Evolution power; normalized_bracket=True equalizes flat."""
    settings = GatewaySettings(
        vision_provider="fixture",
        db_path=tmp_path / "pvp_norm.sqlite3",
        blob_dir=tmp_path / "blobs",
        daily_budget_usd=5.0,
        allow_lan=False,
    )
    app = create_app(settings=settings)

    ir_common = make_species_ir("kilnmug", scan_id="scn_pvp_common_01")
    ir_common.observed.object_category_generic = "plain ceramic coffee mug"
    bp_common = compile_creature_blueprint(ir_common).blueprint.model_dump(mode="json")

    ir_mythic = make_species_ir("lumenfacet", scan_id="scn_pvp_mythic_01")
    ir_mythic.observed.object_category_generic = "antique heirloom brass astrolabe"
    ir_mythic.inferred.rarity_assessment = RarityAssessment(
        real_world_scarcity=96,
        craftsmanship_complexity=95,
        material_preciousness=94,
        specimen_uniqueness=96,
        rationale="Museum heirloom celestial astrolabe.",
    )
    bp_mythic_s3 = apply_evolution_stage_to_blueprint(
        compile_creature_blueprint(ir_mythic).blueprint, 3
    ).model_dump(mode="json")

    def _drain(ws, msg_type: str) -> dict:
        for _ in range(12):
            m = ws.receive_json()
            if m.get("type") == msg_type:
                return m
        raise AssertionError(f"Missing {msg_type}")

    with TestClient(app) as client:
        with (
            client.websocket_connect("/v1/rooms/BRK1/ws?player_id=p_common&player_name=MUG") as ws_c,
            client.websocket_connect("/v1/rooms/BRK1/ws?player_id=p_mythic&player_name=ASTRO") as ws_m,
        ):
            assert ws_c.receive_json()["type"] == "room_snapshot"
            assert ws_m.receive_json()["type"] == "room_snapshot"
            ws_c.send_json({"type": "blueprint_update", "blueprint": bp_common})
            ws_m.send_json({"type": "blueprint_update", "blueprint": bp_mythic_s3})

            # 1. Default Open Play (normalized_bracket=False): Authentic Mythic Stage III HP >> Common Stage I HP!
            ws_c.send_json({"type": "pvp_challenge_send", "target_player_id": "p_mythic", "normalized_bracket": False})
            ch1 = _drain(ws_m, "pvp_challenge_received")
            assert ch1["normalized_bracket"] is False
            ws_m.send_json({"type": "pvp_challenge_respond", "challenge_id": ch1["challenge_id"], "accept": True})
            m_auth = _drain(ws_c, "pvp_match_started")["match"]
            assert m_auth["normalized_bracket"] is False
            assert m_auth["fighter_b"]["rarity_tier"] == "mythic"
            assert m_auth["fighter_b"]["evolution_stage"] == 3
            assert m_auth["fighter_b"]["hp_max"] > m_auth["fighter_a"]["hp_max"] + 40
            # End match cleanly via forfeit
            ws_c.send_json({"type": "pvp_forfeit", "match_id": m_auth["match_id"]})
            _drain(ws_m, "pvp_match_ended")

            # 2. Flat Tournament Play (normalized_bracket=True): HP normalized strictly within flat 90..150 bracket!
            ws_c.send_json({"type": "pvp_challenge_send", "target_player_id": "p_mythic", "normalized_bracket": True})
            ch2 = _drain(ws_m, "pvp_challenge_received")
            assert ch2["normalized_bracket"] is True
            ws_m.send_json({"type": "pvp_challenge_respond", "challenge_id": ch2["challenge_id"], "accept": True})
            m_norm = _drain(ws_c, "pvp_match_started")["match"]
            assert m_norm["normalized_bracket"] is True
            assert 90 <= m_norm["fighter_a"]["hp_max"] <= 150
            assert 90 <= m_norm["fighter_b"]["hp_max"] <= 150
            # Common Mug has higher coherence ratio than Mythic Prism when normalized flat!
            assert m_norm["fighter_a"]["hp_max"] >= m_norm["fighter_b"]["hp_max"]


def test_refactored_join_web_and_rooms_architecture_slimming() -> None:
    """Verify backend god-file refactors keep slim modules & 100% public API re-exports."""
    join_web_path = Path(join_web.__file__)
    join_lines = len(join_web_path.read_text(encoding="utf-8").splitlines())
    assert join_lines <= 260, f"join_web.py should be <= 260 lines, got {join_lines}"

    static_dir = join_web_path.resolve().parent.parent / "static" / "companion"
    for fname in ("index.html", "companion.css", "companion.js", "art_data.json"):
        assert (static_dir / fname).is_file(), f"Missing extracted companion asset: {fname}"

    rooms_dir = Path(rooms.__file__).resolve().parent
    for mod in ("rooms_models.py", "rooms_boss.py", "rooms_pvp.py", "rooms.py"):
        assert (rooms_dir / mod).is_file(), f"Missing split rooms module: {mod}"
    assert hasattr(rooms, "RoomManager")
    assert hasattr(rooms, "create_rooms_router")
    assert hasattr(rooms, "SharedRoom")
    assert hasattr(rooms, "PvPMatchState")
    assert hasattr(rooms, "SharedBossState")
    assert len(RARITY_POWER_TIERS) == 5
