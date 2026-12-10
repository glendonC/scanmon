"""Deterministic Scanmon Domain Compiler (PhysicalIR -> Taxonomy -> Blueprint -> Shader Uniforms).

Conforms strictly to core spec, core spec, core spec, core spec, and core spec:
  1. Empirical Bayes Shrinkage: w(c) = clamp((c - 0.20) / 0.65, 0.0, 1.0) + acoustic cavity gate.
  2. 4-Tier Taxonomy Projection: 6 Living Rigs x 8 Chassis Forms -> Orders -> 6 Canonical Launch Species.
  3. Deterministic ir_to_shader_uniforms mapper (CIELAB -> OKLCH-safe sRGB, 4 static Godot variants, 0 pixels).
  4. Horizontal Personal Identity & zero-pixel Origin Swatch Card.
  5. Fixed 1000-pt Power Budget (350 Stats + 150 Passive + 475-500 Abilities), deterministic zero-sum
     micro-drift (<= +/-8%, net 0 pts), and 0.0% combat power bonus from discovery rarity.
"""

from __future__ import annotations

import hashlib
import math
import re
from dataclasses import dataclass

from scanmon_gateway.domain.ability_validator import audit_and_attach
from scanmon_gateway.domain.color_math import (
    cielab_to_oklch_bounded_srgb,
    srgb_to_hex,
)
from scanmon_gateway.domain.taxonomy import (
    EVOLUTION_STAGES,
    RARITY_POWER_TIERS,
    apply_evolution_stage_to_blueprint,
    classify_intrinsic_object_rarity,
    compute_evolution_xp_cost,
    resolve_rarity_passive,
    scale_base_stats_for_tier,
)
from scanmon_gateway.domain.models import (
    AXIS_NAMES,
    AbilityBudgetAudit,
    AbilityDAG,
    AbilityEnvelope,
    AbilityGraph,
    AbilityNode,
    AbilityTargeting,
    AbilityTelegraph,
    AbilityTimingTicks,
    AudioTimbre,
    Blendshapes,
    ChassisForm,
    CombatBudget,
    CombatStats,
    CreatureBlueprint,
    CreatureMorphology,
    CreatureTaxonomy,
    DiscoveryRarityTier,
    M1PlayableRig,
    MatchZone,
    MaterialFamily,
    ModularParts,
    OriginSwatchCard,
    PersonalIdentity,
    PhysicalChannel,
    PhysicalIR,
    RigArchetype,
    ShaderUniforms,
    ShaderVariant,
    Temperament,
    TopologyTag,
    TransientKind,
    VfxProfile,
    VfxRecipe,
    VoiceTimbre,
)

COMPILER_VERSION = "scanmon.compiler.v1"

# Observable cavity/instrument topology tags required to unlock strong acoustic_resonance
ACOUSTIC_CAVITY_TAGS: frozenset[TopologyTag] = frozenset(
    {"hollow_vessel", "hollow_bell_dome", "stringed"}
)
ACOUSTIC_GATE_MAX_WITHOUT_CAVITY = 0.45
ACOUSTIC_TAG_MIN_CONFIDENCE = 0.35

# ---------------------------------------------------------------------------
# 6 Canonical Living Rigs x 8 Taxonomic Chassis Forms -> Orders
# ---------------------------------------------------------------------------

ALL_LIVING_RIGS: tuple[RigArchetype, ...] = (
    "biped_hopper",
    "quadruped",
    "avian_winged",
    "serpentine",
    "arachnid_multi",
    "floating_construct",
)

ALL_CHASSIS_FORMS: tuple[ChassisForm, ...] = (
    "VESSEL",
    "COIL",
    "PRISM",
    "RESONATOR",
    "VANE",
    "ARTICULON",
    "BULWARK",
    "DAMPER",
)


def resolve_m1_playable_rig(rig: RigArchetype) -> M1PlayableRig:
    """Map any of the 6 canonical living rigs cleanly onto the 3 Milestone 1 playable Godot rigs."""
    if rig == "floating_construct":
        return "floating_construct"
    if rig in ("biped_hopper", "avian_winged"):
        return "biped_hopper"
    return "quadruped"


@dataclass(frozen=True, slots=True)
class TaxonomicOrderSpec:
    order_id: str
    chassis_form: ChassisForm
    default_rig: RigArchetype
    topology_tags: frozenset[TopologyTag]
    preferred_materials: frozenset[MaterialFamily]
    axis_priors: dict[str, float]


TAXONOMIC_ORDERS: dict[ChassisForm, TaxonomicOrderSpec] = {
    "VESSEL": TaxonomicOrderSpec(
        order_id="order_kiln_vessels",
        chassis_form="VESSEL",
        default_rig="biped_hopper",
        topology_tags=frozenset({"hollow_vessel", "looped_handle"}),
        preferred_materials=frozenset({"ceramic_mineral", "glass_crystalline", "polymer_plastic"}),
        axis_priors={
            "rigidity": 0.82,
            "elasticity": 0.12,
            "inertia_mass": 0.62,
            "conductivity": 0.10,
            "thermal_responsiveness": 0.72,
            "optical_reflectivity": 0.44,
            "acoustic_resonance": 0.58,
        },
    ),
    "COIL": TaxonomicOrderSpec(
        order_id="order_voltaic_coils",
        chassis_form="COIL",
        default_rig="quadruped",
        topology_tags=frozenset({"helical_coiled", "elongated_filament"}),
        preferred_materials=frozenset({"metal_alloy", "elastomer_rubber"}),
        axis_priors={
            "rigidity": 0.65,
            "elasticity": 0.85,
            "inertia_mass": 0.48,
            "conductivity": 0.92,
            "thermal_responsiveness": 0.56,
            "optical_reflectivity": 0.68,
            "acoustic_resonance": 0.36,
        },
    ),
    "PRISM": TaxonomicOrderSpec(
        order_id="order_prismatic_facets",
        chassis_form="PRISM",
        default_rig="floating_construct",
        topology_tags=frozenset({"faceted_polyhedron", "sharp_bevel"}),
        preferred_materials=frozenset({"glass_crystalline", "ceramic_mineral"}),
        axis_priors={
            "rigidity": 0.78,
            "elasticity": 0.08,
            "inertia_mass": 0.42,
            "conductivity": 0.12,
            "thermal_responsiveness": 0.48,
            "optical_reflectivity": 0.94,
            "acoustic_resonance": 0.42,
        },
    ),
    "RESONATOR": TaxonomicOrderSpec(
        order_id="order_harmonic_resonators",
        chassis_form="RESONATOR",
        default_rig="biped_hopper",
        topology_tags=frozenset({"hollow_bell_dome", "stringed"}),
        preferred_materials=frozenset({"metal_alloy", "organic_fibrous"}),
        axis_priors={
            "rigidity": 0.84,
            "elasticity": 0.26,
            "inertia_mass": 0.56,
            "conductivity": 0.80,
            "thermal_responsiveness": 0.50,
            "optical_reflectivity": 0.74,
            "acoustic_resonance": 0.95,
        },
    ),
    "VANE": TaxonomicOrderSpec(
        order_id="order_aero_vanes",
        chassis_form="VANE",
        default_rig="avian_winged",
        topology_tags=frozenset({"aerodynamic_vane"}),
        preferred_materials=frozenset({"composite_hybrid", "polymer_plastic", "metal_alloy"}),
        axis_priors={
            "rigidity": 0.60,
            "elasticity": 0.48,
            "inertia_mass": 0.30,
            "conductivity": 0.35,
            "thermal_responsiveness": 0.42,
            "optical_reflectivity": 0.55,
            "acoustic_resonance": 0.34,
        },
    ),
    "ARTICULON": TaxonomicOrderSpec(
        order_id="order_hinged_articulons",
        chassis_form="ARTICULON",
        default_rig="arachnid_multi",
        topology_tags=frozenset({"articulated_hinged"}),
        preferred_materials=frozenset({"metal_alloy", "composite_hybrid", "polymer_plastic"}),
        axis_priors={
            "rigidity": 0.76,
            "elasticity": 0.42,
            "inertia_mass": 0.52,
            "conductivity": 0.62,
            "thermal_responsiveness": 0.45,
            "optical_reflectivity": 0.52,
            "acoustic_resonance": 0.32,
        },
    ),
    "BULWARK": TaxonomicOrderSpec(
        order_id="order_monolith_bulwarks",
        chassis_form="BULWARK",
        default_rig="quadruped",
        topology_tags=frozenset({"monolithic_block"}),
        preferred_materials=frozenset({"ceramic_mineral", "composite_hybrid"}),
        axis_priors={
            "rigidity": 0.95,
            "elasticity": 0.05,
            "inertia_mass": 0.94,
            "conductivity": 0.14,
            "thermal_responsiveness": 0.38,
            "optical_reflectivity": 0.20,
            "acoustic_resonance": 0.24,
        },
    ),
    "DAMPER": TaxonomicOrderSpec(
        order_id="order_fibrous_dampers",
        chassis_form="DAMPER",
        default_rig="quadruped",
        topology_tags=frozenset({"soft_cushioned", "porous_mesh"}),
        preferred_materials=frozenset({"organic_fibrous", "elastomer_rubber"}),
        axis_priors={
            "rigidity": 0.12,
            "elasticity": 0.76,
            "inertia_mass": 0.24,
            "conductivity": 0.06,
            "thermal_responsiveness": 0.22,
            "optical_reflectivity": 0.10,
            "acoustic_resonance": 0.08,
        },
    ),
}


# ---------------------------------------------------------------------------
# 6 Canonical Launch Species Templates (M1)
# ---------------------------------------------------------------------------


def _placeholder_audit() -> AbilityBudgetAudit:
    return AbilityBudgetAudit(
        computed_cost_pts=1,
        validator_version="pending",
        status="APPROVED",
        violations=[],
    )


