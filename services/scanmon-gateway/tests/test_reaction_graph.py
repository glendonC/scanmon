"""Tier A Integer-Deterministic 6-Channel x 9-Material-Tag Reaction Graph tests."""

from __future__ import annotations

from scanmon_gateway.domain.reaction_graph import (
    MAT_BRITTLE,
    MAT_CLIMBABLE_LAUNCH,
    MAT_CONDUCTIVE_WET,
    MAT_ELASTIC_TENSION,
    MAT_FERROUS,
    MAT_MOVABLE_PROP,
    MAT_PRESSURIZED_WATER,
    MAT_RESONANT,
    MAT_THERMAL_IGNITABLE,
    MAX_CHAIN_HOPS,
    MAX_PROP_EVALS_PER_TICK,
    PROP_REENTRY_COOLDOWN_TICKS,
    PropNode,
    ReactionStimulus,
    resolve_reaction_tick,
    step_prop_ttls,
)


def test_hydrant_rupture_spawns_wet_puddle_then_electric_chains_to_ferrous_lamp():
    # Step 1: Kinetic strike on NYC hydrant -> spawns MAT_CONDUCTIVE_WET puddle
    props = [
        PropNode("hydrant_1", (0, 0), 400, MAT_FERROUS | MAT_PRESSURIZED_WATER),
        PropNode("lamp_1", (4800, 0), 400, MAT_FERROUS),
    ]
    res1 = resolve_reaction_tick(
        props, [ReactionStimulus("hydrant_1", "Kinetic", 2500, hop=0)], current_tick=100
    )
    assert any(e.reaction_kind == "HYDRANT_RUPTURE" for e in res1.events)
    assert len(res1.spawned_props) == 1
    puddle = res1.spawned_props[0]
    assert puddle.id == "hydrant_1_puddle"
    assert (puddle.material_mask & MAT_CONDUCTIVE_WET) != 0

    # Step 2: Electric hit on spawned puddle at tick 110 -> chains across puddle to ferrous lamp!
    res2 = resolve_reaction_tick(
        res1.props_after,
        [ReactionStimulus("hydrant_1_puddle", "Electric", 3000, hop=0)],
        current_tick=110,
    )
    event_props = [(e.prop_id, e.hop, e.reaction_kind, e.new_state) for e in res2.events]
    assert ("hydrant_1_puddle", 0, "ELECTRIC_ARC_CHAIN", "CHARGED") in event_props
    assert ("lamp_1", 1, "ELECTRIC_ARC_CHAIN", "CHARGED") in event_props


def test_hard_max_3_chain_hops_cap():
    # 6 lamps spaced 4000mm apart (each reaches next via 4500mm electric chain radius)
    props = [PropNode(f"lamp_{i}", (i * 4000, 0), 300, MAT_FERROUS) for i in range(6)]
    res = resolve_reaction_tick(
        props, [ReactionStimulus("lamp_0", "Electric", 3600, hop=0)], current_tick=200
    )
    assert res.max_hop_reached == MAX_CHAIN_HOPS == 3
    charged_ids = {e.prop_id for e in res.events}
    assert charged_ids == {"lamp_0", "lamp_1", "lamp_2", "lamp_3"}
    assert "lamp_4" not in charged_ids
    assert "lamp_5" not in charged_ids
    assert res.skipped_hop_cap_count >= 1


def test_max_8_prop_evaluations_per_tick_cap():
    props = [PropNode(f"post_{i:02d}", (i * 400, 0), 300, MAT_FERROUS) for i in range(12)]
    res = resolve_reaction_tick(
        props, [ReactionStimulus("post_00", "Electric", 3500, hop=0)], current_tick=300
    )
    assert res.evaluations_used == MAX_PROP_EVALS_PER_TICK == 8
    assert len(res.events) == 8
    assert res.skipped_eval_cap_count >= 1


