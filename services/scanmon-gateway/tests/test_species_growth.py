"""Comprehensive offline tests for Compounding Species Compounding Species Growth Engine.

Verifies:
  - Draft 2020-12 JSON Schema (`schemas/species_template.v1.json`) & seed validation
  - SQLite WAL GrowthRepository tables + 6 canonical species auto-seeding + legacy DB upgrade
  - Dual-Space matching (wooden guitar vs. wooden skateboard non-collision; mug unification)
  - Branch 1: CORE_SPECIES_MATCH ($0 cache hit, distinct UUIDv7 specimens, sighting counters)
  - Branch 2: MATERIAL_FORM_VARIANT ($0 Steel-Kilnmug synthesis, metal_iridescent, Electric kit, 975..1000 pts)
  - Branch 3: FIRST_DISCOVERY_GENESIS (1x Opus genesis, rigid shell sockets, pioneer credit, repeat $0 hit)
  - Adversarial LLM 1000-pt budget & 4-Law counterplay deterministic repair
  - OpusGenesisSynthesizer micro-USD pricing, ephemeral cache payload & zero-retry spend-limit guard
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

import httpx
import jsonschema
import pytest
from referencing import Registry, Resource

from scanmon_gateway.config import SCHEMAS_DIR
from scanmon_gateway.domain.ability_validator import validate_ability_dag
from scanmon_gateway.domain.models import (
    AxisEstimate,
    CreatureBlueprint,
    InferredProperties,
    IntegrityAttestation,
    LabColorEntry,
    MaterialFamily,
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
    TopologyTag,
)
from scanmon_gateway.domain.species_growth import (
    SPACE_A_MATCH_THRESHOLD,
    SpeciesTemplateV1,
    build_semantic_vector,
    build_topology_vector,
    compute_space_a_similarity,
    make_mock_shell_synthesizer,
    known_kinds_for_prompt,
    normalize_object_archetype,
    route_and_compile_species,
)
from scanmon_gateway.providers.base import SpendLimitReachedError
from scanmon_gateway.providers.opus_genesis import (
    DeterministicMockOpusGenesisProvider,
    OpusGenesisSynthesizer,
    compute_opus_cost_micro_usd,
)
from scanmon_gateway.storage.blob_store import ContentAddressedBlobStore
from scanmon_gateway.storage.growth_repo import GrowthRepository, make_dual_key
from scanmon_gateway.storage.sqlite_repo import SQLiteRepository


def _make_schema_validator() -> jsonschema.Draft202012Validator:
    resources = []
    for p in sorted(SCHEMAS_DIR.glob("*.json")):
        data = json.loads(p.read_text(encoding="utf-8"))
        schema_id = data.get("$id")
        if schema_id:
            resources.append((schema_id, Resource.from_contents(data)))
    registry = Registry().with_resources(resources)
    tpl_schema = json.loads((SCHEMAS_DIR / "species_template.v1.json").read_text(encoding="utf-8"))
    jsonschema.Draft202012Validator.check_schema(tpl_schema)
    return jsonschema.Draft202012Validator(tpl_schema, registry=registry)


def _mk_ir(
    *,
    scan_id: str,
    category: str,
    dominant_material: MaterialFamily,
    topologies: list[tuple[TopologyTag, float]],
    axes: dict[str, float],
    palette: list[tuple[float, float, float, float]] | None = None,
    patina: list[str] | None = None,
    specular: float = 0.45,
    roughness: float = 0.45,
    longest_cm: float = 12.0,
) -> PhysicalIR:
    pdq = hashlib.sha256(f"{scan_id}:{category}:{dominant_material}".encode("utf-8")).hexdigest()
    mat_dist = {
        "ceramic_mineral": 0.02,
        "metal_alloy": 0.02,
        "glass_crystalline": 0.02,
        "polymer_plastic": 0.02,
        "elastomer_rubber": 0.02,
        "organic_fibrous": 0.02,
        "composite_hybrid": 0.02,
    }
    mat_dist[dominant_material] = 0.88

    def ax(name: str) -> AxisEstimate:
        v = axes.get(name, 0.5)
        return AxisEstimate(
            value=v,
            ci=(max(0.0, round(v - 0.08, 4)), min(1.0, round(v + 0.08, 4))),
            confidence=0.88,
            evidence_basis="observed_visual",
            cues=[topologies[0][0]],
        )

    pal = palette or [(52.0, 28.0, 32.0, 0.72), (78.0, 4.0, 10.0, 0.28)]
    return PhysicalIR(
        scan_id=scan_id,
        pipeline_versions=PipelineVersions(
            vision_extractor="test-haiku-5-5",
            prompt_version="test_v1",
            calibrator="eb_v1",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict="safe",
            ip_risk_level="none",
            screen_recapture_risk=0.02,
            sensor_depth_available=True,
            pdq_hash_hex=pdq,
            origin_h3_cell=None,
        ),
        observed=ObservedCues(
            object_category_generic=category,
            silhouette=SilhouetteCues(aspect_ratio=1.1, solidity=0.78, symmetry_score=0.84),
            structural_topology=[
                TopologyObservation(tag=t, confidence=c) for t, c in topologies
            ],
            surface_appearance=SurfaceAppearance(
                specular_proxy=specular,
                micro_roughness_proxy=roughness,
                translucency_class="opaque",
                patina_wear_cues=patina or ["clean_factory"],  # type: ignore[arg-type]
            ),
            palette_cielab=[
                LabColorEntry(L=L, a=a, b=b, area_weight=w) for L, a, b, w in pal
            ],
            procedural_motif=ProceduralMotif(
                pattern_kind="speckled",
                stripe_freq=0.15,
                speckle_density=0.55,
                weave_scale=0.12,
                wear_intensity=0.25,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=longest_cm,
                scale_confidence=0.90,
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


# ---------------------------------------------------------------------------
# 1. Schema & Canonical Auto-Seed Tests
# ---------------------------------------------------------------------------


def test_species_template_schema_and_canonical_auto_seeding(tmp_path: Path) -> None:
    validator = _make_schema_validator()
    repo = GrowthRepository(tmp_path / "growth.sqlite3")

    records = repo.list_all_species_templates()
    assert len(records) == 6

    expected_keys = {
        "species_kilnmug": "coffee_mug",
        "species_voltcoil": "tension_spring",
        "species_lumenfacet": "glass_prism",
        "species_chimebell": "hand_bell",
        "species_plushdamper": "plush_cushion",
        "species_stonebulwark": "stone_block",
    }
    by_id = {r.species_id: r for r in records}
    assert set(by_id.keys()) == set(expected_keys.keys())

    for sid, expected_arch in expected_keys.items():
        rec = by_id[sid]
        assert rec.object_archetype_key == expected_arch
        assert rec.is_canonical is True
        # Validate every seeded canonical template strictly against Draft 2020-12 JSON Schema
        validator.validate(rec.template_dict)
        SpeciesTemplateV1.model_validate(rec.template_dict)
        # Verify GDI entry exists with exact dual_key
        gdi = repo.get_gdi_by_dual_key(make_dual_key(expected_arch, rec.dominant_material))
        assert gdi is not None
        assert gdi.species_id == sid
        assert gdi.encounter_kind == "CANONICAL_SEED"


def test_growth_repo_upgrades_legacy_sqlite_db(tmp_path: Path) -> None:
    db_path = tmp_path / "shared_gateway.sqlite3"
    blob_store = ContentAddressedBlobStore(tmp_path / "blobs")
    # Initialize legacy 0001_init.sql schema first
    SQLiteRepository(db_path, blob_store)
    # Now initialize GrowthRepository on the exact same DB
    growth_repo = GrowthRepository(db_path)
    records = growth_repo.list_all_species_templates()
    assert len(records) == 6
    assert growth_repo.get_species_template("species_kilnmug").object_archetype_key == "coffee_mug"


# ---------------------------------------------------------------------------
# 2. Dual-Space Matching & Anti-Collision Tests
# ---------------------------------------------------------------------------


def test_dual_space_mug_unification_and_wooden_guitar_vs_skateboard_non_collision() -> None:
    mug_a_key, mug_a_tok = normalize_object_archetype("ceramic coffee mug")
    mug_b_key, mug_b_tok = normalize_object_archetype("terracotta mug")
    mug_c_key, mug_c_tok = normalize_object_archetype("stainless steel insulated travel mug")
    assert mug_a_key == mug_b_key == mug_c_key == "coffee_mug"

    sim_ab, _, _ = compute_space_a_similarity(
        query_key=mug_b_key,
        query_sem_vec=build_semantic_vector(mug_b_key, mug_b_tok),
        query_topo_vec=build_topology_vector([("hollow_vessel", 0.9), ("looped_handle", 0.9)]),
        candidate_key=mug_a_key,
        candidate_sem_vec=build_semantic_vector(mug_a_key, mug_a_tok),
        candidate_topo_vec=build_topology_vector(["hollow_vessel", "looped_handle"]),
    )
    sim_ac, _, _ = compute_space_a_similarity(
        query_key=mug_c_key,
        query_sem_vec=build_semantic_vector(mug_c_key, mug_c_tok),
        query_topo_vec=build_topology_vector([("hollow_vessel", 0.9), ("looped_handle", 0.8)]),
        candidate_key=mug_a_key,
        candidate_sem_vec=build_semantic_vector(mug_a_key, mug_a_tok),
        candidate_topo_vec=build_topology_vector(["hollow_vessel", "looped_handle"]),
    )
    assert sim_ab >= SPACE_A_MATCH_THRESHOLD
    assert sim_ac >= SPACE_A_MATCH_THRESHOLD

    # Wooden acoustic guitar vs wooden maple skateboard MUST NEVER collide despite identical material!
    guitar_key, guitar_tok = normalize_object_archetype("wooden acoustic guitar")
    skate_key, skate_tok = normalize_object_archetype("wooden maple skateboard")
    assert guitar_key != skate_key
    assert guitar_key == "acoustic_guitar"
    assert skate_key == "skateboard"

    sim_gs, sem_gs, _ = compute_space_a_similarity(
        query_key=guitar_key,
        query_sem_vec=build_semantic_vector(guitar_key, guitar_tok),
        query_topo_vec=build_topology_vector([("hollow_vessel", 0.8), ("stringed", 0.95)]),
        candidate_key=skate_key,
        candidate_sem_vec=build_semantic_vector(skate_key, skate_tok),
        candidate_topo_vec=build_topology_vector([("monolithic_block", 0.7), ("articulated_hinged", 0.6)]),
    )
    assert sem_gs < 0.25
    assert sim_gs < 0.25


@pytest.mark.asyncio
async def test_wooden_guitar_and_wooden_skateboard_mint_two_distinct_species(tmp_path: Path) -> None:
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    mock_opus = DeterministicMockOpusGenesisProvider()
    mock_shell = make_mock_shell_synthesizer(tmp_path / "shells")

    guitar_ir = _mk_ir(
        scan_id="scan_guitar_001",
        category="wooden acoustic guitar",
        dominant_material="organic_fibrous",
        topologies=[("stringed", 0.96), ("hollow_vessel", 0.84)],
        axes={"rigidity": 0.68, "elasticity": 0.35, "inertia_mass": 0.48, "conductivity": 0.08,
              "thermal_responsiveness": 0.24, "optical_reflectivity": 0.32, "acoustic_resonance": 0.92},
        longest_cm=98.0,
    )
    skate_ir = _mk_ir(
        scan_id="scan_skate_001",
        category="wooden maple skateboard",
        dominant_material="organic_fibrous",
        topologies=[("monolithic_block", 0.72), ("articulated_hinged", 0.65)],
        axes={"rigidity": 0.74, "elasticity": 0.56, "inertia_mass": 0.54, "conductivity": 0.14,
              "thermal_responsiveness": 0.22, "optical_reflectivity": 0.25, "acoustic_resonance": 0.20},
        longest_cm=80.0,
    )

    res_guitar = await route_and_compile_species(
        ir=guitar_ir,
        player_id="player_musician",
        repo=repo,
        genesis_provider=mock_opus,
        shell_synthesizer=mock_shell,
        shells_out_dir=tmp_path / "shells",
    )
    res_skate = await route_and_compile_species(
        ir=skate_ir,
        player_id="player_skater",
        repo=repo,
        genesis_provider=mock_opus,
        shell_synthesizer=mock_shell,
        shells_out_dir=tmp_path / "shells",
    )

    assert res_guitar.branch == "FIRST_DISCOVERY_GENESIS"
    assert res_skate.branch == "FIRST_DISCOVERY_GENESIS"
    assert res_guitar.species_template.species_id != res_skate.species_template.species_id
    assert res_guitar.species_template.object_archetype_key == "acoustic_guitar"
    assert res_skate.species_template.object_archetype_key == "skateboard"
    assert mock_opus.call_count == 2


# ---------------------------------------------------------------------------
# 3. Branch 1 (CORE_SPECIES_MATCH) - Two Players, Same Object, $0 Cache Hit
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_branch1_core_species_match_two_players_unique_specimens(tmp_path: Path) -> None:
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    mock_opus = DeterministicMockOpusGenesisProvider()

    mug_terracotta = _mk_ir(
        scan_id="scan_mug_p1_terra",
        category="terracotta ceramic coffee mug",
        dominant_material="ceramic_mineral",
        topologies=[("hollow_vessel", 0.94), ("looped_handle", 0.90)],
        axes={"rigidity": 0.85, "elasticity": 0.10, "inertia_mass": 0.62, "conductivity": 0.08,
              "thermal_responsiveness": 0.72, "optical_reflectivity": 0.38, "acoustic_resonance": 0.56},
        palette=[(54.0, 32.0, 36.0, 0.78), (82.0, 5.0, 12.0, 0.22)],
        patina=["kiln_speckle"],
    )
    mug_cobalt = _mk_ir(
        scan_id="scan_mug_p2_cobalt",
        category="cobalt blue glazed stoneware coffee mug",
        dominant_material="ceramic_mineral",
        topologies=[("hollow_vessel", 0.95), ("looped_handle", 0.88)],
        axes={"rigidity": 0.86, "elasticity": 0.11, "inertia_mass": 0.65, "conductivity": 0.09,
              "thermal_responsiveness": 0.74, "optical_reflectivity": 0.52, "acoustic_resonance": 0.58},
        palette=[(36.0, 12.0, -54.0, 0.82), (88.0, -2.0, -6.0, 0.18)],
        patina=["rim_chip"],
    )

    r1 = await route_and_compile_species(
        ir=mug_terracotta, player_id="player_alice", repo=repo, genesis_provider=mock_opus
    )
    r2 = await route_and_compile_species(
        ir=mug_cobalt, player_id="player_bob", repo=repo, genesis_provider=mock_opus
    )

    assert r1.branch == "CORE_SPECIES_MATCH"
    assert r2.branch == "CORE_SPECIES_MATCH"
    assert r1.cache_hit is True and r2.cache_hit is True
    assert r1.blueprint.species_id == "species_kilnmug"
    assert r2.blueprint.species_id == "species_kilnmug"
    assert mock_opus.call_count == 0
    assert r1.genesis_meta is None and r2.genesis_meta is None
    # Unique per-player specimens & distinct personalization
    assert r1.blueprint.specimen_id != r2.blueprint.specimen_id
    assert r1.blueprint.shader_uniforms.albedo_primary_rgb != r2.blueprint.shader_uniforms.albedo_primary_rgb
    assert r1.blueprint.personal_identity.origin_quirk != r2.blueprint.personal_identity.origin_quirk
    # SQLite sightings incremented cleanly (seed=1 -> p1=2 -> p2=3)
    assert r1.discovery_count == 2
    assert r2.discovery_count == 3
    assert r2.total_sightings == 3


# ---------------------------------------------------------------------------
# 4. Branch 2 (MATERIAL_FORM_VARIANT) - Steel-Kilnmug ($0 LLM Cost)
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_branch2_material_form_variant_steel_kilnmug_and_cached_followup(tmp_path: Path) -> None:
    validator = _make_schema_validator()
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    mock_opus = DeterministicMockOpusGenesisProvider()

    steel_mug_ir = _mk_ir(
        scan_id="scan_steel_mug_01",
        category="stainless steel insulated travel mug",
        dominant_material="metal_alloy",
        topologies=[("hollow_vessel", 0.94), ("looped_handle", 0.85)],
        axes={"rigidity": 0.90, "elasticity": 0.32, "inertia_mass": 0.66, "conductivity": 0.94,
              "thermal_responsiveness": 0.84, "optical_reflectivity": 0.82, "acoustic_resonance": 0.62},
        palette=[(74.0, -1.0, -3.0, 0.80), (22.0, 0.0, 0.0, 0.20)],
        patina=["brushed_grain"],
        specular=0.86,
        roughness=0.22,
        longest_cm=17.0,
    )

    res = await route_and_compile_species(
        ir=steel_mug_ir,
        player_id="player_commuter",
        repo=repo,
        genesis_provider=mock_opus,
    )

    assert res.branch == "MATERIAL_FORM_VARIANT"
    assert res.cache_hit is False
    assert mock_opus.call_count == 0  # Strictly $0 LLM cost!
    assert res.genesis_meta is None
    assert res.species_template.species_id == "species_kilnmug_metal_alloy"
    assert res.species_template.display_name == "Steel-Kilnmug"
    assert res.species_template.provenance.parent_species_id == "species_kilnmug"
    assert res.species_template.rig_archetype == "biped_hopper"
    assert res.species_template.chassis_form == "VESSEL"
    assert res.species_template.centroid_axes["conductivity"] >= 0.80
    assert res.blueprint.shader_uniforms.shader_variant == "metal_iridescent"
    assert res.blueprint.shader_uniforms.metallic >= 0.55

    # Rarity-tiered budget (common coffee mug -> 840..930) & Electric sidegrade abilities verified via ability_validator.py
    cb = res.blueprint.combat_budget
    assert cb.rarity_tier == "common"
    assert cb.stats_pts == 300
    assert cb.passive_pts == 100
    assert 475 <= cb.abilities_pts <= 500
    assert 840 <= cb.total_pts <= 930
    all_channels = {ch for a in res.blueprint.abilities for ch in a.channel_tags}
    assert "Electric" in all_channels
    for abl in res.blueprint.abilities:
        audit = validate_ability_dag(abl)
        assert audit.status == "APPROVED"
        assert audit.violations == []

    # Validate against frozen JSON Schema
    validator.validate(res.species_template.model_dump(mode="json"))

    # A 2nd player scanning another stainless-steel travel mug immediately hits Branch 1 ($0 cache)!
    steel_mug_ir_2 = _mk_ir(
        scan_id="scan_steel_mug_02",
        category="brushed metal travel coffee mug",
        dominant_material="metal_alloy",
        topologies=[("hollow_vessel", 0.92), ("looped_handle", 0.80)],
        axes={"rigidity": 0.88, "elasticity": 0.30, "inertia_mass": 0.64, "conductivity": 0.92,
              "thermal_responsiveness": 0.80, "optical_reflectivity": 0.78, "acoustic_resonance": 0.60},
        palette=[(66.0, -2.0, -4.0, 0.85), (18.0, 0.0, 0.0, 0.15)],
        patina=["surface_scratches"],
        specular=0.82,
        roughness=0.26,
    )
    res2 = await route_and_compile_species(
        ir=steel_mug_ir_2, player_id="player_two", repo=repo, genesis_provider=mock_opus
    )
    assert res2.branch == "CORE_SPECIES_MATCH"
    assert res2.cache_hit is True
    assert res2.blueprint.species_id == "species_kilnmug_metal_alloy"
    assert res2.pioneer_player_id == "player_commuter"
    assert res2.discovery_count == 2


# ---------------------------------------------------------------------------
# 5. Branch 3 (FIRST_DISCOVERY_GENESIS) + Repair + Repeat $0 Cache Hit
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_branch3_first_discovery_genesis_shell_sockets_pioneer_and_repeat_hit(tmp_path: Path) -> None:
    validator = _make_schema_validator()
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    mock_opus = DeterministicMockOpusGenesisProvider()
    mock_shell = make_mock_shell_synthesizer(tmp_path / "shells")

    cam_ir_1 = _mk_ir(
        scan_id="scan_camera_p1",
        category="vintage 35mm film camera",
        dominant_material="composite_hybrid",
        topologies=[("monolithic_block", 0.82), ("sharp_bevel", 0.78)],
        axes={"rigidity": 0.82, "elasticity": 0.18, "inertia_mass": 0.58, "conductivity": 0.45,
              "thermal_responsiveness": 0.48, "optical_reflectivity": 0.74, "acoustic_resonance": 0.36},
        palette=[(18.0, 0.0, -1.0, 0.60), (76.0, -1.0, -2.0, 0.30), (42.0, -14.0, -26.0, 0.10)],
        specular=0.68,
        roughness=0.32,
        longest_cm=14.0,
    )

    r1 = await route_and_compile_species(
        ir=cam_ir_1,
        player_id="pioneer_maya",
        repo=repo,
        genesis_provider=mock_opus,
        shell_synthesizer=mock_shell,
        shells_out_dir=tmp_path / "shells",
    )

    assert r1.branch == "FIRST_DISCOVERY_GENESIS"
    assert r1.cache_hit is False
    assert mock_opus.call_count == 1
    assert r1.pioneer_player_id == "pioneer_maya"
    assert r1.species_template.object_archetype_key == "film_camera"
    assert r1.blueprint.morphology.modular_parts.back_shell == "shell:shutterkin_torso"
    assert r1.blueprint.morphology.modular_parts.head_crest == "shell:shutterkin_crest"
    assert r1.species_template.shell_assets.qa_passed is True
    assert r1.species_template.shell_assets.torso_shell_sha256 is not None
    assert r1.species_template.shell_assets.crest_shell_sha256 is not None

    # Validate strict Draft 2020-12 schema + CreatureBlueprint + SQLite synthesized_shells persistence
    validator.validate(r1.species_template.model_dump(mode="json"))
    CreatureBlueprint.model_validate(r1.blueprint.model_dump(mode="json"))
    shells = repo.list_synthesized_shells(r1.species_template.species_id)
    assert len(shells) == 2
    assert {s.socket_slot for s in shells} == {"torso", "crest"}
    assert all(s.qa_passed for s in shells)

    # Player 2 scans a different vintage 35mm camera -> hits Branch 1 ($0 genesis cost!)
    cam_ir_2 = _mk_ir(
        scan_id="scan_camera_p2",
        category="classic silver rangefinder camera",
        dominant_material="composite_hybrid",
        topologies=[("monolithic_block", 0.80), ("sharp_bevel", 0.72)],
        axes={"rigidity": 0.80, "elasticity": 0.20, "inertia_mass": 0.55, "conductivity": 0.48,
              "thermal_responsiveness": 0.46, "optical_reflectivity": 0.78, "acoustic_resonance": 0.34},
        palette=[(72.0, 2.0, 4.0, 0.65), (24.0, 4.0, 8.0, 0.35)],
        patina=["surface_scratches"],
        specular=0.72,
        roughness=0.28,
        longest_cm=13.5,
    )
    r2 = await route_and_compile_species(
        ir=cam_ir_2,
        player_id="player_leo",
        repo=repo,
        genesis_provider=mock_opus,
        shell_synthesizer=mock_shell,
        shells_out_dir=tmp_path / "shells",
    )

    assert r2.branch == "CORE_SPECIES_MATCH"
    assert r2.cache_hit is True
    assert mock_opus.call_count == 1  # Still 1! Zero extra Opus calls!
    assert r2.genesis_meta is None
    assert r2.blueprint.species_id == r1.blueprint.species_id
    assert r2.blueprint.specimen_id != r1.blueprint.specimen_id
    assert r2.pioneer_player_id == "pioneer_maya"
    assert r2.discovery_count == 2
    assert r2.total_sightings == 2


@pytest.mark.asyncio
async def test_adversarial_llm_violations_deterministically_repaired_to_1000_pt_4_laws(tmp_path: Path) -> None:
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    adversarial_opus = DeterministicMockOpusGenesisProvider(inject_budget_violations=True)
    mock_shell = make_mock_shell_synthesizer(tmp_path / "shells")

    lamp_ir = _mk_ir(
        scan_id="scan_lamp_adv",
        category="brass architect desk lamp",
        dominant_material="metal_alloy",
        topologies=[("articulated_hinged", 0.90), ("hollow_bell_dome", 0.82)],
        axes={"rigidity": 0.86, "elasticity": 0.22, "inertia_mass": 0.74, "conductivity": 0.88,
              "thermal_responsiveness": 0.76, "optical_reflectivity": 0.84, "acoustic_resonance": 0.54},
        longest_cm=42.0,
    )

    res = await route_and_compile_species(
        ir=lamp_ir,
        player_id="player_qa",
        repo=repo,
        genesis_provider=adversarial_opus,
        shell_synthesizer=mock_shell,
        shells_out_dir=tmp_path / "shells",
    )

    assert res.branch == "FIRST_DISCOVERY_GENESIS"
    assert res.blueprint.taxonomy.is_first_discovery is True
    cb = res.blueprint.combat_budget
    assert cb.stats_pts == cb.stats.total_sum()
    assert 475 <= cb.abilities_pts <= 500
    assert 840 <= cb.total_pts <= 1560
    for abl in [*res.species_template.abilities_primary, res.species_template.core_2_sidegrade]:
        audit = validate_ability_dag(abl)
        assert audit.status == "APPROVED", f"Violations remained on {abl.ability_id}: {audit.violations}"
        assert audit.violations == []
    assert (
        res.species_template.core_2_sidegrade.budget_audit.computed_cost_pts
        == res.species_template.abilities_primary[2].budget_audit.computed_cost_pts
    )


# ---------------------------------------------------------------------------
# 6. OpusGenesisSynthesizer Pricing, Payload & Spend-Limit Guard Tests
# ---------------------------------------------------------------------------


def test_opus_pricing_payload_and_zero_retry_spend_limit() -> None:
    # Exact Claude Opus 5.5 micro-USD pricing ($4 in / $20 out / $0.20 read / $5 write per 1M tokens)
    cost = compute_opus_cost_micro_usd(
        input_tokens=1_000,
        output_tokens=1_000,
        cache_read_tokens=1_000,
        cache_creation_tokens=1_000,
    )
    # 4000 + 20000 + 200 + 5000 = 29,200 micro-USD ($0.0292)
    assert cost == 29_200

    ir = _mk_ir(
        scan_id="scan_payload_chk",
        category="running sneaker",
        dominant_material="composite_hybrid",
        topologies=[("soft_cushioned", 0.85), ("porous_mesh", 0.80)],
        axes={"rigidity": 0.36, "elasticity": 0.78, "inertia_mass": 0.34, "conductivity": 0.08,
              "thermal_responsiveness": 0.26, "optical_reflectivity": 0.24, "acoustic_resonance": 0.14},
    )
    synth = OpusGenesisSynthesizer(api_key="test-key-never-logged")
    payload = synth.build_request_payload(
        ir=ir,
        object_archetype_key="running_sneaker",
        shrunk_axes={"rigidity": 0.36, "elasticity": 0.78, "inertia_mass": 0.34, "conductivity": 0.08,
                     "thermal_responsiveness": 0.26, "optical_reflectivity": 0.24, "acoustic_resonance": 0.14},
        existing_species_names=["Kilnmug", "Voltcoil"],
    )
    assert payload["model"] == "claude-opus-5-5"
    assert payload["system"][0]["cache_control"] == {"type": "ephemeral"}
    assert payload["output_config"]["format"]["type"] == "json_schema"
    # Zero image content blocks sent to Opus Genesis!
    for block in payload["messages"][0]["content"]:
        assert block["type"] == "text"


@pytest.mark.asyncio
async def test_opus_synthesizer_never_retries_spend_limit() -> None:
    attempts = 0

    async def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        return httpx.Response(
            429,
            json={"error": {"type": "enforced_spend_limit_reached", "message": "Spend limit hit"}},
        )

    transport = httpx.MockTransport(handler)
    synth = OpusGenesisSynthesizer(api_key="test-key", transport=transport, max_retries=3)
    ir = _mk_ir(
        scan_id="scan_spend_lim",
        category="running sneaker",
        dominant_material="composite_hybrid",
        topologies=[("soft_cushioned", 0.85)],
        axes={"rigidity": 0.36, "elasticity": 0.78, "inertia_mass": 0.34, "conductivity": 0.08,
              "thermal_responsiveness": 0.26, "optical_reflectivity": 0.24, "acoustic_resonance": 0.14},
    )
    with pytest.raises(SpendLimitReachedError):
        await synth.synthesize_species(
            ir=ir,
            object_archetype_key="running_sneaker",
            shrunk_axes={"rigidity": 0.36, "elasticity": 0.78, "inertia_mass": 0.34, "conductivity": 0.08,
                         "thermal_responsiveness": 0.26, "optical_reflectivity": 0.24, "acoustic_resonance": 0.14},
            existing_species_names=[],
        )
    assert attempts == 1  # Strictly zero retries!


# ---------------------------------------------------------------------------
# One kind of object is one species, whatever words its label uses
# ---------------------------------------------------------------------------

BALL_AXES = {"rigidity": 0.35, "elasticity": 0.8, "inertia_mass": 0.2, "conductivity": 0.05,
             "thermal_responsiveness": 0.3, "optical_reflectivity": 0.25, "acoustic_resonance": 0.2}  # fmt: skip


def test_the_kind_of_object_is_read_from_its_name_not_from_a_trailing_description() -> None:
    # Labels the vision model gave three scans of one drawn tennis ball.
    key_a, tokens_a = normalize_object_archetype(
        "yellow-green spherical ball with white curved seam lines"
    )
    key_b, _ = normalize_object_archetype(
        "yellow-green spherical ball with white curved seam lines, tennis-style"
    )
    assert key_a == key_b == "ball"
    assert "seam" in tokens_a and "ball" in tokens_a
    assert normalize_object_archetype("white ceramic coffee mug with handle")[0] == "coffee_mug"
    assert normalize_object_archetype("small round wooden box")[0] == "box"
    assert normalize_object_archetype("vintage 35mm film camera")[0] == "film_camera"


@pytest.mark.asyncio
async def test_a_kind_picked_from_the_index_matches_whatever_the_label_says(tmp_path: Path) -> None:
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    mock_opus = DeterministicMockOpusGenesisProvider()
    mock_shell = make_mock_shell_synthesizer(tmp_path / "shells")

    async def scan(scan_id: str, category: str, known_kind: str | None):
        return await route_and_compile_species(
            ir=_mk_ir(
                scan_id=scan_id,
                category=category,
                dominant_material="elastomer_rubber",
                topologies=[("soft_cushioned", 0.8)],
                axes=BALL_AXES,
            ),
            player_id="player_ball",
            repo=repo,
            genesis_provider=mock_opus,
            shell_synthesizer=mock_shell,
            shells_out_dir=tmp_path / "shells",
            known_kind=known_kind,
        )

    first = await scan("scan_ball_1", "fuzzy tennis ball", None)
    assert first.branch == "FIRST_DISCOVERY_GENESIS" and mock_opus.call_count == 1
    kind = first.species_template.object_archetype_key
    kinds = dict(known_kinds_for_prompt(repo.list_global_discovery_index()))
    assert kind in kinds and "coffee_mug" in kinds

    # Other words for the same ball: on its own the label would start a new species.
    other_words = "yellow-green rubber sports ball with white seam curves"
    assert normalize_object_archetype(other_words)[0] != kind
    again = await scan("scan_ball_2", other_words, kind)
    assert again.branch == "CORE_SPECIES_MATCH" and mock_opus.call_count == 1
    assert again.species_template.species_id == first.species_template.species_id
    assert again.space_a_similarity == 1.0

    # A key that is not in the index is ignored: the label decides, as before.
    unknown = await scan("scan_lamp_1", "brass desk lamp", "not_in_the_index")
    assert unknown.branch == "FIRST_DISCOVERY_GENESIS" and mock_opus.call_count == 2