_CHANNEL_VFX_PALETTES: dict[PhysicalChannel, list[str]] = {
    "Thermal": ["#FF6B2B", "#FFB347", "#FFF0C2"],
    "Electric": ["#38BDF8", "#7DD3FC", "#E0F2FE"],
    "Fluid": ["#0EA5E9", "#67E8F9", "#E0F7FA"],
    "Acoustic": ["#EAB308", "#FDE047", "#FEF9C3"],
    "Optical": ["#F8FAFC", "#A5F3FC", "#F472B6"],
    "Kinetic": ["#D97706", "#F59E0B", "#FEF3C7"],
}


def compile_default_vfx_recipe(ability: AbilityDAG) -> VfxRecipe:
    """Deterministically compile a rich parameterized VfxRecipe from any AbilityDAG."""
    primary_ch: PhysicalChannel = ability.channel_tags[0]
    secondary_ch: PhysicalChannel | None = (
        ability.channel_tags[1] if len(ability.channel_tags) > 1 else None
    )
    mode = ability.envelope.targeting.mode
    prims = [n.primitive for n in ability.dag.nodes]

    # Choose expressive geometry profile based on targeting, primitives, and channel
    profile: VfxProfile
    if mode == "line_projectile":
        profile = "beam" if primary_ch in ("Optical", "Electric") else "orb_volley"
    elif mode == "cone_ground":
        profile = "cone_sweep"
    elif mode == "point_aoe":
        if "FieldZone" in prims or "SurfaceAlter" in prims:
            profile = "ground_geyser" if primary_ch in ("Thermal", "Fluid", "Kinetic") else "shock_ring"
        else:
            profile = "shock_ring"
    elif mode == "dash_vector":
        profile = "orbit_shards" if primary_ch in ("Optical", "Electric", "Acoustic") else "cone_sweep"
    elif mode == "self":
        profile = "orbit_shards"
    else:  # melee_arc
        if "Barrier" in prims or "Absorb" in prims or "Redirect" in prims:
            profile = "orbit_shards"
        elif primary_ch == "Acoustic":
            profile = "shock_ring"
        else:
            profile = "cone_sweep"

    base_pal = list(_CHANNEL_VFX_PALETTES.get(primary_ch, _CHANNEL_VFX_PALETTES["Kinetic"]))
    if secondary_ch is not None and secondary_ch in _CHANNEL_VFX_PALETTES:
        sec_pal = _CHANNEL_VFX_PALETTES[secondary_ch]
        palette = [base_pal[0], sec_pal[0], base_pal[2]]
    else:
        palette = base_pal

    total_mag = sum(n.magnitude_milli for n in ability.dag.nodes)
    slot_scale = {"basic": 0.85, "core_1": 1.15, "core_2": 1.10, "signature": 1.55}[ability.slot]
    radius_boost = min(0.45, ability.envelope.targeting.radius_mm / 8000.0)
    scale = round(max(0.5, min(2.5, slot_scale + radius_boost)), 2)

    density = round(
        max(0.15, min(1.0, 0.35 + 0.12 * len(ability.dag.nodes) + (0.20 if ability.slot == "signature" else 0.0))),
        2,
    )

    if ability.slot == "signature" or total_mag >= 6000:
        hit_stop_ms = 68
    elif total_mag >= 4200:
        hit_stop_ms = 44
    elif ability.slot == "basic":
        hit_stop_ms = 24
    else:
        hit_stop_ms = 36

    return VfxRecipe(
        profile=profile,
        palette_hex=palette,
        scale=scale,
        trail_density=density,
        hit_stop_ms=hit_stop_ms,
    )


def compile_default_audio_timbre(
    *,
    species_id: str,
    dominant_material: MaterialFamily,
    axes: dict[str, float],
    chassis_form: ChassisForm = "VESSEL",
) -> AudioTimbre:
    """Deterministically compile a parametric AudioTimbre for dynamic runtime synthesis."""
    digest = hashlib.sha256(f"{species_id}:{dominant_material}:{chassis_form}".encode("utf-8")).digest()
    jitter = (digest[0] / 255.0) - 0.5  # [-0.5, +0.5]
    mass = float(axes.get("inertia_mass", 0.5))
    res = float(axes.get("acoustic_resonance", 0.5))
    elas = float(axes.get("elasticity", 0.4))
    rig = float(axes.get("rigidity", 0.6))

    material_presets: dict[MaterialFamily, tuple[float, list[float], float, float, TransientKind]] = {
        "ceramic_mineral": (420.0, [1.0, 2.38, 3.92, 5.45], 6.0, 280.0, "ceramic_tap"),
        "metal_alloy": (520.0, [1.0, 2.76, 5.40, 7.12], 4.0, 420.0, "metal_ring"),
        "glass_crystalline": (680.0, [1.0, 2.04, 3.65, 5.92], 5.0, 480.0, "glass_ping"),
        "organic_fibrous": (290.0, [1.0, 1.98, 3.04], 16.0, 210.0, "wood_knock" if rig >= 0.45 else "felt_puff"),
        "elastomer_rubber": (260.0, [1.0, 1.62, 2.48, 3.40], 10.0, 260.0, "spring_twang"),
        "polymer_plastic": (370.0, [1.0, 2.15, 3.45], 7.0, 200.0, "mechanical_click"),
        "composite_hybrid": (440.0, [1.0, 2.24, 3.80, 5.10], 8.0, 310.0, "mechanical_click"),
    }
    base_f, ratios, atk_ms, dec_ms, transient = material_presets.get(
        dominant_material, material_presets["composite_hybrid"]
    )
    if chassis_form == "COIL":
        transient = "spring_twang"
    elif chassis_form == "RESONATOR" and dominant_material == "metal_alloy":
        transient = "metal_ring"

    # Heavier mass pitches lower; higher elasticity adds cheerful chirp inflection
    freq = round(max(130.0, min(1120.0, base_f * (1.24 - 0.48 * mass) * (1.0 + 0.14 * jitter))), 1)
    q = round(max(1.5, min(22.0, 3.0 + 16.0 * res)), 2)
    decay = round(max(80.0, min(840.0, dec_ms * (0.72 + 0.65 * res))), 1)
    chirp = round(max(-10.0, min(10.0, (elas - 0.35) * 9.0 + jitter * 4.0)), 2)
    tweaked_ratios = [
        round(1.0 if idx == 0 else max(1.1, min(8.8, r + (digest[idx + 1] / 255.0 - 0.5) * 0.18)), 3)
        for idx, r in enumerate(ratios)
    ]

    return AudioTimbre(
        base_freq_hz=freq,
        harmonic_ratios=tweaked_ratios,
        attack_ms=round(max(2.0, min(70.0, atk_ms)), 1),
        decay_ms=decay,
        resonance_q=q,
        chirp_semitones=chirp,
        transient_kind=transient,
    )


def _mk_ability(
    *,
    ability_id: str,
    slot: str,
    display_name: str,
    channel_tags: list[str],
    targeting: dict,
    timing: dict,
    telegraph: dict,
    stamina_cost: int,
    bypass_channels: list[str],
    nodes: list[dict],
    vfx_recipe: VfxRecipe | None = None,
) -> AbilityDAG:
    root_nodes = [n["id"] for n in nodes if n.get("parent_id") is None]
    raw = AbilityDAG(
        ability_id=ability_id,
        slot=slot,  # type: ignore[arg-type]
        display_name=display_name,
        channel_tags=channel_tags,  # type: ignore[arg-type]
        envelope=AbilityEnvelope(
            targeting=AbilityTargeting(**targeting),
            timing_ticks=AbilityTimingTicks(**timing),
            telegraph=AbilityTelegraph(**telegraph),
            stamina_cost=stamina_cost,
            bypass_channels=bypass_channels,  # type: ignore[arg-type]
        ),
        dag=AbilityGraph(
            root_nodes=root_nodes,
            nodes=[AbilityNode(**n) for n in nodes],
        ),
        budget_audit=_placeholder_audit(),
        vfx_recipe=vfx_recipe,
    )
    if raw.vfx_recipe is None:
        raw = raw.model_copy(update={"vfx_recipe": compile_default_vfx_recipe(raw)})
    audited = audit_and_attach(raw)
    if audited.budget_audit.status != "APPROVED":
        raise ValueError(
            f"Canonical species ability {ability_id} failed audit: {audited.budget_audit.violations}"
        )
    return audited


@dataclass(frozen=True, slots=True)
class SpeciesTemplate:
    species_id: str
    display_name: str
    rig_archetype: RigArchetype
    chassis_form: ChassisForm
    taxonomic_order: str
    dominant_material: MaterialFamily
    preferred_topologies: frozenset[TopologyTag]
    centroid_axes: dict[str, float]
    base_stats: tuple[int, int, int, int, int]  # coherence, poise, speed, recovery, capacity (sum=350)
    passive_id: str
    base_height_m: float
    modular_parts: ModularParts
    abilities_primary: tuple[AbilityDAG, AbilityDAG, AbilityDAG, AbilityDAG]
    # Horizontal identity sidegrade for core_2 (exact same cost pts => 0% P2W variance)
    core_2_sidegrade: AbilityDAG
    contour_kind: str


