"""Vision-Driven Intrinsic Object Rarity, Real Power Tiers, Rarity Passives & 3-Stage Evolution.

Cleanly separates two orthogonal concepts:
  1. Intrinsic Object Rarity Tier (`common` | `uncommon` | `rare` | `epic` | `mythic`):
     Classified directly by the Vision Model + deterministic physical scoring from WHAT the
     scanned subject actually is (scarcity, craftsmanship complexity, material preciousness,
     specimen uniqueness). Drives authentic Pokémon-BST-style power ceilings, XP curves, and
     signature rarity passive traits.
  2. Independent `★ FIRST DISCOVERY (PIONEER)` Badge (`is_first_discovery: bool`):
     Awarded whenever a player is the first to discover a novel species - regardless of whether
     that object is Common (e.g., an unseen plastic ladle) or Mythic!

Also defines 3-Stage Physical & Mechanical Evolution (`Stage I Awakened 1.00x`,
`Stage II Tempered +12%`, `Stage III Ascended +24%`), allowing a well-trained Stage III Common
or Uncommon with strong elemental reactions to rival and defeat an unevolved Rare/Epic!
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass

from scanmon_gateway.domain.models import (
    ChassisForm,
    CombatStats,
    CreatureBlueprint,
    MaterialFamily,
    PhysicalIR,
    RarityBreakdown,
    RarityTier,
)


@dataclass(frozen=True, slots=True)
class RarityPowerSpec:
    tier: RarityTier
    label: str
    min_total_pts: int
    max_total_pts: int
    stats_pts: int
    passive_pts: int
    xp_curve_mult: float
    color_hex: str
    min_score: int
    max_score: int
    grants_rarity_passive: bool
    mythic_iridescence: bool = False


RARITY_POWER_TIERS: dict[RarityTier, RarityPowerSpec] = {
    "common": RarityPowerSpec(
        tier="common",
        label="COMMON",
        min_total_pts=840,
        max_total_pts=930,
        stats_pts=300,
        passive_pts=100,
        xp_curve_mult=0.75,
        color_hex="#94A3B8",
        min_score=0,
        max_score=39,
        grants_rarity_passive=False,
    ),
    "uncommon": RarityPowerSpec(
        tier="uncommon",
        label="UNCOMMON",
        min_total_pts=940,
        max_total_pts=1060,
        stats_pts=350,
        passive_pts=150,
        xp_curve_mult=1.00,
        color_hex="#34D399",
        min_score=40,
        max_score=57,
        grants_rarity_passive=False,
    ),
    "rare": RarityPowerSpec(
        tier="rare",
        label="RARE",
        min_total_pts=1080,
        max_total_pts=1220,
        stats_pts=420,
        passive_pts=220,
        xp_curve_mult=1.25,
        color_hex="#3B82F6",
        min_score=58,
        max_score=73,
        grants_rarity_passive=True,
    ),
    "epic": RarityPowerSpec(
        tier="epic",
        label="EPIC",
        min_total_pts=1240,
        max_total_pts=1380,
        stats_pts=500,
        passive_pts=300,
        xp_curve_mult=1.50,
        color_hex="#A855F7",
        min_score=74,
        max_score=85,
        grants_rarity_passive=True,
    ),
    "mythic": RarityPowerSpec(
        tier="mythic",
        label="MYTHIC",
        min_total_pts=1400,
        max_total_pts=1560,
        stats_pts=580,
        passive_pts=390,
        xp_curve_mult=1.85,
        color_hex="#F5B841",
        min_score=86,
        max_score=100,
        grants_rarity_passive=True,
        mythic_iridescence=True,
    ),
}


@dataclass(frozen=True, slots=True)
class EvolutionStageSpec:
    stage: int
    title: str
    stat_mult: float
    base_xp_cost: int
    visual_upgrade: str


EVOLUTION_STAGES: dict[int, EvolutionStageSpec] = {
    1: EvolutionStageSpec(
        stage=1,
        title="Awakened",
        stat_mult=1.00,
        base_xp_cost=0,
        visual_upgrade="Base scanned object-chassis form",
    ),
    2: EvolutionStageSpec(
        stage=2,
        title="Tempered",
        stat_mult=1.12,
        base_xp_cost=120,
        visual_upgrade="Sculpted collar fins, orbital arc-rings & Stage II move specialization",
    ),
    3: EvolutionStageSpec(
        stage=3,
        title="Ascended",
        stat_mult=1.24,
        base_xp_cost=260,
        visual_upgrade="Floating halo crest, harmonic satellites & Master signature branch",
    ),
}


def compute_evolution_xp_cost(target_stage: int, rarity_tier: RarityTier) -> int:
    """Compute Resonance XP required to evolve into `target_stage` (Common evolves 25% faster!)."""
    spec = EVOLUTION_STAGES.get(max(1, min(3, int(target_stage))), EVOLUTION_STAGES[1])
    rarity = RARITY_POWER_TIERS.get(rarity_tier, RARITY_POWER_TIERS["uncommon"])
    return max(0, int(round(spec.base_xp_cost * rarity.xp_curve_mult)))


@dataclass(frozen=True, slots=True)
class RarityPassiveTrait:
    passive_id: str
    label: str
    description: str
    min_tier: RarityTier


# Curated Rarity Passive Traits for Rare (single-channel mastery), Epic (dual-channel synergy),
# and Mythic (signature heirloom passive) specimens.
_ARCHETYPE_PASSIVES: dict[str, RarityPassiveTrait] = {
    "film_camera": RarityPassiveTrait(
        passive_id="trait_shutter_focus",
        label="Shutter Focus",
        description="Locks aperture on windup: Optical & Kinetic strikes gain +15% poise break on primed foes.",
        min_tier="rare",
    ),
    "violin": RarityPassiveTrait(
        passive_id="trait_harmonic_resonance",
        label="Harmonic Resonance",
        description="Sustained string overtones amplify Acoustic & Fluid combo chains by +14%.",
        min_tier="rare",
    ),
    "acoustic_guitar": RarityPassiveTrait(
        passive_id="trait_harmonic_resonance",
        label="Harmonic Resonance",
        description="Resonant soundbox chords echo across plazas, boosting Acoustic reaction radius +18%.",
        min_tier="rare",
    ),
    "bonsai": RarityPassiveTrait(
        passive_id="trait_rooted_sap",
        label="Rooted Sap",
        description="Living botanical core regenerates +6% poise per second while anchored on Wet or Stone terrain.",
        min_tier="rare",
    ),
    "hand_bell": RarityPassiveTrait(
        passive_id="trait_bronze_overtone",
        label="Bronze Overtone",
        description="Cast-brass chimes ring twice on poise stagger, extending stagger vulnerability +0.6 s.",
        min_tier="rare",
    ),
    "wristwatch": RarityPassiveTrait(
        passive_id="trait_chrono_escapement",
        label="Chrono Escapement",
        description="Dual-Channel Synergy (Optical + Electric): Perfect Dodges trigger 1.35x Chrono Surge haste.",
        min_tier="epic",
    ),
    "pocket_watch": RarityPassiveTrait(
        passive_id="trait_chrono_escapement",
        label="Chrono Escapement",
        description="Dual-Channel Synergy (Optical + Electric): Perfect Dodges trigger 1.35x Chrono Surge haste.",
        min_tier="epic",
    ),
    "typewriter": RarityPassiveTrait(
        passive_id="trait_carriage_cascade",
        label="Carriage Cascade",
        description="Dual-Channel Synergy (Kinetic + Acoustic): Every 3rd mechanical strike fires a shockwave chime.",
        min_tier="epic",
    ),
    "glass_prism": RarityPassiveTrait(
        passive_id="trait_prismatic_synergy",
        label="Prismatic Synergy",
        description="Dual-Channel Synergy (Optical + Thermal): Refracted beams ignite Superheated surfaces for +18% burn.",
        min_tier="epic",
    ),
}

_FALLBACK_PASSIVE_BY_TIER_AND_FORM: dict[tuple[RarityTier, str], RarityPassiveTrait] = {
    ("rare", "OPTICAL"): RarityPassiveTrait(
        "trait_shutter_focus",
        "Shutter Focus",
        "Precision optics tighten strike focus for +15% poise break on primed targets.",
        "rare",
    ),
    ("rare", "ACOUSTIC"): RarityPassiveTrait(
        "trait_harmonic_resonance",
        "Harmonic Resonance",
        "Acoustic resonance reverberates across strikes, amplifying reaction chains +14%.",
        "rare",
    ),
    ("rare", "BOTANICAL"): RarityPassiveTrait(
        "trait_rooted_sap",
        "Rooted Sap",
        "Living organic core steadily restores poise while holding ground in active zones.",
        "rare",
    ),
    ("rare", "DEFAULT"): RarityPassiveTrait(
        "trait_artisan_temper",
        "Artisan Temper",
        "Fine multi-material craft boosts elemental reaction damage by +12%.",
        "rare",
    ),
    ("epic", "DEFAULT"): RarityPassiveTrait(
        "trait_dual_channel_synergy",
        "Dual-Channel Synergy",
        "Seamlessly chains primary & secondary physical channels for +16% reaction burst & faster cooldowns.",
        "epic",
    ),
    ("mythic", "DEFAULT"): RarityPassiveTrait(
        "trait_heirloom_sovereignty",
        "Heirloom Sovereignty",
        "Signature Mythic resonance: radiates iridescent aura (+18% reaction power, +12% poise guard, shimmer trail).",
        "mythic",
    ),
}


def resolve_rarity_passive(
    *,
    rarity_tier: RarityTier,
    object_category: str = "",
    chassis_form: ChassisForm = "VESSEL",
    dominant_material: MaterialFamily = "ceramic_mineral",
) -> RarityPassiveTrait | None:
    """Resolve the Rarity Passive Trait for Rare, Epic, and Mythic specimens (None for Common/Uncommon)."""
    spec = RARITY_POWER_TIERS[rarity_tier]
    if not spec.grants_rarity_passive:
        return None
    cat = object_category.lower()
    if rarity_tier == "mythic":
        if any(k in cat for k in ("astrolabe", "armillary", "chronometer", "orrery")):
            return RarityPassiveTrait(
                "trait_celestial_escapement",
                "Celestial Escapement",
                "Mythic heirloom horology: bends field zones into resonant gravity orbits (+20% reaction damage).",
                "mythic",
            )
        if any(k in cat for k in ("geode", "meteorite", "fossil", "crystal", "amethyst", "opal")):
            return RarityPassiveTrait(
                "trait_geologic_singularity",
                "Geologic Singularity",
                "Mythic mineral wonder: crystalline core refracts every elemental chain into iridescent shockwaves.",
                "mythic",
            )
        return _FALLBACK_PASSIVE_BY_TIER_AND_FORM[("mythic", "DEFAULT")]

    for kw, trait in (
        ("camera", _ARCHETYPE_PASSIVES["film_camera"]),
        ("rangefinder", _ARCHETYPE_PASSIVES["film_camera"]),
        ("violin", _ARCHETYPE_PASSIVES["violin"]),
        ("cello", _ARCHETYPE_PASSIVES["violin"]),
        ("guitar", _ARCHETYPE_PASSIVES["acoustic_guitar"]),
        ("bonsai", _ARCHETYPE_PASSIVES["bonsai"]),
        ("bell", _ARCHETYPE_PASSIVES["hand_bell"]),
        ("pocket watch", _ARCHETYPE_PASSIVES["pocket_watch"]),
        ("chronograph", _ARCHETYPE_PASSIVES["pocket_watch"]),
        ("watch", _ARCHETYPE_PASSIVES["wristwatch"]),
        ("typewriter", _ARCHETYPE_PASSIVES["typewriter"]),
        ("prism", _ARCHETYPE_PASSIVES["glass_prism"]),
    ):
        if kw in cat:
            if rarity_tier == "epic" and trait.min_tier == "rare":
                return RarityPassiveTrait(
                    f"{trait.passive_id}_synergy",
                    f"{trait.label} Synergy",
                    f"Dual-Channel Epic upgrade of {trait.label}: {trait.description}",
                    "epic",
                )
            return trait

    if rarity_tier == "epic":
        return _FALLBACK_PASSIVE_BY_TIER_AND_FORM[("epic", "DEFAULT")]
    if chassis_form == "PRISM":
        return _FALLBACK_PASSIVE_BY_TIER_AND_FORM[("rare", "OPTICAL")]
    if chassis_form == "RESONATOR":
        return _FALLBACK_PASSIVE_BY_TIER_AND_FORM[("rare", "ACOUSTIC")]
    if dominant_material == "organic_fibrous":
        return _FALLBACK_PASSIVE_BY_TIER_AND_FORM[("rare", "BOTANICAL")]
    return _FALLBACK_PASSIVE_BY_TIER_AND_FORM[("rare", "DEFAULT")]


# ---------------------------------------------------------------------------
# Intrinsic Object Rarity Classification (Vision + Deterministic Physical Prior)
# ---------------------------------------------------------------------------

# Baseline (scarcity, complexity, preciousness, uniqueness, rationale) priors by object keyword
_OBJECT_RARITY_PRIORS: tuple[tuple[tuple[str, ...], tuple[int, int, int, int, str]], ...] = (
    # MYTHIC (86..100): Extraordinary sculptural masterpieces, geological wonders, heirloom marvels
    (
        (
            "astrolabe", "armillary sphere", "meteorite", "amethyst geode", "crystal geode",
            "geode", "museum sculpture", "heirloom chronometer", "marine chronometer",
            "rare fossil", "ammonite fossil", "trilobite", "singing bowl", "orrery",
            "faberge", "celestial globe", "jade carving", "bronzed relic",
        ),
        (94, 90, 92, 95, "Extraordinary museum-grade heirloom or rare geological wonder."),
    ),
    # EPIC (74..85): Intricate horology, collectibles, sculptural optics, antique mechanical craft
    (
        (
            "pocket watch", "skeleton watch", "antique typewriter", "mechanical typewriter",
            "typewriter", "hand-cut crystal prism", "faceted glass prism", "crystal prism",
            "optical prism", "glass prism", "brass horn", "french horn", "saxophone",
            "sextant", "gramophone", "phonograph", "brass telescope", "microscope",
            "music box", "vintage bellows camera",
        ),
        (78, 84, 79, 80, "Intricate precision horology, antique mechanism, or hand-cut sculptural optics."),
    ),
    # RARE (58..73): Precision optical, musical, living botanical, or heritage instruments
    (
        (
            "rangefinder camera", "film camera", "35mm camera", "slr camera", "camera",
            "violin", "cello", "acoustic guitar", "classical guitar", "electric guitar", "guitar",
            "bonsai", "turntable", "record player", "retro synth", "synthesizer",
            "chime bell", "brass bell", "hand bell", "handbell", "mandolin", "ukulele",
            "trumpet", "flute", "fountain pen", "compass", "binoculars", "vintage radio",
        ),
        (65, 70, 64, 68, "Precision optical, acoustic musical, living botanical, or heritage specimen."),
    ),
    # UNCOMMON (40..57): Crafted / lifestyle gear, multi-part appliances & sporting goods
    (
        (
            "toaster", "skateboard", "longboard", "sneaker", "running shoe", "moka pot",
            "espresso pot", "espresso maker", "gamepad", "controller", "cast iron", "cast-iron",
            "dutch oven", "skillet", "tension spring", "coil spring", "induction coil",
            "desk lamp", "banker lamp", "headphones", "headset", "teapot", "kettle",
            "bicycle helmet", "coffee grinder", "mechanical keyboard", "boombox",
        ),
        (44, 54, 46, 48, "Multi-part crafted lifestyle gear or engineered mechanical everyday tool."),
    ),
    # COMMON (0..39): Everyday mass-produced household essentials
    (
        (
            "coffee mug", "ceramic mug", "stoneware mug", "mug", "teacup", "water bottle",
            "bottle", "cushion", "pillow", "bolster", "plush", "pen", "pencil", "ladle",
            "spoon", "fork", "bowl", "plate", "cup", "tumbler", "stone block", "curb block",
            "brick", "granite block", "towel", "sponge", "comb", "toothbrush", "notebook",
            "stapler", "eraser", "bucket",
        ),
        (18, 22, 24, 22, "Everyday utilitarian essential with rapid evolution growth curve."),
    ),
)


@dataclass(frozen=True, slots=True)
class RarityClassification:
    tier: RarityTier
    score: int
    breakdown: RarityBreakdown
    spec: RarityPowerSpec
    passive: RarityPassiveTrait | None


def tier_from_rarity_score(score: int) -> RarityTier:
    s = max(0, min(100, int(score)))
    if s >= 86:
        return "mythic"
    if s >= 74:
        return "epic"
    if s >= 58:
        return "rare"
    if s >= 40:
        return "uncommon"
    return "common"


def _deterministic_rarity_prior(
    ir: PhysicalIR,
    shrunk_axes: dict[str, float],
) -> tuple[int, int, int, int, str]:
    cat = re.sub(r"\s+", " ", ir.observed.object_category_generic.lower()).strip()
    padded = f" {cat} "
    for keywords, scores in _OBJECT_RARITY_PRIORS:
        for kw in keywords:
            if f" {kw} " in padded or kw in cat:
                return scores

    # Open-world fallback derived strictly from material preciousness, topology complexity & patina
    dom_mat = ir.inferred.material_family_dist.dominant_family()
    mat_base = {
        "polymer_plastic": 24,
        "elastomer_rubber": 28,
        "organic_fibrous": 36,
        "ceramic_mineral": 38,
        "composite_hybrid": 48,
        "metal_alloy": 52,
        "glass_crystalline": 64,
    }.get(dom_mat, 38)
    topo_tags = {t.tag for t in ir.observed.structural_topology}
    topo_complexity = 25 + min(45, len(topo_tags) * 14)
    if topo_tags & {"stringed", "faceted_polyhedron", "articulated_hinged"}:
        topo_complexity = min(88, topo_complexity + 16)
    patina_bonus = min(18, len([p for p in ir.observed.surface_appearance.patina_wear_cues if p != "clean_factory"]) * 6)
    scarcity = max(12, min(85, int(round(0.55 * mat_base + 0.45 * topo_complexity))))
    uniqueness = max(15, min(88, int(round(30 + patina_bonus + shrunk_axes.get("optical_reflectivity", 0.4) * 20))))
    return (
        scarcity,
        topo_complexity,
        mat_base,
        uniqueness,
        f"Classified from {dom_mat.replace('_', ' ')} material & structural complexity.",
    )


def classify_intrinsic_object_rarity(
    ir: PhysicalIR,
    shrunk_axes: dict[str, float],
    *,
    chassis_form: ChassisForm = "VESSEL",
) -> RarityClassification:
    """Classify intrinsic real-world object rarity combining Vision assessment + deterministic priors."""
    p_scarcity, p_craft, p_mat, p_uniq, p_rationale = _deterministic_rarity_prior(ir, shrunk_axes)
    va = ir.inferred.rarity_assessment

    if va is not None:
        # Vision model's assessment leads (70%) stabilized by deterministic physical priors (30%)
        # so brandless everyday mugs can never randomly jump to Mythic while true rare/epic/mythic
        # visual craftsmanship shines cleanly!
        scarcity = int(round(0.70 * va.real_world_scarcity + 0.30 * p_scarcity))
        craft = int(round(0.70 * va.craftsmanship_complexity + 0.30 * p_craft))
        precious = int(round(0.70 * va.material_preciousness + 0.30 * p_mat))
        uniqueness = int(round(0.70 * va.specimen_uniqueness + 0.30 * p_uniq))
        rationale = (va.rationale or p_rationale).strip()[:200]
    else:
        scarcity, craft, precious, uniqueness = p_scarcity, p_craft, p_mat, p_uniq
        rationale = p_rationale

    composite = int(
        round(
            0.34 * scarcity
            + 0.28 * craft
            + 0.20 * precious
            + 0.18 * uniqueness
        )
    )
    composite = max(0, min(100, composite))
    tier = tier_from_rarity_score(composite)
    spec = RARITY_POWER_TIERS[tier]
    dom_mat = ir.inferred.material_family_dist.dominant_family()
    passive = resolve_rarity_passive(
        rarity_tier=tier,
        object_category=ir.observed.object_category_generic,
        chassis_form=chassis_form,
        dominant_material=dom_mat,
    )
    breakdown = RarityBreakdown(
        real_world_scarcity=max(0, min(100, scarcity)),
        craftsmanship_complexity=max(0, min(100, craft)),
        material_preciousness=max(0, min(100, precious)),
        specimen_uniqueness=max(0, min(100, uniqueness)),
        rationale=rationale,
    )
    return RarityClassification(
        tier=tier,
        score=composite,
        breakdown=breakdown,
        spec=spec,
        passive=passive,
    )


def scale_base_stats_for_tier(
    base_stats_350: tuple[int, int, int, int, int],
    rarity_tier: RarityTier,
) -> tuple[int, int, int, int, int]:
    """Scale a 350-pt stat distribution cleanly to the rarity tier's exact `stats_pts` target."""
    target_sum = RARITY_POWER_TIERS[rarity_tier].stats_pts
    raw_sum = max(1, sum(base_stats_350))
    vals = [max(35, min(200, int(round(v * target_sum / raw_sum)))) for v in base_stats_350]
    diff = target_sum - sum(vals)
    idx = 0
    guard = 0
    while diff != 0 and guard < 1000:
        slot = idx % 5
        if diff > 0 and vals[slot] < 200:
            vals[slot] += 1
            diff -= 1
        elif diff < 0 and vals[slot] > 35:
            vals[slot] -= 1
            diff += 1
        idx += 1
        guard += 1
    return (vals[0], vals[1], vals[2], vals[3], vals[4])


