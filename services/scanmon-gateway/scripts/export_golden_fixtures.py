"""Generate verified golden fixtures consumed by pytest and Godot .

Exports:
  - fixtures/golden_blueprints.json (4 schema-valid M1 blueprints: Kilnmug, Voltcoil, Plushdamper, Lumenfacet)
  - fixtures/golden_reaction_vectors.json (10 deterministic 6x9 Reaction Graph test vectors)
"""

from __future__ import annotations

import json
from pathlib import Path

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

from scanmon_gateway.config import GATEWAY_ROOT, SCHEMAS_DIR
from scanmon_gateway.domain.compiler import COMPILER_VERSION, compile_creature_blueprint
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
    MATERIAL_TAG_BITS,
    MAX_CHAIN_HOPS,
    MAX_PROP_EVALS_PER_TICK,
    PROP_REENTRY_COOLDOWN_TICKS,
    PropNode,
    ReactionStimulus,
    resolve_reaction_tick,
)

FIXTURES_DIR = GATEWAY_ROOT / "fixtures"


def _build_schema_registry() -> Registry:
    resources = []
    for schema_file in sorted(SCHEMAS_DIR.glob("*.json")):
        schema_doc = json.loads(schema_file.read_text(encoding="utf-8"))
        res = Resource.from_contents(schema_doc)
        if "$id" in schema_doc:
            resources.append((schema_doc["$id"], res))
        resources.append((schema_file.name, res))
    return Registry().with_resources(resources)


def _axis(val: float, conf: float, basis: str, cues: list[str]) -> AxisEstimate:
    half = max(0.03, (1.0 - conf) * 0.3)
    return AxisEstimate(
        value=val,
        ci=(round(max(0.0, val - half), 4), round(min(1.0, val + half), 4)),
        confidence=conf,
        evidence_basis=basis,  # type: ignore[arg-type]
        cues=cues,
    )