def _build_species_catalog() -> dict[str, SpeciesTemplate]:
    # 1. Kilnmug - ceramic mug / VESSEL / biped_hopper
    kilnmug_abilities = (
        _mk_ability(
            ability_id="abl_kilnmug_rim_bash",
            slot="basic",
            display_name="Rim Bash",
            channel_tags=["Kinetic"],
            targeting={"mode": "melee_arc", "range_mm": 2400, "radius_mm": 1200, "arc_deg": 120},
            timing={"windup": 10, "active": 6, "recovery": 12, "cooldown": 45},
            telegraph={"visual_cue": "glaze_rim_tilt", "audio_cue": "ceramic_clack", "min_telegraph_ticks": 8},
            stamina_cost=12,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Impulse",
                    "channel": "Kinetic",
                    "magnitude_milli": 3400,
                    "displacement_mm": 1800,
                    "duration_ticks": 6,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Thermal",
                    "magnitude_milli": 1400,
                    "displacement_mm": 0,
                    "duration_ticks": 6,
                    "trigger_condition": "TARGET_BRITTLE",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_kilnmug_scald_splash",
            slot="core_1",
            display_name="Scald Pour",
            channel_tags=["Fluid", "Thermal"],
            targeting={"mode": "cone_ground", "range_mm": 5500, "radius_mm": 2500, "arc_deg": 90},
            timing={"windup": 16, "active": 10, "recovery": 14, "cooldown": 150},
            telegraph={"visual_cue": "steam_brim_rise", "audio_cue": "kettle_hiss", "min_telegraph_ticks": 14},
            stamina_cost=24,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "SurfaceAlter",
                    "channel": "Fluid",
                    "magnitude_milli": 1800,
                    "displacement_mm": 500,
                    "duration_ticks": 180,
                    "surface_tag": "Wet",
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Thermal",
                    "magnitude_milli": 3200,
                    "displacement_mm": 0,
                    "duration_ticks": 120,
                    "trigger_condition": "SURFACE_WET",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_kilnmug_handle_hop",
            slot="core_2",
            display_name="Handle Vault",
            channel_tags=["Kinetic"],
            targeting={"mode": "dash_vector", "range_mm": 4000, "radius_mm": 1200, "arc_deg": 60},
            timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 160},
            telegraph={"visual_cue": "ceramic_crouch_spring", "audio_cue": "clay_thump", "min_telegraph_ticks": 10},
            stamina_cost=20,
            bypass_channels=["Acoustic"],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "DashMod",
                    "channel": "Kinetic",
                    "magnitude_milli": 2000,
                    "displacement_mm": 3800,
                    "duration_ticks": 10,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Kinetic",
                    "magnitude_milli": 2200,
                    "displacement_mm": 2200,
                    "duration_ticks": 8,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_kilnmug_kiln_surge",
            slot="signature",
            display_name="Kiln Surge",
            channel_tags=["Thermal", "Fluid"],
            targeting={"mode": "point_aoe", "range_mm": 6000, "radius_mm": 3500, "arc_deg": 360},
            timing={"windup": 24, "active": 14, "recovery": 18, "cooldown": 270},
            telegraph={"visual_cue": "glaze_core_glow", "audio_cue": "kiln_rumble", "min_telegraph_ticks": 20},
            stamina_cost=36,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Thermal",
                    "magnitude_milli": 4800,
                    "displacement_mm": 2000,
                    "duration_ticks": 150,
                    "surface_tag": "Superheated",
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Fluid",
                    "magnitude_milli": 3200,
                    "displacement_mm": 2600,
                    "duration_ticks": 12,
                    "trigger_condition": "THERMAL_SHOCK_DELTA",
                },
            ],
        ),
    )
    kilnmug_sidegrade = _mk_ability(
        ability_id="abl_kilnmug_steam_hop",
        slot="core_2",
        display_name="Steam Skim",
        channel_tags=["Thermal", "Kinetic"],
        targeting={"mode": "dash_vector", "range_mm": 4000, "radius_mm": 1200, "arc_deg": 60},
        timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 160},
        telegraph={"visual_cue": "brim_steam_vent", "audio_cue": "steam_puff", "min_telegraph_ticks": 10},
        stamina_cost=20,
        bypass_channels=["Acoustic"],
        nodes=[
            {
                "id": "n1",
                "primitive": "DashMod",
                "channel": "Kinetic",
                "magnitude_milli": 2000,
                "displacement_mm": 3800,
                "duration_ticks": 10,
            },
            {
                "id": "n2",
                "parent_id": "n1",
                "primitive": "Impulse",
                "channel": "Thermal",
                "magnitude_milli": 2200,
                "displacement_mm": 2200,
                "duration_ticks": 8,
                "trigger_condition": "ALWAYS",
            },
        ],
    )

    # 2. Voltcoil - coiled metal spring / COIL / quadruped
    voltcoil_abilities = (
        _mk_ability(
            ability_id="abl_voltcoil_spark_snap",
            slot="basic",
            display_name="Spark Snap",
            channel_tags=["Electric", "Kinetic"],
            targeting={"mode": "melee_arc", "range_mm": 2800, "radius_mm": 1400, "arc_deg": 120},
            timing={"windup": 10, "active": 6, "recovery": 12, "cooldown": 45},
            telegraph={"visual_cue": "coil_compress_flash", "audio_cue": "spring_zapp", "min_telegraph_ticks": 8},
            stamina_cost=12,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Impulse",
                    "channel": "Electric",
                    "magnitude_milli": 3300,
                    "displacement_mm": 1500,
                    "duration_ticks": 6,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Electric",
                    "magnitude_milli": 1600,
                    "displacement_mm": 500,
                    "duration_ticks": 6,
                    "trigger_condition": "TARGET_WET",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_voltcoil_arc_lance",
            slot="core_1",
            display_name="Arc Lance",
            channel_tags=["Electric"],
            targeting={"mode": "line_projectile", "range_mm": 9000, "radius_mm": 900, "arc_deg": 30},
            timing={"windup": 14, "active": 8, "recovery": 14, "cooldown": 140},
            telegraph={"visual_cue": "helix_charge_ring", "audio_cue": "capacitor_whine", "min_telegraph_ticks": 12},
            stamina_cost=24,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Projectile",
                    "channel": "Electric",
                    "magnitude_milli": 3500,
                    "displacement_mm": 1200,
                    "duration_ticks": 20,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "SurfaceAlter",
                    "channel": "Electric",
                    "magnitude_milli": 1600,
                    "displacement_mm": 0,
                    "duration_ticks": 150,
                    "surface_tag": "Electrified",
                    "trigger_condition": "SURFACE_WET",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_voltcoil_spring_bound",
            slot="core_2",
            display_name="Spring Bound",
            channel_tags=["Kinetic", "Electric"],
            targeting={"mode": "dash_vector", "range_mm": 5000, "radius_mm": 1200, "arc_deg": 45},
            timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 150},
            telegraph={"visual_cue": "coil_crouch_arc", "audio_cue": "steel_twang", "min_telegraph_ticks": 10},
            stamina_cost=20,
            bypass_channels=["Fluid"],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "DashMod",
                    "channel": "Kinetic",
                    "magnitude_milli": 1900,
                    "displacement_mm": 3800,
                    "duration_ticks": 10,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Electric",
                    "magnitude_milli": 2200,
                    "displacement_mm": 1800,
                    "duration_ticks": 8,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_voltcoil_galvanic_discharge",
            slot="signature",
            display_name="Galvanic Discharge",
            channel_tags=["Electric"],
            targeting={"mode": "point_aoe", "range_mm": 6500, "radius_mm": 3500, "arc_deg": 360},
            timing={"windup": 24, "active": 12, "recovery": 18, "cooldown": 270},
            telegraph={"visual_cue": "corona_helix_flare", "audio_cue": "tesla_crack", "min_telegraph_ticks": 20},
            stamina_cost=36,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Electric",
                    "magnitude_milli": 4800,
                    "displacement_mm": 2200,
                    "duration_ticks": 120,
                    "surface_tag": "Electrified",
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Electric",
                    "magnitude_milli": 3400,
                    "displacement_mm": 2400,
                    "duration_ticks": 12,
                    "trigger_condition": "TARGET_CONDUCTIVE",
                },
            ],
        ),
    )
    voltcoil_sidegrade = _mk_ability(
        ability_id="abl_voltcoil_magnetic_vault",
        slot="core_2",
        display_name="Magnetic Vault",
        channel_tags=["Electric", "Kinetic"],
        targeting={"mode": "dash_vector", "range_mm": 5000, "radius_mm": 1200, "arc_deg": 45},
        timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 150},
        telegraph={"visual_cue": "ferrous_pull_glint", "audio_cue": "magnet_snap", "min_telegraph_ticks": 10},
        stamina_cost=20,
        bypass_channels=["Fluid"],
        nodes=[
            {
                "id": "n1",
                "primitive": "DashMod",
                "channel": "Electric",
                "magnitude_milli": 1900,
                "displacement_mm": 3800,
                "duration_ticks": 10,
            },
            {
                "id": "n2",
                "parent_id": "n1",
                "primitive": "Impulse",
                "channel": "Kinetic",
                "magnitude_milli": 2200,
                "displacement_mm": 1800,
                "duration_ticks": 8,
                "trigger_condition": "ALWAYS",
            },
        ],
    )

    # 3. Lumenfacet - glass prism / PRISM / floating_construct
    lumenfacet_abilities = (
        _mk_ability(
            ability_id="abl_lumenfacet_glint_beam",
            slot="basic",
            display_name="Glint Beam",
            channel_tags=["Optical"],
            targeting={"mode": "line_projectile", "range_mm": 7500, "radius_mm": 600, "arc_deg": 20},
            timing={"windup": 10, "active": 6, "recovery": 12, "cooldown": 45},
            telegraph={"visual_cue": "facet_focus_flash", "audio_cue": "crystal_tink", "min_telegraph_ticks": 8},
            stamina_cost=12,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Projectile",
                    "channel": "Optical",
                    "magnitude_milli": 3200,
                    "displacement_mm": 800,
                    "duration_ticks": 16,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Thermal",
                    "magnitude_milli": 1500,
                    "displacement_mm": 0,
                    "duration_ticks": 8,
                    "trigger_condition": "TARGET_PRIMED",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_lumenfacet_caustic_patch",
            slot="core_1",
            display_name="Caustic Patch",
            channel_tags=["Optical", "Thermal"],
            targeting={"mode": "point_aoe", "range_mm": 7000, "radius_mm": 2500, "arc_deg": 360},
            timing={"windup": 16, "active": 10, "recovery": 14, "cooldown": 150},
            telegraph={"visual_cue": "prism_caustic_ring", "audio_cue": "glass_hum", "min_telegraph_ticks": 14},
            stamina_cost=24,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "SurfaceAlter",
                    "channel": "Optical",
                    "magnitude_milli": 1800,
                    "displacement_mm": 0,
                    "duration_ticks": 180,
                    "surface_tag": "Reflective",
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Thermal",
                    "magnitude_milli": 2200,
                    "displacement_mm": 0,
                    "duration_ticks": 120,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_lumenfacet_refract_glide",
            slot="core_2",
            display_name="Refract Glide",
            channel_tags=["Optical"],
            targeting={"mode": "dash_vector", "range_mm": 4800, "radius_mm": 1200, "arc_deg": 60},
            timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 155},
            telegraph={"visual_cue": "spectral_split_blur", "audio_cue": "prism_shimmer", "min_telegraph_ticks": 10},
            stamina_cost=20,
            bypass_channels=["Acoustic"],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "DashMod",
                    "channel": "Optical",
                    "magnitude_milli": 1800,
                    "displacement_mm": 3800,
                    "duration_ticks": 10,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Projectile",
                    "channel": "Optical",
                    "magnitude_milli": 2200,
                    "displacement_mm": 1000,
                    "duration_ticks": 14,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_lumenfacet_solar_lens",
            slot="signature",
            display_name="Solar Lens",
            channel_tags=["Optical", "Thermal"],
            targeting={"mode": "cone_ground", "range_mm": 8000, "radius_mm": 3000, "arc_deg": 75},
            timing={"windup": 24, "active": 14, "recovery": 18, "cooldown": 270},
            telegraph={"visual_cue": "triple_prism_align", "audio_cue": "crystal_crescendo", "min_telegraph_ticks": 20},
            stamina_cost=36,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Projectile",
                    "channel": "Optical",
                    "magnitude_milli": 4800,
                    "displacement_mm": 1600,
                    "duration_ticks": 20,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Thermal",
                    "magnitude_milli": 3000,
                    "displacement_mm": 0,
                    "duration_ticks": 120,
                    "surface_tag": "Superheated",
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
    )
    lumenfacet_sidegrade = _mk_ability(
        ability_id="abl_lumenfacet_mirror_slip",
        slot="core_2",
        display_name="Mirror Slip",
        channel_tags=["Optical"],
        targeting={"mode": "dash_vector", "range_mm": 4800, "radius_mm": 1200, "arc_deg": 60},
        timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 155},
        telegraph={"visual_cue": "mirror_edge_flash", "audio_cue": "glass_chime", "min_telegraph_ticks": 10},
        stamina_cost=20,
        bypass_channels=["Kinetic"],
        nodes=[
            {
                "id": "n1",
                "primitive": "DashMod",
                "channel": "Optical",
                "magnitude_milli": 1800,
                "displacement_mm": 3800,
                "duration_ticks": 10,
            },
            {
                "id": "n2",
                "parent_id": "n1",
                "primitive": "Projectile",
                "channel": "Optical",
                "magnitude_milli": 2200,
                "displacement_mm": 1000,
                "duration_ticks": 14,
                "trigger_condition": "ALWAYS",
            },
        ],
    )

    # 4. Chimebell - brass bell / RESONATOR / biped_hopper
    chimebell_abilities = (
        _mk_ability(
            ability_id="abl_chimebell_clapper_peal",
            slot="basic",
            display_name="Clapper Peal",
            channel_tags=["Acoustic", "Kinetic"],
            targeting={"mode": "melee_arc", "range_mm": 2800, "radius_mm": 1600, "arc_deg": 140},
            timing={"windup": 10, "active": 6, "recovery": 12, "cooldown": 45},
            telegraph={"visual_cue": "dome_swing_back", "audio_cue": "brass_tap", "min_telegraph_ticks": 8},
            stamina_cost=12,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Impulse",
                    "channel": "Acoustic",
                    "magnitude_milli": 3200,
                    "displacement_mm": 1800,
                    "duration_ticks": 8,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Acoustic",
                    "magnitude_milli": 1600,
                    "displacement_mm": 1200,
                    "duration_ticks": 6,
                    "trigger_condition": "TARGET_BRITTLE",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_chimebell_harmonic_ring",
            slot="core_1",
            display_name="Harmonic Ring",
            channel_tags=["Acoustic"],
            targeting={"mode": "point_aoe", "range_mm": 5500, "radius_mm": 3000, "arc_deg": 360},
            timing={"windup": 16, "active": 10, "recovery": 14, "cooldown": 150},
            telegraph={"visual_cue": "bronze_ripple_halo", "audio_cue": "bell_swell", "min_telegraph_ticks": 14},
            stamina_cost=24,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Acoustic",
                    "magnitude_milli": 3100,
                    "displacement_mm": 1800,
                    "duration_ticks": 120,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Electric",
                    "magnitude_milli": 1800,
                    "displacement_mm": 0,
                    "duration_ticks": 8,
                    "trigger_condition": "SURFACE_METALLIC",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_chimebell_cadence_hop",
            slot="core_2",
            display_name="Cadence Hop",
            channel_tags=["Acoustic", "Kinetic"],
            targeting={"mode": "dash_vector", "range_mm": 4200, "radius_mm": 1400, "arc_deg": 90},
            timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 150},
            telegraph={"visual_cue": "bell_lip_compress", "audio_cue": "chime_ping", "min_telegraph_ticks": 10},
            stamina_cost=20,
            bypass_channels=["Thermal"],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "DashMod",
                    "channel": "Kinetic",
                    "magnitude_milli": 1800,
                    "displacement_mm": 3600,
                    "duration_ticks": 10,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Acoustic",
                    "magnitude_milli": 2200,
                    "displacement_mm": 2000,
                    "duration_ticks": 8,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_chimebell_cathedral_toll",
            slot="signature",
            display_name="Cathedral Toll",
            channel_tags=["Acoustic"],
            targeting={"mode": "point_aoe", "range_mm": 6000, "radius_mm": 4000, "arc_deg": 360},
            timing={"windup": 26, "active": 12, "recovery": 20, "cooldown": 270},
            telegraph={"visual_cue": "golden_sonic_crown", "audio_cue": "deep_bronze_toll", "min_telegraph_ticks": 22},
            stamina_cost=38,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Acoustic",
                    "magnitude_milli": 4200,
                    "displacement_mm": 3200,
                    "duration_ticks": 90,
                    "applies_hard_cc": True,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Acoustic",
                    "magnitude_milli": 2600,
                    "displacement_mm": 2400,
                    "duration_ticks": 10,
                    "trigger_condition": "TARGET_BRITTLE",
                },
            ],
        ),
    )
    chimebell_sidegrade = _mk_ability(
        ability_id="abl_chimebell_echo_skip",
        slot="core_2",
        display_name="Echo Skip",
        channel_tags=["Acoustic", "Kinetic"],
        targeting={"mode": "dash_vector", "range_mm": 4200, "radius_mm": 1400, "arc_deg": 90},
        timing={"windup": 12, "active": 10, "recovery": 14, "cooldown": 150},
        telegraph={"visual_cue": "harmonic_step_ring", "audio_cue": "brass_echo", "min_telegraph_ticks": 10},
        stamina_cost=20,
        bypass_channels=["Fluid"],
        nodes=[
            {
                "id": "n1",
                "primitive": "DashMod",
                "channel": "Kinetic",
                "magnitude_milli": 1800,
                "displacement_mm": 3600,
                "duration_ticks": 10,
            },
            {
                "id": "n2",
                "parent_id": "n1",
                "primitive": "Impulse",
                "channel": "Acoustic",
                "magnitude_milli": 2200,
                "displacement_mm": 2000,
                "duration_ticks": 8,
                "trigger_condition": "ALWAYS",
            },
        ],
    )

    # 5. Plushdamper - fabric cushion/plushie / DAMPER / quadruped
    plushdamper_abilities = (
        _mk_ability(
            ability_id="abl_plushdamper_felt_boop",
            slot="basic",
            display_name="Felt Boop",
            channel_tags=["Kinetic"],
            targeting={"mode": "melee_arc", "range_mm": 2400, "radius_mm": 1400, "arc_deg": 135},
            timing={"windup": 10, "active": 6, "recovery": 12, "cooldown": 45},
            telegraph={"visual_cue": "tuft_puff_lean", "audio_cue": "soft_thump", "min_telegraph_ticks": 8},
            stamina_cost=10,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Impulse",
                    "channel": "Kinetic",
                    "magnitude_milli": 2400,
                    "displacement_mm": 2400,
                    "duration_ticks": 8,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Fluid",
                    "magnitude_milli": 1600,
                    "displacement_mm": 800,
                    "duration_ticks": 8,
                    "trigger_condition": "SURFACE_WET",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_plushdamper_cushion_pad",
            slot="core_1",
            display_name="Cushion Pad",
            channel_tags=["Kinetic", "Fluid"],
            targeting={"mode": "point_aoe", "range_mm": 4500, "radius_mm": 2800, "arc_deg": 360},
            timing={"windup": 14, "active": 10, "recovery": 14, "cooldown": 150},
            telegraph={"visual_cue": "quilted_puff_ring", "audio_cue": "fabric_whoosh", "min_telegraph_ticks": 12},
            stamina_cost=22,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "SurfaceAlter",
                    "channel": "Kinetic",
                    "magnitude_milli": 1800,
                    "displacement_mm": 1200,
                    "duration_ticks": 180,
                    "surface_tag": "LowFriction",
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Acoustic",
                    "magnitude_milli": 1800,
                    "displacement_mm": 0,
                    "duration_ticks": 90,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_plushdamper_tumble_roll",
            slot="core_2",
            display_name="Tumble Roll",
            channel_tags=["Kinetic"],
            targeting={"mode": "dash_vector", "range_mm": 5000, "radius_mm": 1500, "arc_deg": 90},
            timing={"windup": 12, "active": 12, "recovery": 14, "cooldown": 150},
            telegraph={"visual_cue": "cushion_tuck_spin", "audio_cue": "wool_roll", "min_telegraph_ticks": 10},
            stamina_cost=18,
            bypass_channels=["Thermal"],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "DashMod",
                    "channel": "Kinetic",
                    "magnitude_milli": 1900,
                    "displacement_mm": 3900,
                    "duration_ticks": 12,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Kinetic",
                    "magnitude_milli": 2100,
                    "displacement_mm": 2600,
                    "duration_ticks": 8,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_plushdamper_muffle_bounce",
            slot="signature",
            display_name="Muffle Bounce",
            channel_tags=["Kinetic", "Fluid"],
            targeting={"mode": "point_aoe", "range_mm": 5000, "radius_mm": 3500, "arc_deg": 360},
            timing={"windup": 22, "active": 14, "recovery": 18, "cooldown": 260},
            telegraph={"visual_cue": "plush_inflate_glow", "audio_cue": "bass_pillow_thud", "min_telegraph_ticks": 18},
            stamina_cost=34,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Kinetic",
                    "magnitude_milli": 4000,
                    "displacement_mm": 4200,
                    "duration_ticks": 120,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "SurfaceAlter",
                    "channel": "Fluid",
                    "magnitude_milli": 1700,
                    "displacement_mm": 1200,
                    "duration_ticks": 90,
                    "surface_tag": "Wet",
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
    )
    plushdamper_sidegrade = _mk_ability(
        ability_id="abl_plushdamper_loft_pounce",
        slot="core_2",
        display_name="Loft Pounce",
        channel_tags=["Kinetic"],
        targeting={"mode": "dash_vector", "range_mm": 5000, "radius_mm": 1500, "arc_deg": 90},
        timing={"windup": 12, "active": 12, "recovery": 14, "cooldown": 150},
        telegraph={"visual_cue": "plush_ear_flatten", "audio_cue": "felt_spring", "min_telegraph_ticks": 10},
        stamina_cost=18,
        bypass_channels=["Optical"],
        nodes=[
            {
                "id": "n1",
                "primitive": "DashMod",
                "channel": "Kinetic",
                "magnitude_milli": 1900,
                "displacement_mm": 3900,
                "duration_ticks": 12,
            },
            {
                "id": "n2",
                "parent_id": "n1",
                "primitive": "Impulse",
                "channel": "Kinetic",
                "magnitude_milli": 2100,
                "displacement_mm": 2600,
                "duration_ticks": 8,
                "trigger_condition": "ALWAYS",
            },
        ],
    )

    # 6. Stonebulwark - dense stone/block / BULWARK / quadruped
    stonebulwark_abilities = (
        _mk_ability(
            ability_id="abl_stonebulwark_slab_ram",
            slot="basic",
            display_name="Slab Ram",
            channel_tags=["Kinetic"],
            targeting={"mode": "melee_arc", "range_mm": 2500, "radius_mm": 1600, "arc_deg": 120},
            timing={"windup": 12, "active": 8, "recovery": 14, "cooldown": 50},
            telegraph={"visual_cue": "granite_brace_drop", "audio_cue": "stone_scrape", "min_telegraph_ticks": 10},
            stamina_cost=14,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Impulse",
                    "channel": "Kinetic",
                    "magnitude_milli": 2800,
                    "displacement_mm": 2400,
                    "duration_ticks": 8,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Kinetic",
                    "magnitude_milli": 1800,
                    "displacement_mm": 1600,
                    "duration_ticks": 6,
                    "trigger_condition": "TARGET_BRITTLE",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_stonebulwark_cobble_heave",
            slot="core_1",
            display_name="Cobble Heave",
            channel_tags=["Kinetic"],
            targeting={"mode": "line_projectile", "range_mm": 7500, "radius_mm": 1200, "arc_deg": 40},
            timing={"windup": 18, "active": 10, "recovery": 16, "cooldown": 150},
            telegraph={"visual_cue": "masonry_shoulder_lock", "audio_cue": "gravel_grind", "min_telegraph_ticks": 16},
            stamina_cost=26,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "Projectile",
                    "channel": "Kinetic",
                    "magnitude_milli": 3200,
                    "displacement_mm": 2600,
                    "duration_ticks": 22,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Kinetic",
                    "magnitude_milli": 1800,
                    "displacement_mm": 1000,
                    "duration_ticks": 90,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_stonebulwark_curb_charge",
            slot="core_2",
            display_name="Curb Charge",
            channel_tags=["Kinetic"],
            targeting={"mode": "dash_vector", "range_mm": 4500, "radius_mm": 1600, "arc_deg": 60},
            timing={"windup": 14, "active": 12, "recovery": 16, "cooldown": 165},
            telegraph={"visual_cue": "keystone_plant_dust", "audio_cue": "basalt_stomp", "min_telegraph_ticks": 12},
            stamina_cost=22,
            bypass_channels=["Acoustic"],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "DashMod",
                    "channel": "Kinetic",
                    "magnitude_milli": 2200,
                    "displacement_mm": 3800,
                    "duration_ticks": 12,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Kinetic",
                    "magnitude_milli": 2400,
                    "displacement_mm": 2400,
                    "duration_ticks": 8,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
        _mk_ability(
            ability_id="abl_stonebulwark_seismic_anchor",
            slot="signature",
            display_name="Seismic Anchor",
            channel_tags=["Kinetic", "Acoustic"],
            targeting={"mode": "point_aoe", "range_mm": 5000, "radius_mm": 4000, "arc_deg": 360},
            timing={"windup": 26, "active": 14, "recovery": 20, "cooldown": 280},
            telegraph={"visual_cue": "monolith_crack_ring", "audio_cue": "bedrock_boom", "min_telegraph_ticks": 22},
            stamina_cost=38,
            bypass_channels=[],
            nodes=[
                {
                    "id": "n1",
                    "primitive": "FieldZone",
                    "channel": "Kinetic",
                    "magnitude_milli": 4400,
                    "displacement_mm": 4800,
                    "duration_ticks": 60,
                    "applies_hard_cc": True,
                },
                {
                    "id": "n2",
                    "parent_id": "n1",
                    "primitive": "Impulse",
                    "channel": "Acoustic",
                    "magnitude_milli": 1800,
                    "displacement_mm": 1200,
                    "duration_ticks": 10,
                    "trigger_condition": "ALWAYS",
                },
            ],
        ),
    )
    stonebulwark_sidegrade = _mk_ability(
        ability_id="abl_stonebulwark_masonry_lunge",
        slot="core_2",
        display_name="Masonry Lunge",
        channel_tags=["Kinetic"],
        targeting={"mode": "dash_vector", "range_mm": 4500, "radius_mm": 1600, "arc_deg": 60},
        timing={"windup": 14, "active": 12, "recovery": 16, "cooldown": 165},
        telegraph={"visual_cue": "slab_forward_lean", "audio_cue": "granite_thud", "min_telegraph_ticks": 12},
        stamina_cost=22,
        bypass_channels=["Thermal"],
        nodes=[
            {
                "id": "n1",
                "primitive": "DashMod",
                "channel": "Kinetic",
                "magnitude_milli": 2200,
                "displacement_mm": 3800,
                "duration_ticks": 12,
            },
            {
                "id": "n2",
                "parent_id": "n1",
                "primitive": "Impulse",
                "channel": "Kinetic",
                "magnitude_milli": 2400,
                "displacement_mm": 2400,
                "duration_ticks": 8,
                "trigger_condition": "ALWAYS",
            },
        ],
    )

    templates = [
        SpeciesTemplate(
            species_id="species_kilnmug",
            display_name="Kilnmug",
            rig_archetype="biped_hopper",
            chassis_form="VESSEL",
            taxonomic_order="order_kiln_vessels",
            dominant_material="ceramic_mineral",
            preferred_topologies=frozenset({"hollow_vessel", "looped_handle"}),
            centroid_axes=TAXONOMIC_ORDERS["VESSEL"].axis_priors,
            base_stats=(78, 72, 64, 68, 68),
            passive_id="passive_thermal_glaze_reservoir",
            base_height_m=0.88,
            modular_parts=ModularParts(
                head_crest="crest_glaze_rim",
                back_shell="shell_kiln_vessel",
                tail_tip="tail_loop_handle",
                eye_style="eyes_warm_bead",
            ),
            abilities_primary=kilnmug_abilities,
            core_2_sidegrade=kilnmug_sidegrade,
            contour_kind="hollow_vessel_silhouette",
        ),
        SpeciesTemplate(
            species_id="species_voltcoil",
            display_name="Voltcoil",
            rig_archetype="quadruped",
            chassis_form="COIL",
            taxonomic_order="order_voltaic_coils",
            dominant_material="metal_alloy",
            preferred_topologies=frozenset({"helical_coiled", "elongated_filament"}),
            centroid_axes=TAXONOMIC_ORDERS["COIL"].axis_priors,
            base_stats=(64, 58, 86, 70, 72),
            passive_id="passive_inductive_spring_surge",
            base_height_m=0.92,
            modular_parts=ModularParts(
                head_crest="crest_copper_antenna",
                back_shell="shell_helical_coil",
                tail_tip="tail_spark_prong",
                eye_style="eyes_amber_visor",
            ),
            abilities_primary=voltcoil_abilities,
            core_2_sidegrade=voltcoil_sidegrade,
            contour_kind="helical_coil_silhouette",
        ),
        SpeciesTemplate(
            species_id="species_lumenfacet",
            display_name="Lumenfacet",
            rig_archetype="floating_construct",
            chassis_form="PRISM",
            taxonomic_order="order_prismatic_facets",
            dominant_material="glass_crystalline",
            preferred_topologies=frozenset({"faceted_polyhedron", "sharp_bevel"}),
            centroid_axes=TAXONOMIC_ORDERS["PRISM"].axis_priors,
            base_stats=(58, 54, 82, 74, 82),
            passive_id="passive_chromatic_refraction",
            base_height_m=1.05,
            modular_parts=ModularParts(
                head_crest="crest_prism_crown",
                back_shell="shell_faceted_crystal",
                tail_tip="tail_lens_pendulum",
                eye_style="eyes_diamond_spark",
            ),
            abilities_primary=lumenfacet_abilities,
            core_2_sidegrade=lumenfacet_sidegrade,
            contour_kind="faceted_prism_silhouette",
        ),
        SpeciesTemplate(
            species_id="species_chimebell",
            display_name="Chimebell",
            rig_archetype="biped_hopper",
            chassis_form="RESONATOR",
            taxonomic_order="order_harmonic_resonators",
            dominant_material="metal_alloy",
            preferred_topologies=frozenset({"hollow_bell_dome", "stringed"}),
            centroid_axes=TAXONOMIC_ORDERS["RESONATOR"].axis_priors,
            base_stats=(70, 68, 72, 66, 74),
            passive_id="passive_harmonic_overtone",
            base_height_m=0.96,
            modular_parts=ModularParts(
                head_crest="crest_brass_finial",
                back_shell="shell_bell_dome",
                tail_tip="tail_clapper_chime",
                eye_style="eyes_crescent_bright",
            ),
            abilities_primary=chimebell_abilities,
            core_2_sidegrade=chimebell_sidegrade,
            contour_kind="resonant_dome_silhouette",
        ),
        SpeciesTemplate(
            species_id="species_plushdamper",
            display_name="Plushdamper",
            rig_archetype="quadruped",
            chassis_form="DAMPER",
            taxonomic_order="order_fibrous_dampers",
            dominant_material="organic_fibrous",
            preferred_topologies=frozenset({"soft_cushioned", "porous_mesh"}),
            centroid_axes=TAXONOMIC_ORDERS["DAMPER"].axis_priors,
            base_stats=(84, 74, 66, 76, 50),
            passive_id="passive_kinetic_wool_baffle",
            base_height_m=0.82,
            modular_parts=ModularParts(
                head_crest="crest_stitched_tuft",
                back_shell="shell_quilted_bolster",
                tail_tip="tail_pom_bob",
                eye_style="eyes_button_warm",
            ),
            abilities_primary=plushdamper_abilities,
            core_2_sidegrade=plushdamper_sidegrade,
            contour_kind="cushioned_plush_silhouette",
        ),
        SpeciesTemplate(
            species_id="species_stonebulwark",
            display_name="Stonebulwark",
            rig_archetype="quadruped",
            chassis_form="BULWARK",
            taxonomic_order="order_monolith_bulwarks",
            dominant_material="ceramic_mineral",
            preferred_topologies=frozenset({"monolithic_block"}),
            centroid_axes=TAXONOMIC_ORDERS["BULWARK"].axis_priors,
            base_stats=(92, 96, 48, 56, 58),
            passive_id="passive_inertial_keystone",
            base_height_m=1.18,
            modular_parts=ModularParts(
                head_crest="crest_chiseled_ridge",
                back_shell="shell_granite_slab",
                tail_tip="tail_cobble_club",
                eye_style="eyes_slate_steady",
            ),
            abilities_primary=stonebulwark_abilities,
            core_2_sidegrade=stonebulwark_sidegrade,
            contour_kind="monolithic_block_silhouette",
        ),
    ]
    return {t.species_id: t for t in templates}


CANONICAL_SPECIES: dict[str, SpeciesTemplate] = _build_species_catalog()


# ---------------------------------------------------------------------------
# Empirical Bayes Shrinkage & Acoustic Gating
# ---------------------------------------------------------------------------


def empirical_bayes_weight(confidence: float) -> float:
    """w(c) = clamp((c - 0.20) / 0.65, 0.0, 1.0) with exact boundary handling."""
    c_micro = int(round(confidence * 1_000_000))
    if c_micro <= 200_000:
        return 0.0
    if c_micro >= 850_000:
        return 1.0
    return (c_micro - 200_000) / 650_000.0


def has_acoustic_cavity_topology(ir: PhysicalIR) -> bool:
    """Return True iff an observable cavity/instrument topology tag is present."""
    for obs in ir.observed.structural_topology:
        if obs.tag in ACOUSTIC_CAVITY_TAGS and obs.confidence >= ACOUSTIC_TAG_MIN_CONFIDENCE:
            return True
    return False


def _estimate_coarse_order(ir: PhysicalIR) -> TaxonomicOrderSpec:
    """Pass 1: Estimate coarse Taxonomic Order from high-reliability observable cues."""
    dom_mat = ir.inferred.material_family_dist.dominant_family()
    topo_weights: dict[TopologyTag, float] = {
        t.tag: t.confidence for t in ir.observed.structural_topology
    }

    best_score = -10_000
    best_order = TAXONOMIC_ORDERS["VESSEL"]

    for form in ALL_CHASSIS_FORMS:
        order = TAXONOMIC_ORDERS[form]
        score = 0
        for tag in order.topology_tags:
            if tag in topo_weights:
                score += int(round(topo_weights[tag] * 600))
        if dom_mat in order.preferred_materials:
            score += 220
        # Add confidence-weighted raw axis proximity (integer milli-units)
        dist_milli = 0
        for axis_name in AXIS_NAMES:
            est = ir.inferred.physical_axes.get_axis(axis_name)
            w = empirical_bayes_weight(est.confidence)
            diff = abs(est.value - order.axis_priors[axis_name])
            dist_milli += int(round(diff * w * 100))
        score -= dist_milli

        if score > best_score:
            best_score = score
            best_order = order

    return best_order


def shrink_physical_axes(
    ir: PhysicalIR,
    order_prior: dict[str, float],
) -> tuple[dict[str, float], bool]:
    """Apply Empirical Bayes shrinkage toward Order prior + acoustic cavity topology gate."""
    shrunk: dict[str, float] = {}
    for axis_name in AXIS_NAMES:
        est = ir.inferred.physical_axes.get_axis(axis_name)
        w = empirical_bayes_weight(est.confidence)
        prior_val = order_prior[axis_name]
        val = w * est.value + (1.0 - w) * prior_val
        shrunk[axis_name] = round(max(0.0, min(1.0, val)), 4)

    acoustic_gated = False
    if not has_acoustic_cavity_topology(ir):
        if shrunk["acoustic_resonance"] > ACOUSTIC_GATE_MAX_WITHOUT_CAVITY:
            shrunk["acoustic_resonance"] = ACOUSTIC_GATE_MAX_WITHOUT_CAVITY
            acoustic_gated = True

    return shrunk, acoustic_gated


# ---------------------------------------------------------------------------
# Species Projection (Integer Milli-Unit Distance for Tier A Determinism)
# ---------------------------------------------------------------------------


def _species_distance_milli(
    ir: PhysicalIR,
    shrunk_axes: dict[str, float],
    template: SpeciesTemplate,
) -> int:
    """Compute integer milli-unit distance between shrunk IR and a canonical species centroid."""
    # Axis RMS distance in milli-units [0..1000]
    sq_sum = 0
    for axis_name in AXIS_NAMES:
        a_milli = int(round(shrunk_axes[axis_name] * 1000))
        b_milli = int(round(template.centroid_axes[axis_name] * 1000))
        diff = a_milli - b_milli
        sq_sum += diff * diff
    axis_rms = int(round(math.isqrt(sq_sum * 100 // len(AXIS_NAMES)) / 10.0))

    # Material mismatch penalty (0..220 milli)
    mat_prob = getattr(ir.inferred.material_family_dist, template.dominant_material)
    mat_penalty = int(round((1.0 - mat_prob) * 220))

    # Topology affinity bonus (-180..0 milli)
    best_topo_conf = 0.0
    for obs in ir.observed.structural_topology:
        if obs.tag in template.preferred_topologies and obs.confidence > best_topo_conf:
            best_topo_conf = obs.confidence
    topo_bonus = int(round(best_topo_conf * 180))

    return max(0, axis_rms + mat_penalty - topo_bonus)


def _match_zone_from_distance(distance_milli: int) -> MatchZone:
    if distance_milli <= 320:
        return "core_match"
    if distance_milli <= 580:
        return "divergent_morph"
    return "wild_anomaly"


def _derive_cosmetic_rarity_tier(ir: PhysicalIR, distance_milli: int) -> DiscoveryRarityTier:
    """Derive purely cosmetic craftsmanship rarity tier (strictly 0.0% combat power impact)."""
    patina_count = len([c for c in ir.observed.surface_appearance.patina_wear_cues if c != "clean_factory"])
    palette_richness = len(ir.observed.palette_cielab)
    symmetry = ir.observed.silhouette.symmetry_score
    score = (
        (3 if distance_milli <= 180 else 2 if distance_milli <= 320 else 1)
        + min(2, patina_count)
        + (1 if palette_richness >= 3 else 0)
        + (1 if symmetry >= 0.85 else 0)
    )
    if score >= 7:
        return "iconic"
    if score >= 5:
        return "artisanal"
    if score >= 3:
        return "tempered"
    return "raw"


# ---------------------------------------------------------------------------
# Deterministic ir_to_shader_uniforms Mapper (Zero Raw Photo Pixels)
# ---------------------------------------------------------------------------


def select_shader_variant(
    dominant_material: MaterialFamily,
    ir: PhysicalIR,
    shrunk_axes: dict[str, float],
) -> ShaderVariant:
    """Deterministically select one of the 4 static Godot shader variants."""
    if dominant_material == "metal_alloy":
        return "metal_iridescent"
    if dominant_material == "glass_crystalline":
        return "glass_resonant"
    if dominant_material in ("organic_fibrous", "elastomer_rubber"):
        return "organic_fibrous"
    if dominant_material == "ceramic_mineral":
        return "ceramic_mineral"
    # polymer_plastic or composite_hybrid: resolve via optical/conductive/translucency cues
    if (
        ir.observed.surface_appearance.translucency_class != "opaque"
        or shrunk_axes["optical_reflectivity"] >= 0.78
    ):
        return "glass_resonant"
    if shrunk_axes["conductivity"] >= 0.65 and ir.observed.surface_appearance.specular_proxy >= 0.60:
        return "metal_iridescent"
    return "ceramic_mineral"


def compile_shader_uniforms(
    ir: PhysicalIR,
    shrunk_axes: dict[str, float],
    dominant_material: MaterialFamily,
) -> tuple[ShaderUniforms, list[str]]:
    """Compile scanmon.ir.v1 -> ShaderUniforms + privacy-safe hex swatches (OKLCH bounded)."""
    variant = select_shader_variant(dominant_material, ir, shrunk_axes)

    # Sort palette entries deterministically by descending area_weight then L
    palette = sorted(
        ir.observed.palette_cielab,
        key=lambda c: (-c.area_weight, -c.L, c.a, c.b),
    )

    swatch_rgbs = [cielab_to_oklch_bounded_srgb(c.L, c.a, c.b) for c in palette]
    swatch_hexes = [srgb_to_hex(rgb) for rgb in swatch_rgbs]

    primary_rgb = swatch_rgbs[0]
    if len(swatch_rgbs) >= 2:
        secondary_rgb = swatch_rgbs[1]
    else:
        # Derive harmonious tonal secondary from primary CIELAB
        p0 = palette[0]
        sec_L = max(18.0, min(88.0, p0.L - 14.0 if p0.L > 50.0 else p0.L + 14.0))
        secondary_rgb = cielab_to_oklch_bounded_srgb(sec_L, p0.a * 0.85, p0.b * 0.85)

    if len(swatch_rgbs) >= 3:
        accent_rgb = cielab_to_oklch_bounded_srgb(
            palette[2].L, palette[2].a, palette[2].b, chroma_boost=1.12
        )
    else:
        p0 = palette[0]
        acc_L = max(25.0, min(85.0, p0.L + 12.0 if p0.L < 65.0 else p0.L - 18.0))
        accent_rgb = cielab_to_oklch_bounded_srgb(
            acc_L, -p0.a * 0.55 + 12.0, p0.b * 0.65 + 14.0, chroma_boost=1.15
        )

    surf = ir.observed.surface_appearance
    motif = ir.observed.procedural_motif

    # Material-grounded PBR roughness & metallic
    roughness_raw = 0.65 * surf.micro_roughness_proxy + 0.35 * (1.0 - surf.specular_proxy)
    if variant == "glass_resonant":
        roughness_raw = min(roughness_raw, 0.28)
    elif variant == "organic_fibrous":
        roughness_raw = max(roughness_raw, 0.72)
    roughness = round(max(0.05, min(0.98, roughness_raw)), 4)

    if variant == "metal_iridescent":
        metallic = round(
            max(0.55, min(1.0, 0.55 + 0.45 * shrunk_axes["conductivity"])), 4
        )
    elif variant == "ceramic_mineral":
        metallic = round(max(0.0, min(0.18, shrunk_axes["conductivity"] * 0.2)), 4)
    else:
        metallic = round(max(0.0, min(0.12, shrunk_axes["conductivity"] * 0.12)), 4)

    rim_strength = round(
        max(0.1, min(0.5, 0.15 + 0.30 * shrunk_axes["optical_reflectivity"])), 4
    )
    sheen_weight = round(
        max(
            0.0,
            min(
                1.0,
                0.70 + 0.25 * motif.weave_scale
                if variant == "organic_fibrous"
                else 0.15 * surf.micro_roughness_proxy,
            ),
        ),
        4,
    )
    iridescence_weight = round(
        max(
            0.0,
            min(
                1.0,
                0.45 + 0.45 * shrunk_axes["optical_reflectivity"]
                if variant in ("metal_iridescent", "glass_resonant")
                else 0.08 * surf.specular_proxy,
            ),
        ),
        4,
    )
    sss_weight = round(
        max(
            0.0,
            min(
                1.0,
                0.65
                if variant == "organic_fibrous"
                else (0.55 if surf.translucency_class != "opaque" else 0.12),
            ),
        ),
        4,
    )
    patina_wear = round(max(0.0, min(1.0, motif.wear_intensity)), 4)

    # Pattern scale derived from procedural motif frequencies (0.5..12.0)
    freq_signal = max(motif.stripe_freq, motif.speckle_density, motif.weave_scale)
    pattern_scale = round(max(0.5, min(12.0, 1.5 + freq_signal * 8.5)), 4)

    uniforms = ShaderUniforms(
        shader_variant=variant,
        albedo_primary_rgb=primary_rgb,
        albedo_secondary_rgb=secondary_rgb,
        accent_rgb=accent_rgb,
        roughness=roughness,
        metallic=metallic,
        rim_strength=rim_strength,
        sheen_weight=sheen_weight,
        iridescence_weight=iridescence_weight,
        sss_weight=sss_weight,
        patina_wear=patina_wear,
        pattern_kind=motif.pattern_kind,
        pattern_scale=pattern_scale,
    )
    return uniforms, swatch_hexes


# ---------------------------------------------------------------------------
# Fixed 1000-pt Budget + Zero-Sum Micro-Drift (<= +/-8%, net 0 pts)
# ---------------------------------------------------------------------------


def apply_zero_sum_micro_drift(
    base_stats: tuple[int, int, int, int, int],
    seed_hex: str,
    shrunk_axes: dict[str, float],
    centroid_axes: dict[str, float],
) -> CombatStats:
    """Apply deterministic zero-sum integer micro-drift (<= +/-8% per stat, net 0 pts)."""
    target_sum = sum(base_stats)
    assert 280 <= target_sum <= 640, f"Base stats sum {target_sum} outside valid tier range [280, 640]"
    digest = hashlib.sha256(seed_hex.encode("utf-8")).digest()

    # Axis residuals provide subtle physical grounding to each stat
    axis_hints = (
        shrunk_axes["rigidity"] - centroid_axes["rigidity"],  # coherence_max
        shrunk_axes["inertia_mass"] - centroid_axes["inertia_mass"],  # poise_max
        shrunk_axes["elasticity"] - centroid_axes["elasticity"],  # speed_rating
        shrunk_axes["thermal_responsiveness"] - centroid_axes["thermal_responsiveness"],  # recovery_rating
        shrunk_axes["conductivity"] - centroid_axes["conductivity"],  # capacity_rating
    )

    max_stat_cap = 220
    max_deltas = [int(math.floor(b * 0.08)) for b in base_stats]
    deltas: list[int] = []
    for idx, base in enumerate(base_stats):
        max_d = max_deltas[idx]
        # Deterministic byte noise in [-1.0, +1.0] blended with physical residual
        byte_signal = (digest[idx] / 127.5) - 1.0
        blended = 0.55 * byte_signal + 0.45 * max(-1.0, min(1.0, axis_hints[idx] * 2.0))
        d = int(round(blended * max_d))
        # Clamp strictly to +/-8% AND [35, max_stat_cap]
        lo = max(-max_d, 35 - base)
        hi = min(max_d, max_stat_cap - base)
        d = max(lo, min(hi, d))
        deltas.append(d)

    # Rebalance strictly to net 0 pts without violating +/-8% or [35, max_stat_cap]
    net = sum(deltas)
    cursor = digest[5] % 5
    steps = 0
    while net != 0 and steps < 200:
        idx = (cursor + steps) % 5
        base = base_stats[idx]
        max_d = max_deltas[idx]
        lo = max(-max_d, 35 - base)
        hi = min(max_d, max_stat_cap - base)
        if net > 0 and deltas[idx] > lo:
            deltas[idx] -= 1
            net -= 1
        elif net < 0 and deltas[idx] < hi:
            deltas[idx] += 1
            net += 1
        steps += 1

    final_vals = [b + d for b, d in zip(base_stats, deltas)]
    return CombatStats(
        coherence_max=final_vals[0],
        poise_max=final_vals[1],
        speed_rating=final_vals[2],
        recovery_rating=final_vals[3],
        capacity_rating=final_vals[4],
    )


# ---------------------------------------------------------------------------
# Horizontal Personal Identity & Zero-Pixel Origin Swatch Card
# ---------------------------------------------------------------------------

_TEMPERAMENTS: tuple[Temperament, ...] = (
    "curious",
    "bold",
    "mischievous",
    "serene",
    "vigilant",
)

_QUIRK_BY_PATINA: dict[str, str] = {
    "rim_chip": "Chipped-rim character mark with proud head tilt",
    "kiln_speckle": "Kiln-speckled glaze freckles that shimmer when excited",
    "brushed_grain": "Brushed metallic sheen that hums softly on idle",
    "verdigris_oxidation": "Verdigris patina collar with resonant chime sway",
    "surface_scratches": "Well-traveled surface scuff badge and alert gaze",
    "knitted_pile": "Cozy tufted stitch-seam that fluffs on landing",
    "caustic_prism": "Dancing prismatic glint across its brow crest",
    "weathered_moss": "Weathered garden-stone moss accent along its flanks",
    "clean_factory": "Crisp studio-finish gleam with poised idle posture",
}


def _select_voice_timbre(
    dominant_material: MaterialFamily,
    shrunk_axes: dict[str, float],
) -> VoiceTimbre:
    if dominant_material == "ceramic_mineral":
        return "ceramic_chime"
    if dominant_material == "metal_alloy":
        return "metallic_ping"
    if dominant_material == "glass_crystalline":
        return "glass_harmonic"
    if dominant_material in ("organic_fibrous", "elastomer_rubber"):
        return "felt_thump" if shrunk_axes["rigidity"] < 0.45 else "wood_marimba"
    return "wood_marimba"


def _sanitize_origin_label(raw_label: str) -> str:
    """Strip unsafe/non-generic characters and clamp to <=48 chars."""
    cleaned = re.sub(r"[^A-Za-z0-9 \-/]", "", raw_label).strip()
    if len(cleaned) < 2:
        cleaned = "Everyday Object"
    return cleaned[:48]


def _compile_personal_identity(
    ir: PhysicalIR,
    dominant_material: MaterialFamily,
    shrunk_axes: dict[str, float],
    seed_hex: str,
    *,
    audio_timbre: AudioTimbre | None = None,
    species_id: str = "species_scanmon",
    chassis_form: ChassisForm = "VESSEL",
) -> PersonalIdentity:
    digest = hashlib.sha256((seed_hex + ":identity").encode("utf-8")).digest()
    temperament = _TEMPERAMENTS[digest[0] % len(_TEMPERAMENTS)]
    timbre = _select_voice_timbre(dominant_material, shrunk_axes)

    # Pitch informed by object size (smaller objects pitch higher) + specimen variance
    cm = ir.observed.scale_cues.estimated_longest_axis_cm
    log_scale = math.log10(max(1.0, cm))  # ~0.3 (2cm) to ~2.3 (200cm)
    size_semitones = (1.3 - log_scale) * 3.5
    specimen_jitter = ((digest[1] / 255.0) - 0.5) * 2.4
    pitch = round(max(-6.0, min(6.0, size_semitones + specimen_jitter)), 2)

    patinas = ir.observed.surface_appearance.patina_wear_cues
    patina_key = next((p for p in patinas if p != "clean_factory"), "clean_factory")
    quirk = _QUIRK_BY_PATINA.get(patina_key, _QUIRK_BY_PATINA["clean_factory"])[:80]

    resolved_audio_timbre = audio_timbre or compile_default_audio_timbre(
        species_id=species_id,
        dominant_material=dominant_material,
        axes=shrunk_axes,
        chassis_form=chassis_form,
    )

    return PersonalIdentity(
        temperament=temperament,
        voice_timbre=timbre,
        voice_pitch_semitones=pitch,
        origin_quirk=quirk,
        audio_timbre=resolved_audio_timbre,
    )


def _compile_morphology(
    ir: PhysicalIR,
    template: SpeciesTemplate,
    shrunk_axes: dict[str, float],
) -> CreatureMorphology:
    sil = ir.observed.silhouette
    cm = ir.observed.scale_cues.estimated_longest_axis_cm
    # Map real-world size logarithmically to charming creature scale around species base height
    scale_mod = max(0.82, min(1.22, 0.85 + 0.16 * math.log10(max(2.0, cm))))
    height_m = round(max(0.4, min(2.4, template.base_height_m * scale_mod)), 3)

    blendshapes = Blendshapes(
        torso_roundness=round(max(0.0, min(1.0, sil.solidity * (1.0 - 0.35 * shrunk_axes["rigidity"]) + 0.2)), 4),
        torso_elongation=round(max(0.0, min(1.0, (sil.aspect_ratio - 0.3) / 2.2)), 4),
        limb_length_ratio=round(max(0.0, min(1.0, 0.30 + 0.55 * shrunk_axes["elasticity"])), 4),
        head_scale_ratio=round(max(0.0, min(1.0, 0.35 + 0.40 * sil.symmetry_score)), 4),
        crest_prominence=round(max(0.0, min(1.0, 0.25 + 0.65 * shrunk_axes["optical_reflectivity"])), 4),
        tail_volume=round(max(0.0, min(1.0, 0.25 + 0.60 * shrunk_axes["acoustic_resonance"])), 4),
    )

    return CreatureMorphology(
        height_m=height_m,
        blendshapes=blendshapes,
        modular_parts=template.modular_parts.model_copy(),
    )


# ---------------------------------------------------------------------------
# Main Compilation Entry Point
# ---------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class CompilationResult:
    """Full compilation output pairing the schema-strict CreatureBlueprint with M1 metadata."""

    blueprint: CreatureBlueprint
    m1_playable_rig: M1PlayableRig
    shrunk_axes: dict[str, float]
    acoustic_gated: bool
    distance_milli: int
    sidegrade_selected: bool


def compile_creature_blueprint(
    ir: PhysicalIR,
    *,
    specimen_id: str | None = None,
    m1_rig_compat: bool = False,
    is_first_discovery: bool = False,
    evolution_stage: int = 1,
) -> CompilationResult:
    """Deterministically compile a validated PhysicalIR into a Rarity-Tiered CreatureBlueprint.

    Args:
        ir: Validated scanmon.ir.v1 PhysicalIR.
        specimen_id: Optional explicit specimen UUID/ID (defaults to deterministic hash of scan_id + pdq).
        m1_rig_compat: If True, clamps rig_archetype directly to M1 playable rigs
            (biped_hopper/quadruped/floating_construct).
        is_first_discovery: Independent Pioneer badge (orthogonal to intrinsic object rarity).
        evolution_stage: Evolution stage 1 (Awakened 1.0x), 2 (Tempered +12%), 3 (Ascended +24%).
    """
    if ir.integrity_attestation.safety_verdict != "safe":
        raise ValueError(
            f"Cannot compile unsafe IR: safety_verdict={ir.integrity_attestation.safety_verdict}"
        )
    if ir.integrity_attestation.ip_risk_level == "protected_character":
        raise ValueError("Cannot compile protected_character IP scan")

    # 1. Pass 1: Coarse Order prior estimation
    coarse_order = _estimate_coarse_order(ir)

    # 2. Pass 2: Empirical Bayes Shrinkage + acoustic cavity gate
    shrunk_axes, acoustic_gated = shrink_physical_axes(ir, coarse_order.axis_priors)

    # 3. Pass 3: Species projection over the 6 Canonical Launch Species
    best_species: SpeciesTemplate | None = None
    best_dist = 10**9
    for sid in sorted(CANONICAL_SPECIES.keys()):
        tpl = CANONICAL_SPECIES[sid]
        d = _species_distance_milli(ir, shrunk_axes, tpl)
        if d < best_dist:
            best_dist = d
            best_species = tpl
    assert best_species is not None

    match_zone = _match_zone_from_distance(best_dist)
    cosmetic_rarity_tier = _derive_cosmetic_rarity_tier(ir, best_dist)
    rarity_cls = classify_intrinsic_object_rarity(
        ir,
        shrunk_axes,
        chassis_form=best_species.chassis_form,
    )
    dominant_material = ir.inferred.material_family_dist.dominant_family()

    # Deterministic identity seed (unique per scan/specimen)
    seed_hex = f"{ir.scan_id}:{ir.integrity_attestation.pdq_hash_hex}:{best_species.species_id}"
    resolved_specimen_id = (
        specimen_id
        if specimen_id is not None
        else "spc_" + hashlib.sha256(seed_hex.encode("utf-8")).hexdigest()[:20]
    )

    # 4. Deterministic ir_to_shader_uniforms + zero-pixel hex swatches (+ Mythic iridescence finish)
    shader_uniforms, swatch_hexes = compile_shader_uniforms(ir, shrunk_axes, dominant_material)
    if rarity_cls.spec.mythic_iridescence and shader_uniforms.iridescence_weight < 0.78:
        shader_uniforms = shader_uniforms.model_copy(
            update={"iridescence_weight": 0.82, "rim_strength": min(0.5, max(0.36, shader_uniforms.rim_strength))}
        )

    # 5. Horizontal personal identity + rarity-scaled stats with zero-sum micro-drift (<= +/-8%)
    personal_identity = _compile_personal_identity(
        ir,
        dominant_material,
        shrunk_axes,
        seed_hex,
        species_id=best_species.species_id,
        chassis_form=best_species.chassis_form,
    )
    tier_base_stats = scale_base_stats_for_tier(best_species.base_stats, rarity_cls.tier)
    stats = apply_zero_sum_micro_drift(
        tier_base_stats,
        seed_hex,
        shrunk_axes,
        best_species.centroid_axes,
    )

    # Select horizontal core_2 sidegrade deterministically (exact same ability cost pts)
    sidegrade_bit = hashlib.sha256((seed_hex + ":sidegrade").encode("utf-8")).digest()[0] & 1
    abilities_list = list(best_species.abilities_primary)
    if sidegrade_bit == 1:
        abilities_list[2] = best_species.core_2_sidegrade

    # Audit every ability deterministically against 4 Counterplay Laws
    audited_abilities = [audit_and_attach(a) for a in abilities_list]
    abilities_pts = sum(a.budget_audit.computed_cost_pts for a in audited_abilities)
    stats_pts = rarity_cls.spec.stats_pts
    passive_pts = rarity_cls.spec.passive_pts
    total_pts = stats_pts + passive_pts + abilities_pts

    combat_budget = CombatBudget(
        total_pts=total_pts,
        stats_pts=stats_pts,
        passive_pts=passive_pts,
        abilities_pts=abilities_pts,
        stats=stats,
        passive_id=best_species.passive_id,
        rarity_tier=rarity_cls.tier,
        rarity_passive_id=rarity_cls.passive.passive_id if rarity_cls.passive else None,
        rarity_passive_label=rarity_cls.passive.label if rarity_cls.passive else None,
        rarity_passive_desc=rarity_cls.passive.description if rarity_cls.passive else None,
        xp_curve_mult=rarity_cls.spec.xp_curve_mult,
        evolution_stage=1,
        evolution_stat_mult=1.0,
        evolution_applied=False,
    )

    # 6. Morphology & Origin Swatch Card (zero stored photo bytes)
    morphology = _compile_morphology(ir, best_species, shrunk_axes)

    mat_dist = ir.inferred.material_family_dist.as_dict()
    top_mats = [
        k for k, v in sorted(mat_dist.items(), key=lambda kv: (-kv[1], kv[0])) if v >= 0.15
    ][:3]
    if not top_mats:
        top_mats = [dominant_material]

    swatch_card = OriginSwatchCard(
        generic_origin_label=_sanitize_origin_label(ir.observed.object_category_generic),
        material_tags=top_mats,
        swatch_hex_colors=swatch_hexes[:4],
        contour_kind=best_species.contour_kind,
    )

    m1_rig = resolve_m1_playable_rig(best_species.rig_archetype)
    rig_value: RigArchetype = m1_rig if m1_rig_compat else best_species.rig_archetype

    blueprint = CreatureBlueprint(
        specimen_id=resolved_specimen_id,
        species_id=best_species.species_id,
        display_name=best_species.display_name,
        taxonomy=CreatureTaxonomy(
            rig_archetype=rig_value,
            chassis_form=best_species.chassis_form,
            taxonomic_order=best_species.taxonomic_order,
            dominant_material=dominant_material,
            match_zone=match_zone,
            discovery_rarity_tier=cosmetic_rarity_tier,
            rarity_tier=rarity_cls.tier,
            rarity_score=rarity_cls.score,
            rarity_breakdown=rarity_cls.breakdown,
            is_first_discovery=bool(is_first_discovery),
            evolution_stage=1,
        ),
        morphology=morphology,
        shader_uniforms=shader_uniforms,
        personal_identity=personal_identity,
        combat_budget=combat_budget,
        abilities=audited_abilities,
        origin_swatch_card=swatch_card,
    )
    if evolution_stage > 1:
        blueprint = apply_evolution_stage_to_blueprint(blueprint, evolution_stage)

    return CompilationResult(
        blueprint=blueprint,
        m1_playable_rig=m1_rig,
        shrunk_axes=shrunk_axes,
        acoustic_gated=acoustic_gated,
        distance_milli=best_dist,
        sidegrade_selected=bool(sidegrade_bit),
    )