def apply_evolution_stage_to_blueprint(
    blueprint: CreatureBlueprint,
    stage: int,
) -> CreatureBlueprint:
    """Return a copy of `blueprint` scaled cleanly to Evolution Stage 1 (1.00x), 2 (+12%), or 3 (+24%)."""
    clean_stage = max(1, min(3, int(stage)))
    evo = EVOLUTION_STAGES[clean_stage]
    cur_cb = blueprint.combat_budget
    cur_mult = cur_cb.evolution_stat_mult if cur_cb.evolution_applied else 1.0
    factor = evo.stat_mult / max(0.01, cur_mult)

    s = cur_cb.stats
    new_stats = CombatStats(
        coherence_max=max(35, min(240, int(round(s.coherence_max * factor)))),
        poise_max=max(35, min(240, int(round(s.poise_max * factor)))),
        speed_rating=max(35, min(240, int(round(s.speed_rating * factor)))),
        recovery_rating=max(35, min(240, int(round(s.recovery_rating * factor)))),
        capacity_rating=max(35, min(240, int(round(s.capacity_rating * factor)))),
    )
    new_tax = blueprint.taxonomy.model_copy(update={"evolution_stage": clean_stage})
    new_cb = cur_cb.model_copy(
        update={
            "stats": new_stats,
            "evolution_stage": clean_stage,
            "evolution_stat_mult": evo.stat_mult,
            "evolution_applied": clean_stage > 1,
        }
    )
    return blueprint.model_copy(update={"taxonomy": new_tax, "combat_budget": new_cb})