def build_golden_irs() -> list[tuple[str, PhysicalIR]]:
    """Build 4 canonical, schema-valid PhysicalIR fixtures for M1 Godot rigs."""
    kilnmug_ir = PhysicalIR(
        schema_version="scanmon.ir.v1",
        scan_id="scn_golden_kilnmug_0001",
        pipeline_versions=PipelineVersions(
            vision_extractor="golden_fixture:v1",
            prompt_version="ir_haiku_v1.0",
            calibrator="calibrator_v1",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict="safe",
            ip_risk_level="none",
            screen_recapture_risk=0.04,
            sensor_depth_available=True,
            pdq_hash_hex="1a2b3c4d5e6f708192a3b4c5d6e7f8091a2b3c4d5e6f708192a3b4c5d6e7f809",
            origin_h3_cell=None,
        ),
        observed=ObservedCues(
            object_category_generic="glazed terracotta ceramic mug",
            silhouette=SilhouetteCues(aspect_ratio=1.08, solidity=0.84, symmetry_score=0.86),
            structural_topology=[
                TopologyObservation(tag="hollow_vessel", confidence=0.95),
                TopologyObservation(tag="looped_handle", confidence=0.88),
            ],
            surface_appearance=SurfaceAppearance(
                specular_proxy=0.52,
                micro_roughness_proxy=0.38,
                translucency_class="opaque",
                patina_wear_cues=["kiln_speckle", "rim_chip"],
            ),
            palette_cielab=[
                LabColorEntry(L=56.0, a=34.0, b=36.0, area_weight=0.58),
                LabColorEntry(L=84.0, a=4.0, b=14.0, area_weight=0.28),
                LabColorEntry(L=36.0, a=12.0, b=18.0, area_weight=0.14),
            ],
            procedural_motif=ProceduralMotif(
                pattern_kind="speckled",
                stripe_freq=0.15,
                speckle_density=0.62,
                weave_scale=0.05,
                wear_intensity=0.28,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=11.5,
                scale_confidence=0.92,
                reference_basis="depth_sensor_fused",
            ),
        ),
        inferred=InferredProperties(
            material_family_dist=MaterialFamilyDist(
                ceramic_mineral=0.86,
                metal_alloy=0.02,
                glass_crystalline=0.06,
                polymer_plastic=0.03,
                elastomer_rubber=0.01,
                organic_fibrous=0.01,
                composite_hybrid=0.01,
            ),
            physical_axes=PhysicalAxes(
                rigidity=_axis(0.84, 0.90, "observed_visual", ["fired_stoneware_body"]),
                elasticity=_axis(0.11, 0.85, "inferred_from_object_class", ["brittle_ceramic"]),
                inertia_mass=_axis(0.64, 0.80, "sensor_fused", ["thick_base_volume"]),
                conductivity=_axis(0.09, 0.86, "inferred_from_object_class", ["dielectric_glaze"]),
                thermal_responsiveness=_axis(0.75, 0.82, "inferred_from_object_class", ["thermal_beverage_vessel"]),
                optical_reflectivity=_axis(0.45, 0.86, "observed_visual", ["satin_glaze_highlight"]),
                acoustic_resonance=_axis(0.60, 0.84, "observed_visual", ["hollow_vessel_cavity"]),
            ),
        ),
        unknown_flags=[],
    )

    voltcoil_ir = PhysicalIR(
        schema_version="scanmon.ir.v1",
        scan_id="scn_golden_voltcoil_0002",
        pipeline_versions=PipelineVersions(
            vision_extractor="golden_fixture:v1",
            prompt_version="ir_haiku_v1.0",
            calibrator="calibrator_v1",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict="safe",
            ip_risk_level="none",
            screen_recapture_risk=0.03,
            sensor_depth_available=True,
            pdq_hash_hex="9f8e7d6c5b4a39281706f5e4d3c2b1a09f8e7d6c5b4a39281706f5e4d3c2b1a0",
            origin_h3_cell=None,
        ),
        observed=ObservedCues(
            object_category_generic="coiled copper-steel tension spring",
            silhouette=SilhouetteCues(aspect_ratio=1.65, solidity=0.62, symmetry_score=0.91),
            structural_topology=[
                TopologyObservation(tag="helical_coiled", confidence=0.96),
                TopologyObservation(tag="elongated_filament", confidence=0.82),
            ],
            surface_appearance=SurfaceAppearance(
                specular_proxy=0.84,
                micro_roughness_proxy=0.22,
                translucency_class="opaque",
                patina_wear_cues=["brushed_grain", "surface_scratches"],
            ),
            palette_cielab=[
                LabColorEntry(L=62.0, a=26.0, b=38.0, area_weight=0.52),
                LabColorEntry(L=68.0, a=-8.0, b=-22.0, area_weight=0.33),
                LabColorEntry(L=82.0, a=-14.0, b=42.0, area_weight=0.15),
            ],
            procedural_motif=ProceduralMotif(
                pattern_kind="ribbed",
                stripe_freq=0.78,
                speckle_density=0.12,
                weave_scale=0.10,
                wear_intensity=0.24,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=14.0,
                scale_confidence=0.90,
                reference_basis="depth_sensor_fused",
            ),
        ),
        inferred=InferredProperties(
            material_family_dist=MaterialFamilyDist(
                ceramic_mineral=0.02,
                metal_alloy=0.89,
                glass_crystalline=0.01,
                polymer_plastic=0.03,
                elastomer_rubber=0.02,
                organic_fibrous=0.01,
                composite_hybrid=0.02,
            ),
            physical_axes=PhysicalAxes(
                rigidity=_axis(0.66, 0.88, "observed_visual", ["tempered_spring_wire"]),
                elasticity=_axis(0.88, 0.92, "observed_visual", ["tight_helical_windings"]),
                inertia_mass=_axis(0.49, 0.80, "sensor_fused", ["steel_coil_density"]),
                conductivity=_axis(0.94, 0.92, "observed_visual", ["bare_copper_steel_alloy"]),
                thermal_responsiveness=_axis(0.58, 0.78, "inferred_from_object_class", ["metallic_conduction"]),
                optical_reflectivity=_axis(0.72, 0.88, "observed_visual", ["anisotropic_metallic_sheen"]),
                acoustic_resonance=_axis(0.36, 0.65, "inferred_from_object_class", ["open_coil_twang"]),
            ),
        ),
        unknown_flags=[],
    )

    plushdamper_ir = PhysicalIR(
        schema_version="scanmon.ir.v1",
        scan_id="scn_golden_plushdamper_0003",
        pipeline_versions=PipelineVersions(
            vision_extractor="golden_fixture:v1",
            prompt_version="ir_haiku_v1.0",
            calibrator="calibrator_v1",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict="safe",
            ip_risk_level="none",
            screen_recapture_risk=0.02,
            sensor_depth_available=True,
            pdq_hash_hex="55aa66bb77cc88dd99ee00ff1122334455aa66bb77cc88dd99ee00ff11223344",
            origin_h3_cell=None,
        ),
        observed=ObservedCues(
            object_category_generic="knitted wool cushion bolster",
            silhouette=SilhouetteCues(aspect_ratio=1.22, solidity=0.92, symmetry_score=0.90),
            structural_topology=[
                TopologyObservation(tag="soft_cushioned", confidence=0.96),
                TopologyObservation(tag="porous_mesh", confidence=0.78),
            ],
            surface_appearance=SurfaceAppearance(
                specular_proxy=0.08,
                micro_roughness_proxy=0.90,
                translucency_class="opaque",
                patina_wear_cues=["knitted_pile"],
            ),
            palette_cielab=[
                LabColorEntry(L=68.0, a=-22.0, b=16.0, area_weight=0.56),
                LabColorEntry(L=86.0, a=6.0, b=18.0, area_weight=0.29),
                LabColorEntry(L=58.0, a=28.0, b=14.0, area_weight=0.15),
            ],
            procedural_motif=ProceduralMotif(
                pattern_kind="woven",
                stripe_freq=0.20,
                speckle_density=0.18,
                weave_scale=0.76,
                wear_intensity=0.15,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=28.0,
                scale_confidence=0.88,
                reference_basis="depth_sensor_fused",
            ),
        ),
        inferred=InferredProperties(
            material_family_dist=MaterialFamilyDist(
                ceramic_mineral=0.01,
                metal_alloy=0.01,
                glass_crystalline=0.01,
                polymer_plastic=0.05,
                elastomer_rubber=0.06,
                organic_fibrous=0.84,
                composite_hybrid=0.02,
            ),
            physical_axes=PhysicalAxes(
                rigidity=_axis(0.11, 0.92, "observed_visual", ["compressible_knit_cushion"]),
                elasticity=_axis(0.78, 0.88, "observed_visual", ["plush_rebound_loft"]),
                inertia_mass=_axis(0.24, 0.80, "sensor_fused", ["lightweight_batting"]),
                conductivity=_axis(0.05, 0.88, "inferred_from_object_class", ["wool_insulator"]),
                thermal_responsiveness=_axis(0.20, 0.78, "inferred_from_object_class", ["low_thermal_conductivity"]),
                optical_reflectivity=_axis(0.09, 0.90, "observed_visual", ["matte_yarn_diffuse"]),
                acoustic_resonance=_axis(0.07, 0.88, "observed_visual", ["sound_damping_fiber"]),
            ),
        ),
        unknown_flags=[],
    )

    lumenfacet_ir = PhysicalIR(
        schema_version="scanmon.ir.v1",
        scan_id="scn_golden_lumenfacet_0004",
        pipeline_versions=PipelineVersions(
            vision_extractor="golden_fixture:v1",
            prompt_version="ir_haiku_v1.0",
            calibrator="calibrator_v1",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict="safe",
            ip_risk_level="none",
            screen_recapture_risk=0.02,
            sensor_depth_available=True,
            pdq_hash_hex="77cc88dd99ee00ff1122334455aa66bb77cc88dd99ee00ff1122334455aa66bb",
            origin_h3_cell=None,
        ),
        observed=ObservedCues(
            object_category_generic="faceted borosilicate glass prism",
            silhouette=SilhouetteCues(aspect_ratio=1.18, solidity=0.80, symmetry_score=0.94),
            structural_topology=[
                TopologyObservation(tag="faceted_polyhedron", confidence=0.96),
                TopologyObservation(tag="sharp_bevel", confidence=0.90),
            ],
            surface_appearance=SurfaceAppearance(
                specular_proxy=0.94,
                micro_roughness_proxy=0.10,
                translucency_class="transparent",
                patina_wear_cues=["caustic_prism"],
            ),
            palette_cielab=[
                LabColorEntry(L=86.0, a=-14.0, b=-22.0, area_weight=0.56),
                LabColorEntry(L=78.0, a=18.0, b=-20.0, area_weight=0.28),
                LabColorEntry(L=90.0, a=-4.0, b=24.0, area_weight=0.16),
            ],
            procedural_motif=ProceduralMotif(
                pattern_kind="faceted",
                stripe_freq=0.14,
                speckle_density=0.20,
                weave_scale=0.04,
                wear_intensity=0.12,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=13.5,
                scale_confidence=0.92,
                reference_basis="depth_sensor_fused",
            ),
        ),
        inferred=InferredProperties(
            material_family_dist=MaterialFamilyDist(
                ceramic_mineral=0.04,
                metal_alloy=0.01,
                glass_crystalline=0.89,
                polymer_plastic=0.03,
                elastomer_rubber=0.01,
                organic_fibrous=0.01,
                composite_hybrid=0.01,
            ),
            physical_axes=PhysicalAxes(
                rigidity=_axis(0.80, 0.90, "observed_visual", ["crisp_ground_glass_facets"]),
                elasticity=_axis(0.08, 0.86, "inferred_from_object_class", ["brittle_borosilicate"]),
                inertia_mass=_axis(0.44, 0.82, "sensor_fused", ["solid_optical_prism"]),
                conductivity=_axis(0.11, 0.88, "inferred_from_object_class", ["dielectric_silica"]),
                thermal_responsiveness=_axis(0.48, 0.80, "inferred_from_object_class", ["borosilicate_glass"]),
                optical_reflectivity=_axis(0.96, 0.94, "observed_visual", ["spectral_internal_refraction"]),
                acoustic_resonance=_axis(0.42, 0.72, "observed_visual", ["solid_crystal_ring"]),
            ),
        ),
        unknown_flags=[],
    )

    return [
        ("spc_golden_kilnmug_0001", kilnmug_ir),
        ("spc_golden_voltcoil_0002", voltcoil_ir),
        ("spc_golden_plushdamper_0003", plushdamper_ir),
        ("spc_golden_lumenfacet_0004", lumenfacet_ir),
    ]


