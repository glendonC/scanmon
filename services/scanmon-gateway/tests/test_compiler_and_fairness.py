"""Domain compiler invariants: Empirical Bayes shrinkage, acoustic gating, taxonomy, 1000-pt fairness."""

from __future__ import annotations

import pytest

from scanmon_gateway.domain.compiler import (
    ACOUSTIC_GATE_MAX_WITHOUT_CAVITY,
    CANONICAL_SPECIES,
    TAXONOMIC_ORDERS,
    apply_zero_sum_micro_drift,
    compile_creature_blueprint,
    empirical_bayes_weight,
    resolve_m1_playable_rig,
    shrink_physical_axes,
)
from scanmon_gateway.domain.taxonomy import RARITY_POWER_TIERS, scale_base_stats_for_tier
from scanmon_gateway.domain.models import TopologyObservation
from tests.conftest import make_species_ir, mk_axis


def test_empirical_bayes_weight_formula_exact():
    assert empirical_bayes_weight(0.0) == 0.0
    assert empirical_bayes_weight(0.20) == 0.0
    assert empirical_bayes_weight(0.525) == pytest.approx(0.5, abs=1e-6)
    assert empirical_bayes_weight(0.85) == 1.0
    assert empirical_bayes_weight(1.0) == 1.0


def test_empirical_bayes_shrinks_low_confidence_axes_toward_order_prior():
    ir = make_species_ir("kilnmug")
    # Override rigidity with extreme value 0.05 but very low confidence 0.15 -> must snap to prior!
    ir.inferred.physical_axes.rigidity = mk_axis(0.05, conf=0.15, basis="unknown")
    # Override thermal_responsiveness with high confidence 0.90 -> must retain observed value!
    ir.inferred.physical_axes.thermal_responsiveness = mk_axis(0.91, conf=0.90, basis="observed_visual")

    prior = TAXONOMIC_ORDERS["VESSEL"].axis_priors
    shrunk, _ = shrink_physical_axes(ir, prior)
    assert shrunk["rigidity"] == pytest.approx(prior["rigidity"], abs=1e-4)
    assert shrunk["thermal_responsiveness"] == pytest.approx(0.91, abs=1e-4)


def test_acoustic_resonance_gated_without_cavity_topology():
    # A solid monolithic stone claiming raw acoustic_resonance=0.95 MUST be capped <= 0.45
    ir_no_cavity = make_species_ir("stonebulwark")
    ir_no_cavity.observed.structural_topology = [
        TopologyObservation(tag="monolithic_block", confidence=0.95)
    ]
    ir_no_cavity.inferred.physical_axes.acoustic_resonance = mk_axis(0.95, conf=0.95)
    shrunk_no_cav, gated = shrink_physical_axes(
        ir_no_cavity, TAXONOMIC_ORDERS["BULWARK"].axis_priors
    )
    assert gated is True
    assert shrunk_no_cav["acoustic_resonance"] <= ACOUSTIC_GATE_MAX_WITHOUT_CAVITY

    # With hollow_bell_dome cavity topology, high acoustic_resonance is preserved!
    ir_with_cavity = make_species_ir("chimebell")
    ir_with_cavity.inferred.physical_axes.acoustic_resonance = mk_axis(0.95, conf=0.95)
    shrunk_cav, gated_cav = shrink_physical_axes(
        ir_with_cavity, TAXONOMIC_ORDERS["RESONATOR"].axis_priors
    )
    assert gated_cav is False
    assert shrunk_cav["acoustic_resonance"] >= 0.90


@pytest.mark.parametrize(
    "key,expected_species,expected_chassis,expected_rig,expected_m1_rig,expected_shader",
    [
        ("kilnmug", "species_kilnmug", "VESSEL", "biped_hopper", "biped_hopper", "ceramic_mineral"),
        ("voltcoil", "species_voltcoil", "COIL", "quadruped", "quadruped", "metal_iridescent"),
        ("lumenfacet", "species_lumenfacet", "PRISM", "floating_construct", "floating_construct", "glass_resonant"),
        ("chimebell", "species_chimebell", "RESONATOR", "biped_hopper", "biped_hopper", "metal_iridescent"),
        ("plushdamper", "species_plushdamper", "DAMPER", "quadruped", "quadruped", "organic_fibrous"),
        ("stonebulwark", "species_stonebulwark", "BULWARK", "quadruped", "quadruped", "ceramic_mineral"),
    ],
)
def test_four_tier_taxonomy_projection_and_shader_variants(
    key: str,
    expected_species: str,
    expected_chassis: str,
    expected_rig: str,
    expected_m1_rig: str,
    expected_shader: str,
):
    ir = make_species_ir(key)
    res = compile_creature_blueprint(ir)
    bp = res.blueprint

    assert bp.species_id == expected_species
    assert bp.taxonomy.chassis_form == expected_chassis
    assert bp.taxonomy.rig_archetype == expected_rig
    assert res.m1_playable_rig == expected_m1_rig
    assert resolve_m1_playable_rig(bp.taxonomy.rig_archetype) == expected_m1_rig
    assert bp.shader_uniforms.shader_variant == expected_shader

    # M1 rig compatibility toggle maps canonical 6 rigs onto 3 playable rigs
    # (biped_hopper, quadruped, floating_construct), preserving floating_construct directly
    res_m1 = compile_creature_blueprint(ir, m1_rig_compat=True)
    assert res_m1.blueprint.taxonomy.rig_archetype == expected_m1_rig