def test_per_prop_reentry_cooldown_30_ticks():
    props = [PropNode("lamp_cd", (0, 0), 400, MAT_FERROUS)]
    res1 = resolve_reaction_tick(
        props, [ReactionStimulus("lamp_cd", "Electric", 2600, hop=0)], current_tick=500
    )
    assert len(res1.events) == 1

    # Re-hit after 15 ticks (<30 ticks = 0.5s) -> skipped by cooldown!
    res2 = resolve_reaction_tick(
        res1.props_after,
        [ReactionStimulus("lamp_cd", "Electric", 2600, hop=0)],
        current_tick=500 + PROP_REENTRY_COOLDOWN_TICKS - 15,
    )
    assert len(res2.events) == 0
    assert res2.skipped_cooldown_count == 1

    # Re-hit at exactly +30 ticks -> succeeds!
    res3 = resolve_reaction_tick(
        res1.props_after,
        [ReactionStimulus("lamp_cd", "Electric", 2600, hop=0)],
        current_tick=500 + PROP_REENTRY_COOLDOWN_TICKS,
    )
    assert len(res3.events) == 1
    assert res3.skipped_cooldown_count == 0


def test_thermal_steam_quench_and_fluid_thermal_shock_shatter():
    # Thermal on wet puddle -> STEAM_QUENCH
    puddle = PropNode("puddle_q", (0, 0), 3500, MAT_CONDUCTIVE_WET)
    res_q = resolve_reaction_tick(
        [puddle], [ReactionStimulus("puddle_q", "Thermal", 2800, hop=0)], current_tick=600
    )
    assert res_q.events[0].reaction_kind == "STEAM_QUENCH"
    assert res_q.props_after[0].material_mask == 0

    # Fluid on HEATED brittle planter -> THERMAL_SHOCK_SHATTER
    hot_planter = PropNode("planter_h", (0, 0), 600, MAT_BRITTLE, state="HEATED", state_ttl_ticks=200)
    res_s = resolve_reaction_tick(
        [hot_planter], [ReactionStimulus("planter_h", "Fluid", 2000, hop=0)], current_tick=650
    )
    assert res_s.events[0].reaction_kind == "THERMAL_SHOCK_SHATTER"
    assert res_s.events[0].new_state == "SHATTERED"


def test_optical_reflection_and_focused_heating():
    props = [
        PropNode("prism_window", (0, 0), 500, MAT_BRITTLE),
        PropNode("tree_dry", (4000, 0), 800, MAT_THERMAL_IGNITABLE),
    ]
    res = resolve_reaction_tick(
        props, [ReactionStimulus("prism_window", "Optical", 2500, hop=0)], current_tick=700
    )
    kinds = [(e.prop_id, e.reaction_kind, e.new_state) for e in res.events]
    assert ("prism_window", "OPTICAL_REFLECT", "NORMAL") in kinds
    assert ("tree_dry", "OPTICAL_HEAT_IGNITE", "HEATED") in kinds


def test_acoustic_resonance_dampening_movable_and_ttl_auto_heal():
    props = [
        PropNode("bell_01", (0, 0), 500, MAT_RESONANT),
        PropNode("awning_01", (8000, 0), 800, MAT_ELASTIC_TENSION),
        PropNode("crate_01", (16000, 0), 600, MAT_MOVABLE_PROP),
        PropNode("rail_01", (24000, 0), 600, MAT_CLIMBABLE_LAUNCH),
    ]
    res = resolve_reaction_tick(
        props,
        [
            ReactionStimulus("bell_01", "Acoustic", 2200, hop=0),
            ReactionStimulus("awning_01", "Acoustic", 2200, hop=0),
            ReactionStimulus("crate_01", "Kinetic", 2000, hop=0),
            ReactionStimulus("rail_01", "Kinetic", 2000, hop=0),
        ],
        current_tick=800,
    )
    by_prop = {e.prop_id: e.reaction_kind for e in res.events}
    assert by_prop["bell_01"] == "ACOUSTIC_RESONATE"
    assert by_prop["awning_01"] == "ACOUSTIC_DAMPENED"
    assert by_prop["crate_01"] == "PROP_DISPLACED"
    assert by_prop["rail_01"] == "LAUNCH_IMPULSE"

    # TTL auto-healing back to NORMAL
    heated = [PropNode("tree_01", (0, 0), 500, MAT_THERMAL_IGNITABLE, state="HEATED", state_ttl_ticks=60)]
    mid = step_prop_ttls(heated, 30)
    assert mid[0].state == "HEATED" and mid[0].state_ttl_ticks == 30
    healed = step_prop_ttls(mid, 30)
    assert healed[0].state == "NORMAL" and healed[0].state_ttl_ticks == 0