def build_golden_reaction_vectors() -> list[dict]:
    """Build 10 deterministic input/output test vectors covering the 6x9 Reaction Graph."""
    cases: list[tuple[str, str, int, list[PropNode], list[ReactionStimulus]]] = [
        (
            "rx_01_hydrant_rupture_kinetic",
            "Kinetic strike ruptures pressurized NYC hydrant, spawning MAT_CONDUCTIVE_WET puddle and splashing nearby planter.",
            100,
            [
                PropNode("hydrant_01", (0, 0), 400, MAT_FERROUS | MAT_PRESSURIZED_WATER),
                PropNode("planter_01", (2500, 0), 600, MAT_BRITTLE),
            ],
            [ReactionStimulus("hydrant_01", "Kinetic", 2400, hop=0)],
        ),
        (
            "rx_02_electric_puddle_to_ferrous_lamp",
            "Electric hit on conductive puddle chains to nearby cast-iron lamp and park bench.",
            120,
            [
                PropNode("hydrant_01_puddle", (0, 0), 3500, MAT_CONDUCTIVE_WET),
                PropNode("lamp_01", (5000, 0), 400, MAT_FERROUS),
                PropNode("bench_01", (9000, 0), 600, MAT_FERROUS | MAT_MOVABLE_PROP),
            ],
            [ReactionStimulus("hydrant_01_puddle", "Electric", 3000, hop=0)],
        ),
        (
            "rx_03_hard_max_3_chain_hops",
            "Five linearly spaced ferrous lamps: Electric chains hops 0->1->2->3 and strictly drops hop 4.",
            200,
            [
                PropNode("lamp_0", (0, 0), 300, MAT_FERROUS),
                PropNode("lamp_1", (4000, 0), 300, MAT_FERROUS),
                PropNode("lamp_2", (8000, 0), 300, MAT_FERROUS),
                PropNode("lamp_3", (12000, 0), 300, MAT_FERROUS),
                PropNode("lamp_4", (16000, 0), 300, MAT_FERROUS),
            ],
            [ReactionStimulus("lamp_0", "Electric", 3200, hop=0)],
        ),
        (
            "rx_04_max_8_prop_evals_per_tick",
            "Cluster of 10 adjacent ferrous props caps evaluations strictly at MAX_PROP_EVALS_PER_TICK=8.",
            300,
            [
                PropNode(f"post_{i:02d}", (i * 500, 0), 300, MAT_FERROUS)
                for i in range(10)
            ],
            [ReactionStimulus("post_00", "Electric", 3500, hop=0)],
        ),
        (
            "rx_05_reentry_cooldown_blocked",
            "Prop reacted at tick 400 rejects re-entry at tick 415 (<30 ticks = 0.5s cooldown).",
            415,
            [
                PropNode("lamp_cd", (0, 0), 400, MAT_FERROUS, state="CHARGED", last_reacted_tick=400, state_ttl_ticks=165),
            ],
            [ReactionStimulus("lamp_cd", "Electric", 2800, hop=0)],
        ),
        (
            "rx_06_thermal_steam_quench",
            "Thermal attack on MAT_CONDUCTIVE_WET puddle triggers STEAM_QUENCH and evaporates puddle.",
            500,
            [
                PropNode("puddle_01", (0, 0), 3500, MAT_CONDUCTIVE_WET),
            ],
            [ReactionStimulus("puddle_01", "Thermal", 3000, hop=0)],
        ),
        (
            "rx_07_fluid_thermal_shock_shatter",
            "Fluid splash on HEATED brittle stone planter triggers THERMAL_SHOCK_SHATTER.",
            550,
            [
                PropNode("planter_hot", (0, 0), 600, MAT_BRITTLE, state="HEATED", last_reacted_tick=500, state_ttl_ticks=200),
            ],
            [ReactionStimulus("planter_hot", "Fluid", 2200, hop=0)],
        ),
        (
            "rx_08_optical_reflect_and_ignite",
            "Optical beam reflects off brittle glass facade into thermal-ignitable street tree.",
            600,
            [
                PropNode("glass_panel", (0, 0), 500, MAT_BRITTLE),
                PropNode("street_tree_01", (4500, 0), 800, MAT_THERMAL_IGNITABLE),
            ],
            [ReactionStimulus("glass_panel", "Optical", 2600, hop=0)],
        ),
        (
            "rx_09_kinetic_bell_to_acoustic_shatter",
            "Kinetic strike on bronze bell pylon propagates Acoustic resonance that shatters nearby brittle planter.",
            700,
            [
                PropNode("bell_pylon_01", (0, 0), 500, MAT_RESONANT | MAT_FERROUS),
                PropNode("ceramic_urn_01", (3500, 0), 500, MAT_BRITTLE, state="CRACKED", state_ttl_ticks=300),
            ],
            [ReactionStimulus("bell_pylon_01", "Kinetic", 3000, hop=0)],
        ),
        (
            "rx_10_elastic_acoustic_dampen_and_launch",
            "Acoustic dampened on MAT_ELASTIC_TENSION while Kinetic on MAT_CLIMBABLE_LAUNCH emits LAUNCH_IMPULSE.",
            800,
            [
                PropNode("awning_01", (0, 0), 800, MAT_ELASTIC_TENSION),
                PropNode("stoop_rail_01", (4000, 0), 500, MAT_CLIMBABLE_LAUNCH),
            ],
            [
                ReactionStimulus("awning_01", "Acoustic", 2800, hop=0),
                ReactionStimulus("stoop_rail_01", "Kinetic", 2200, hop=0),
            ],
        ),
    ]

    vectors: list[dict] = []
    for vec_id, desc, tick, props, stimuli in cases:
        res = resolve_reaction_tick(props, stimuli, current_tick=tick)
        vectors.append(
            {
                "vector_id": vec_id,
                "description": desc,
                "input": {
                    "tick": tick,
                    "props": [p.to_dict() for p in props],
                    "stimuli": [s.to_dict() for s in stimuli],
                },
                "expected": res.to_dict(),
            }
        )
    return vectors


