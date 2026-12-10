"""Ability DAG structural validation, deterministic cost, and all 4 Hard Counterplay Laws."""

from __future__ import annotations

import pytest
from pydantic import ValidationError

from scanmon_gateway.domain.ability_validator import (
    POST_CC_IMMUNITY_TICKS,
    can_apply_hard_cc,
    compute_ability_cost_pts,
    compute_next_cc_immune_until,
    validate_ability_dag,
)
from scanmon_gateway.domain.models import (
    AbilityBudgetAudit,
    AbilityDAG,
    AbilityEnvelope,
    AbilityGraph,
    AbilityNode,
    AbilityTargeting,
    AbilityTelegraph,
    AbilityTimingTicks,
)


def _make_ability(
    *,
    nodes: list[AbilityNode],
    root_nodes: list[str] | None = None,
    windup: int = 12,
    active: int = 8,
    recovery: int = 14,
    cooldown: int = 120,
    min_telegraph: int = 10,
    bypass_channels: list[str] | None = None,
) -> AbilityDAG:
    return AbilityDAG(
        ability_id="abl_test_sample_move",
        slot="core_1",
        display_name="Test Move",
        channel_tags=["Kinetic"],
        envelope=AbilityEnvelope(
            targeting=AbilityTargeting(mode="melee_arc", range_mm=3000, radius_mm=1500, arc_deg=120),
            timing_ticks=AbilityTimingTicks(
                windup=windup, active=active, recovery=recovery, cooldown=cooldown
            ),
            telegraph=AbilityTelegraph(
                visual_cue="flash", audio_cue="bang", min_telegraph_ticks=min_telegraph
            ),
            stamina_cost=20,
            bypass_channels=bypass_channels or [],  # type: ignore[arg-type]
        ),
        dag=AbilityGraph(
            root_nodes=root_nodes if root_nodes is not None else [nodes[0].id],
            nodes=nodes,
        ),
        budget_audit=AbilityBudgetAudit(
            computed_cost_pts=50, validator_version="pending", status="APPROVED", violations=[]
        ),
    )


def test_rejects_cyclic_dag():
    n1 = AbilityNode(
        id="n1", parent_id="n2", primitive="Impulse", channel="Kinetic", magnitude_milli=2000, duration_ticks=8
    )
    n2 = AbilityNode(
        id="n2", parent_id="n1", primitive="Impulse", channel="Kinetic", magnitude_milli=2000, duration_ticks=8
    )
    abl = _make_ability(nodes=[n1, n2], root_nodes=["n1"])
    audit = validate_ability_dag(abl)
    assert audit.status == "REJECTED"
    assert any("CYCLE" in v or "ROOT_HAS_PARENT" in v for v in audit.violations)


def test_rejects_string_expression_dsl_in_trigger_condition():
    with pytest.raises(ValidationError):
        AbilityNode(
            id="n1",
            primitive="Impulse",
            channel="Kinetic",
            magnitude_milli=2000,
            duration_ticks=8,
            trigger_condition="target.hp < 0.5 and target.wet",  # type: ignore[arg-type]
        )


def test_law1_reactability_rejects_fast_heavy_or_cc_or_high_displacement():
    # Heavy damage >= 4000 with windup 12 (<20) and telegraph 10 (<18)
    heavy = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="Impulse", channel="Kinetic", magnitude_milli=4500, duration_ticks=8
            )
        ],
        windup=12,
        min_telegraph=10,
    )
    audit = validate_ability_dag(heavy)
    assert audit.status == "REJECTED"
    assert any("LAW1_REACTABILITY_WINDUP" in v for v in audit.violations)
    assert any("LAW1_REACTABILITY_TELEGRAPH" in v for v in audit.violations)

    # High displacement > 4000mm with windup 18 (<20)
    disp = _make_ability(
        nodes=[
            AbilityNode(
                id="n1",
                primitive="Impulse",
                channel="Kinetic",
                magnitude_milli=2000,
                displacement_mm=5000,
                duration_ticks=8,
            )
        ],
        windup=18,
        min_telegraph=16,
    )
    audit_disp = validate_ability_dag(disp)
    assert audit_disp.status == "REJECTED"
    assert any("LAW1_REACTABILITY" in v for v in audit_disp.violations)

    # Valid telegraphed heavy move passes Law 1
    valid_heavy = _make_ability(
        nodes=[
            AbilityNode(
                id="n1",
                primitive="Impulse",
                channel="Kinetic",
                magnitude_milli=4500,
                displacement_mm=5000,
                duration_ticks=8,
            )
        ],
        windup=22,
        min_telegraph=18,
    )
    assert validate_ability_dag(valid_heavy).status == "APPROVED"