def test_puddle_ttl_decays_and_evaporates_after_600_ticks():
    """P1-6: Spawned puddles (state='NORMAL', ttl=600, mask=MAT_CONDUCTIVE_WET) must evaporate cleanly."""
    props = [
        PropNode("hydrant_ttl_test", (0, 0), 400, MAT_FERROUS | MAT_PRESSURIZED_WATER),
        PropNode("planter_ttl_test", (2200, 0), 600, MAT_BRITTLE),
    ]
    res = resolve_reaction_tick(
        props,
        [ReactionStimulus("hydrant_ttl_test", "Kinetic", 2400, hop=0)],
        current_tick=100,
    )
    by_id = {p.id: p for p in res.props_after}
    puddle = by_id["hydrant_ttl_test_puddle"]
    assert puddle.state == "NORMAL"
    assert puddle.state_ttl_ticks == 600
    assert puddle.material_mask == MAT_CONDUCTIVE_WET

    # Step 300 ticks in 10-tick batches (matching Godot main_controller cadence)
    cur = res.props_after
    for _ in range(30):
        cur = step_prop_ttls(cur, 10)
    mid_by_id = {p.id: p for p in cur}
    assert mid_by_id["hydrant_ttl_test_puddle"].state == "NORMAL"
    assert mid_by_id["hydrant_ttl_test_puddle"].state_ttl_ticks == 300
    assert mid_by_id["hydrant_ttl_test_puddle"].material_mask == MAT_CONDUCTIVE_WET

    # Step remaining 300 ticks -> puddle evaporates cleanly (material_mask == 0, ttl == 0)
    for _ in range(30):
        cur = step_prop_ttls(cur, 10)
    after_600 = {p.id: p for p in cur}
    assert after_600["hydrant_ttl_test_puddle"].state == "NORMAL"
    assert after_600["hydrant_ttl_test_puddle"].state_ttl_ticks == 0
    assert after_600["hydrant_ttl_test_puddle"].material_mask == 0

    # Non-puddle splashed planter retains its bits; hydrant still SHATTERED until 900 ticks
    assert after_600["planter_ttl_test"].material_mask == (MAT_BRITTLE | MAT_CONDUCTIVE_WET)
    assert after_600["hydrant_ttl_test"].state == "SHATTERED"
    assert after_600["hydrant_ttl_test"].state_ttl_ticks == 300

    # Step another 300 ticks -> hydrant recovers to NORMAL, keeps MAT_FERROUS
    after_900 = {p.id: p for p in step_prop_ttls(cur, 300)}
    assert after_900["hydrant_ttl_test"].state == "NORMAL"
    assert after_900["hydrant_ttl_test"].state_ttl_ticks == 0
    assert after_900["hydrant_ttl_test"].material_mask == MAT_FERROUS

    # Verify static wet prop with ttl=0 is NOT erroneously evaporated
    static_wet = [PropNode("fountain_basin", (0, 0), 2000, MAT_CONDUCTIVE_WET, state="NORMAL", state_ttl_ticks=0)]
    stepped_static = step_prop_ttls(static_wet, 600)
    assert stepped_static[0].material_mask == MAT_CONDUCTIVE_WET
    assert stepped_static[0].state_ttl_ticks == 0


def test_charged_puddle_resets_state_and_evaporates_on_ttl_expiry():
    """A CHARGED pure wet puddle resets state to NORMAL and evaporates when its TTL hits 0."""
    puddle = PropNode(
        "hydrant_01_puddle",
        (0, 0),
        3500,
        MAT_CONDUCTIVE_WET,
        state="CHARGED",
        last_reacted_tick=120,
        state_ttl_ticks=180,
    )
    stepped = step_prop_ttls([puddle], 180)
    assert stepped[0].state == "NORMAL"
    assert stepped[0].state_ttl_ticks == 0
    assert stepped[0].material_mask == 0