def test_resolve_m1_playable_rig_all_six_archetypes():
    assert resolve_m1_playable_rig("biped_hopper") == "biped_hopper"
    assert resolve_m1_playable_rig("avian_winged") == "biped_hopper"
    assert resolve_m1_playable_rig("floating_construct") == "floating_construct"
    assert resolve_m1_playable_rig("quadruped") == "quadruped"
    assert resolve_m1_playable_rig("serpentine") == "quadruped"
    assert resolve_m1_playable_rig("arachnid_multi") == "quadruped"


def test_fixed_1000_pt_power_budget_and_zero_sum_micro_drift_across_seeds():
    for key in ("kilnmug", "voltcoil", "lumenfacet", "chimebell", "plushdamper", "stonebulwark"):
        tpl = CANONICAL_SPECIES[f"species_{key}"]

        for i in range(15):
            pdq = f"{i:064x}"
            ir = make_species_ir(key, scan_id=f"scn_seed_{key}_{i:03d}", pdq_hex=pdq)
            res = compile_creature_blueprint(ir)
            bp = res.blueprint

            tier_spec = RARITY_POWER_TIERS[bp.taxonomy.rarity_tier]
            # Authentic Rarity-Tiered Power Budget invariants
            assert bp.combat_budget.stats_pts == tier_spec.stats_pts
            assert bp.combat_budget.passive_pts == tier_spec.passive_pts
            assert 475 <= bp.combat_budget.abilities_pts <= 500
            assert tier_spec.min_total_pts <= bp.combat_budget.total_pts <= tier_spec.max_total_pts
            assert bp.combat_budget.total_pts == (
                tier_spec.stats_pts + tier_spec.passive_pts + bp.combat_budget.abilities_pts
            )

            # Exact tier stats_pts sum & <= +/-8% micro-drift per stat
            s = bp.combat_budget.stats
            vals = (s.coherence_max, s.poise_max, s.speed_rating, s.recovery_rating, s.capacity_rating)
            scaled_base = scale_base_stats_for_tier(tpl.base_stats, bp.taxonomy.rarity_tier)
            assert sum(vals) == tier_spec.stats_pts
            for val, base in zip(vals, scaled_base):
                max_delta = int(base * 0.08)
                assert abs(val - base) <= max_delta
                assert 35 <= val <= 220


def test_socioeconomic_invariance_rarity_adds_zero_combat_power():
    """Discovery rarity tier (raw vs iconic) MUST add strictly 0.0% combat power."""
    ir_raw = make_species_ir(
        "kilnmug",
        scan_id="scn_fairness_same_001",
        pdq_hex="abcdef" * 10 + "abcd",
        patina_cues=["clean_factory"],
        symmetry=0.50,
    )
    ir_iconic = make_species_ir(
        "kilnmug",
        scan_id="scn_fairness_same_001",
        pdq_hex="abcdef" * 10 + "abcd",
        patina_cues=["kiln_speckle", "rim_chip", "brushed_grain"],
        symmetry=0.95,
    )
    # Give iconic 3 palette swatches so it achieves iconic craftsmanship tier
    ir_iconic.observed.palette_cielab.append(ir_iconic.observed.palette_cielab[0])

    bp_raw = compile_creature_blueprint(ir_raw).blueprint
    bp_iconic = compile_creature_blueprint(ir_iconic).blueprint

    assert bp_raw.taxonomy.discovery_rarity_tier != bp_iconic.taxonomy.discovery_rarity_tier
    assert bp_iconic.taxonomy.discovery_rarity_tier == "iconic"
    # Strictly identical combat budget, stats, passive, and abilities (0.0% P2W bonus!)
    assert bp_raw.combat_budget == bp_iconic.combat_budget
    assert bp_raw.abilities == bp_iconic.abilities


def test_personal_identity_and_zero_pixel_origin_swatch_card():
    ir = make_species_ir("kilnmug", patina_cues=["kiln_speckle"])
    bp = compile_creature_blueprint(ir).blueprint

    assert bp.personal_identity.temperament in ("curious", "bold", "mischievous", "serene", "vigilant")
    assert bp.personal_identity.voice_timbre == "ceramic_chime"
    assert -6.0 <= bp.personal_identity.voice_pitch_semitones <= 6.0
    assert "Kiln-speckled" in bp.personal_identity.origin_quirk

    card = bp.origin_swatch_card
    assert card.generic_origin_label == "glazed ceramic mug"
    assert "ceramic_mineral" in card.material_tags
    assert len(card.swatch_hex_colors) >= 1
    assert all(c.startswith("#") and len(c) == 7 for c in card.swatch_hex_colors)


def test_zero_sum_micro_drift_direct_boundary_stability():
    base = (78, 72, 64, 68, 68)
    centroid = TAXONOMIC_ORDERS["VESSEL"].axis_priors
    extreme_axes = {k: 1.0 for k in centroid}
    stats = apply_zero_sum_micro_drift(base, "deadbeef", extreme_axes, centroid)
    assert (
        stats.coherence_max
        + stats.poise_max
        + stats.speed_rating
        + stats.recovery_rating
        + stats.capacity_rating
        == 350
    )