def test_law2_punish_window_for_dashmod_and_barrier():
    # DashMod with recovery=8 (<12) and no bypass_channels -> REJECTED
    bad_dash = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="DashMod", channel="Kinetic", magnitude_milli=1500, duration_ticks=8
            )
        ],
        recovery=8,
        bypass_channels=[],
    )
    audit = validate_ability_dag(bad_dash)
    assert audit.status == "REJECTED"
    assert any("LAW2_PUNISH_WINDOW" in v for v in audit.violations)

    # DashMod with recovery=14 -> APPROVED
    good_dash = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="DashMod", channel="Kinetic", magnitude_milli=1500, duration_ticks=8
            )
        ],
        recovery=14,
        bypass_channels=[],
    )
    assert validate_ability_dag(good_dash).status == "APPROVED"

    # DashMod with low recovery=8 BUT explicit bypass_channel -> APPROVED
    bypass_dash = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="DashMod", channel="Kinetic", magnitude_milli=1500, duration_ticks=8
            )
        ],
        recovery=8,
        bypass_channels=["Acoustic"],
    )
    assert validate_ability_dag(bypass_dash).status == "APPROVED"


def test_law3_no_unconditional_immunity():
    # Barrier with NO bypass_channels -> REJECTED even with high recovery
    omni_barrier = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="Barrier", channel="Kinetic", magnitude_milli=2500, duration_ticks=60
            )
        ],
        recovery=20,
        cooldown=180,
        bypass_channels=[],
    )
    audit = validate_ability_dag(omni_barrier)
    assert audit.status == "REJECTED"
    assert any("LAW3_NO_UNCONDITIONAL_IMMUNITY" in v for v in audit.violations)

    # Absorb with permanent uptime (duration 170 on cooldown 180 leaves <30t gap) -> REJECTED
    perma_absorb = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="Absorb", channel="Electric", magnitude_milli=2000, duration_ticks=170
            )
        ],
        recovery=16,
        cooldown=180,
        bypass_channels=["Kinetic"],
    )
    audit_up = validate_ability_dag(perma_absorb)
    assert audit_up.status == "REJECTED"
    assert any("LAW3_NO_UNCONDITIONAL_IMMUNITY_UPTIME" in v for v in audit_up.violations)

    # Fair Barrier with bypass_channels and 120t downtime gap -> APPROVED
    fair_barrier = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="Barrier", channel="Kinetic", magnitude_milli=2500, duration_ticks=60
            )
        ],
        recovery=16,
        cooldown=180,
        bypass_channels=["Acoustic", "Thermal"],
    )
    assert validate_ability_dag(fair_barrier).status == "APPROVED"


def test_law4_anti_stunlock_and_runtime_immunity_window():
    # Cooldown too short to respect 90t post-CC immunity (duration 60 + 90 = 150 > cooldown 120)
    stunlock = _make_ability(
        nodes=[
            AbilityNode(
                id="n1",
                primitive="FieldZone",
                channel="Acoustic",
                magnitude_milli=2200,
                duration_ticks=60,
                applies_hard_cc=True,
            )
        ],
        windup=22,
        min_telegraph=18,
        cooldown=120,
    )
    audit = validate_ability_dag(stunlock)
    assert audit.status == "REJECTED"
    assert any("LAW4_ANTI_STUNLOCK_COOLDOWN" in v for v in audit.violations)

    # Two hard CC nodes in one ability -> REJECTED
    double_cc = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="Impulse", channel="Acoustic", magnitude_milli=1500, duration_ticks=30, applies_hard_cc=True
            ),
            AbilityNode(
                id="n2", parent_id="n1", primitive="Impulse", channel="Acoustic", magnitude_milli=1500, duration_ticks=30, applies_hard_cc=True
            ),
        ],
        root_nodes=["n1"],
        windup=24,
        min_telegraph=20,
        cooldown=240,
    )
    audit2 = validate_ability_dag(double_cc)
    assert audit2.status == "REJECTED"
    assert any("LAW4_ANTI_STUNLOCK_MULTI_CC" in v for v in audit2.violations)

    # Runtime anti-stunlock window check
    immune_until = compute_next_cc_immune_until(current_tick=100, cc_duration_ticks=45)
    assert immune_until == 100 + 45 + POST_CC_IMMUNITY_TICKS
    assert can_apply_hard_cc(234, immune_until) is False
    assert can_apply_hard_cc(235, immune_until) is True


def test_deterministic_integer_cost_function():
    abl = _make_ability(
        nodes=[
            AbilityNode(
                id="n1", primitive="Impulse", channel="Kinetic", magnitude_milli=2500, duration_ticks=10
            )
        ]
    )
    c1 = compute_ability_cost_pts(abl)
    c2 = compute_ability_cost_pts(abl)
    assert isinstance(c1, int)
    assert c1 == c2
    assert 1 <= c1 <= 300