def export_all() -> tuple[Path, Path]:
    FIXTURES_DIR.mkdir(parents=True, exist_ok=True)
    registry = _build_schema_registry()

    ir_schema = json.loads((SCHEMAS_DIR / "physical_ir.v1.json").read_text(encoding="utf-8"))
    bp_schema = json.loads((SCHEMAS_DIR / "creature_blueprint.v1.json").read_text(encoding="utf-8"))
    ir_validator = Draft202012Validator(ir_schema, registry=registry)
    bp_validator = Draft202012Validator(bp_schema, registry=registry)

    compiled_blueprints: list[dict] = []
    for spec_id, ir in build_golden_irs():
        ir_dict = ir.model_dump(mode="json")
        ir_validator.validate(ir_dict)
        result = compile_creature_blueprint(ir, specimen_id=spec_id)
        bp_dict = result.blueprint.model_dump(mode="json")
        bp_validator.validate(bp_dict)
        assert bp_dict["taxonomy"]["rig_archetype"] in (
            "biped_hopper",
            "quadruped",
            "floating_construct",
        )
        compiled_blueprints.append(bp_dict)

    bp_out = FIXTURES_DIR / "golden_blueprints.json"
    bp_payload = {
        "schema_version": "scanmon.golden_blueprints.v1",
        "compiler_version": COMPILER_VERSION,
        "blueprints": compiled_blueprints,
    }
    bp_out.write_text(json.dumps(bp_payload, indent=2) + "\n", encoding="utf-8")

    rx_out = FIXTURES_DIR / "golden_reaction_vectors.json"
    rx_payload = {
        "schema_version": "scanmon.golden_reaction_vectors.v1",
        "constants": {
            "MAX_CHAIN_HOPS": MAX_CHAIN_HOPS,
            "MAX_PROP_EVALS_PER_TICK": MAX_PROP_EVALS_PER_TICK,
            "PROP_REENTRY_COOLDOWN_TICKS": PROP_REENTRY_COOLDOWN_TICKS,
            "material_tag_bits": MATERIAL_TAG_BITS,
        },
        "vectors": build_golden_reaction_vectors(),
    }
    rx_out.write_text(json.dumps(rx_payload, indent=2) + "\n", encoding="utf-8")
    return bp_out, rx_out


if __name__ == "__main__":
    bp_path, rx_path = export_all()
    print(f"Exported golden blueprints: {bp_path}")
    print(f"Exported golden reaction vectors: {rx_path}")
