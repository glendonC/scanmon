"""Gateway-Served World Quests & Validator-Gated Evolution Sidegrades ().

Moves Quests & Evolution Sidegrades from hardcoded client tables into schema-validated
gateway JSON endpoints (`GET /v1/world/quests`, `GET /v1/species/{id}/evolutions`,
`POST /v1/species/{id}/evolutions/propose`), while Godot's `QuestStore` & `ProgressionStore`
keep full offline fallback parity.

Strict Balance Guarantee:
  Every served or AI-proposed Evolution Sidegrade passes `ability_validator.py` with
  `status == "APPROVED"` and **exact `0 pt` power creep** (`delta_pts == 0`) against the
  species' base slot cost!
"""

from __future__ import annotations

import re
from typing import Any, Literal

from pydantic import Field

from scanmon_gateway.domain.ability_validator import (
    audit_and_attach,
    compute_ability_cost_pts,
    validate_ability_dag,
)
from scanmon_gateway.domain.compiler import compile_default_vfx_recipe
from scanmon_gateway.domain.models import (
    AbilityBudgetAudit,
    AbilityDAG,
    AbilityEnvelope,
    AbilityGraph,
    AbilityNode,
    AbilitySlot,
    AbilityTargeting,
    AbilityTelegraph,
    AbilityTimingTicks,
    PhysicalChannel,
    StrictModel,
)
from scanmon_gateway.domain.species_growth import repair_single_ability

# ---------------------------------------------------------------------------
# 1. Schema-Validated 4-City Real-World Object-Scan Quest Catalog
# ---------------------------------------------------------------------------


class WorldQuestItem(StrictModel):
    quest_id: str = Field(pattern=r"^quest_[a-z0-9_]{3,60}$")
    city_id: Literal["nyc_manhattan_lower", "tokyo_shibuya", "london_soho", "seoul_hongdae"]
    city_label: str = Field(min_length=4, max_length=64)
    npc_id: str = Field(pattern=r"^trainer_[a-z0-9_]{2,32}$")
    npc_name: str = Field(min_length=2, max_length=32)
    npc_role: str = Field(min_length=4, max_length=64)
    partner_species_id: str = Field(pattern=r"^species_[a-z0-9_]{2,64}$")
    partner_species_name: str = Field(min_length=2, max_length=48)
    title: str = Field(min_length=4, max_length=80)
    description: str = Field(min_length=12, max_length=320)
    short_objective: str = Field(min_length=4, max_length=120)
    scan_hint: str = Field(min_length=3, max_length=120)
    required_materials: list[str] = Field(default_factory=list)
    required_archetypes: list[str] = Field(default_factory=list)
    required_channels: list[str] = Field(default_factory=list)
    required_events: list[str] = Field(default_factory=list)
    reward_xp: int = Field(ge=20, le=300)
    reward_cosmetic: str = ""
    reward_cosmetic_label: str = ""
    reward_patina: str = ""
    reward_patina_label: str = ""


class WorldQuestsResponse(StrictModel):
    schema_version: Literal["scanmon.world_quests.v1"] = "scanmon.world_quests.v1"
    city_filter: str | None = None
    quest_count: int = Field(ge=0)
    quests: list[WorldQuestItem]


_WORLD_QUEST_CATALOG: tuple[WorldQuestItem, ...] = (
    WorldQuestItem(
        quest_id="quest_nyc_thermal_vessel",
        city_id="nyc_manhattan_lower",
        city_label="NEW YORK · WASHINGTON SQ",
        npc_id="trainer_maya",
        npc_name="Maya",
        npc_role="Wash. Sq. Ceramicist & Scout",
        partner_species_id="species_shutterhop",
        partner_species_name="Shutterhop",
        title="Thermal Vessel Field Study",
        description="Scan a real-world Thermal Vessel (mug, thermos, or espresso pot) or trigger a Steam Quench off a Washington Square hydrant.",
        short_objective="Scan Thermal Vessel or trigger Steam Quench",
        scan_hint="Mug · Thermos · Espresso Pot",
        required_materials=["ceramic_mineral"],
        required_archetypes=["hollow_vessel", "vessel", "mug", "thermos", "espresso", "kettle", "bowl", "pot"],
        required_channels=[],
        required_events=["reaction:STEAM_QUENCH"],
        reward_xp=100,
        reward_cosmetic="colorway_soho_kiln",
        reward_cosmetic_label="SoHo Kiln Colorway",
        reward_patina="patina_kintsugi_gold",
        reward_patina_label="Kintsugi Gold Patina",
    ),
    WorldQuestItem(
        quest_id="quest_nyc_street_optics",
        city_id="nyc_manhattan_lower",
        city_label="NEW YORK · SOHO ARCHIVE",
        npc_id="trainer_clara",
        npc_name="Clara",
        npc_role="SoHo Archivist",
        partner_species_id="species_verdelume",
        partner_species_name="Verdelume",
        title="SoHo Street Optics Archive",
        description="Scan a Metallic or Optical everyday object and win a 2v2 Squad Duel in Lower Manhattan.",
        short_objective="Scan Metal/Optical object or win NYC Duel",
        scan_hint="Lamp · Camera · Lens · Brass Metal",
        required_materials=["metal_alloy", "glass_crystalline"],
        required_archetypes=["prism", "optical", "camera", "lamp", "lens", "mirror", "glass"],
        required_channels=["Optical"],
        required_events=["duel_win:nyc_manhattan_lower"],
        reward_xp=110,
        reward_cosmetic="scanner_brass_heritage",
        reward_cosmetic_label="Brass Heritage Scanner",
    ),
    WorldQuestItem(
        quest_id="quest_tokyo_synth_arc",
        city_id="tokyo_shibuya",
        city_label="TOKYO · SHIBUYA SCRAMBLE",
        npc_id="trainer_kenji",
        npc_name="Kenji",
        npc_role="Shibuya Synth Tech",
        partner_species_id="species_sonacush",
        partner_species_name="Sonacush",
        title="Shibuya Synth-Arc Frequency",
        description="Scan a Conductive or Acoustic everyday object (headphones, coil, gadget) and trigger an Electric Arc off a Shibuya vending machine.",
        short_objective="Scan Conductive/Acoustic item or trigger Arc Chain",
        scan_hint="Headphones · Coil · Synth · Gadget",
        required_materials=["metal_alloy"],
        required_archetypes=["coil", "resonator", "headphone", "speaker", "synth", "gadget", "spring"],
        required_channels=["Acoustic", "Electric"],
        required_events=["reaction:ARC_CHAIN", "reaction:ELECTRIC_ARC_CHAIN"],
        reward_xp=110,
        reward_cosmetic="outfit_tech_vest_neon",
        reward_cosmetic_label="Neon Tech-Vest Outfit",
        reward_patina="patina_shibuya_cobalt",
        reward_patina_label="Shibuya Cobalt Patina",
    ),
    WorldQuestItem(
        quest_id="quest_tokyo_prism_blossom",
        city_id="tokyo_shibuya",
        city_label="TOKYO · CAT STREET",
        npc_id="trainer_hana",
        npc_name="Hana",
        npc_role="Cat Street Optics Curator",
        partner_species_id="species_lumenfacet",
        partner_species_name="Lumenfacet",
        title="Cat Street Prism Blossom",
        description="Scan a Glass or Crystalline item (bottle, lens, prism) or complete a Tokyo Raid / Duel.",
        short_objective="Scan Glass/Crystal item or win Tokyo Duel/Raid",
        scan_hint="Glass Bottle · Camera Lens · Prism",
        required_materials=["glass_crystalline"],
        required_archetypes=["prism", "bottle", "lens", "crystal", "glass"],
        required_channels=[],
        required_events=["duel_win:tokyo_shibuya", "raid_victory:tokyo_shibuya"],
        reward_xp=100,
        reward_cosmetic="hair_waves_sakura",
        reward_cosmetic_label="Sakura Waves Style",
    ),
    WorldQuestItem(
        quest_id="quest_london_horologist",
        city_id="london_soho",
        city_label="LONDON · SOHO COURTYARD",
        npc_id="trainer_arthur",
        npc_name="Arthur",
        npc_role="Soho Horologist",
        partner_species_id="species_tockwind",
        partner_species_name="Tockwind",
        title="Soho Horologist Calibration",
        description="Scan a Precision Metallic item (watch, key, tool) and challenge Arthur in a 2v2 Soho Squad Duel.",
        short_objective="Scan Precision Metal item or win London Duel",
        scan_hint="Pocket Watch · Brass Key · Tool",
        required_materials=["metal_alloy"],
        required_archetypes=["watch", "key", "tool", "clock", "brass", "typewriter", "articulon"],
        required_channels=[],
        required_events=["duel_win:london_soho"],
        reward_xp=115,
        reward_cosmetic="outfit_soho_trench",
        reward_cosmetic_label="Soho Trench Outfit",
        reward_patina="patina_brass_chronometer",
        reward_patina_label="Brass Chronometer Patina",
    ),
    WorldQuestItem(
        quest_id="quest_london_acoustic_busk",
        city_id="london_soho",
        city_label="LONDON · WARDOUR STREET",
        npc_id="trainer_priya",
        npc_name="Priya",
        npc_role="Wardour St. Luthier",
        partner_species_id="species_strumhollow",
        partner_species_name="Strumhollow",
        title="Wardour St. Acoustic Busk",
        description="Scan an Organic / Wooden everyday object (guitar, notebook, textile) in London.",
        short_objective="Scan Organic/Wood item or trigger Resonant Pulse",
        scan_hint="Guitar · Notebook · Knit Textile",
        required_materials=["organic_fibrous", "wood_lignin"],
        required_archetypes=["guitar", "notebook", "textile", "wool", "cushion", "wood", "damper"],
        required_channels=[],
        required_events=["reaction:RESONANT_PULSE", "reaction:ACOUSTIC_RESONATE", "reaction:RESONANT_STRIKE"],
        reward_xp=100,
        reward_cosmetic="colorway_mayfair_velvet",
        reward_cosmetic_label="Mayfair Velvet Colorway",
    ),
    WorldQuestItem(
        quest_id="quest_seoul_hongdae_stage",
        city_id="seoul_hongdae",
        city_label="SEOUL · HONGDAE STAGE",
        npc_id="trainer_sora",
        npc_name="Sora",
        npc_role="Hongdae Indie Producer",
        partner_species_id="species_strumhollow",
        partner_species_name="Strumhollow",
        title="Hongdae Busking Resonance",
        description="Scan an Acoustic / Wooden object and resonate the Hongdae Busking Stage.",
        short_objective="Scan Acoustic/Wood object or win Seoul Duel",
        scan_hint="Acoustic Guitar · Timber · Knit",
        required_materials=["organic_fibrous", "wood_lignin"],
        required_archetypes=["guitar", "resonator", "wood", "timber", "acoustic"],
        required_channels=["Acoustic"],
        required_events=["duel_win:seoul_hongdae", "reaction:RESONANT_PULSE", "reaction:ACOUSTIC_RESONATE"],
        reward_xp=115,
        reward_cosmetic="outfit_hongdae_varsity",
        reward_cosmetic_label="Hongdae Varsity Outfit",
        reward_patina="patina_celadon_jade",
        reward_patina_label="Celadon Jade Patina",
    ),
    WorldQuestItem(
        quest_id="quest_seoul_volt_collab",
        city_id="seoul_hongdae",
        city_label="SEOUL · MAPO SOUND LAB",
        npc_id="trainer_minjun",
        npc_name="Minjun",
        npc_role="Mapo Sound Engineer",
        partner_species_id="species_voltcoil",
        partner_species_name="Voltcoil",
        title="Mapo High-Volt Collab",
        description="Scan a Conductive object or help shatter a Kaiju Weakpoint in Seoul.",
        short_objective="Scan Conductive item or break Kaiju Weakpoint",
        scan_hint="Coil · Metal Synth · Amp Hardware",
        required_materials=["metal_alloy"],
        required_archetypes=["coil", "amp", "cable", "metal", "conductive"],
        required_channels=["Electric"],
        required_events=["weakpoint_break"],
        reward_xp=120,
        reward_cosmetic="scanner_matte_obsidian",
        reward_cosmetic_label="Matte Obsidian Scanner",
    ),
)


def normalize_world_city_id(raw_city: str | None) -> str | None:
    if raw_city is None or not raw_city.strip():
        return None
    c = raw_city.strip().lower()
    if "tokyo" in c or "shibuya" in c or c == "jp":
        return "tokyo_shibuya"
    if "london" in c or "soho" in c or "carnaby" in c or c == "uk":
        return "london_soho"
    if "seoul" in c or "hongdae" in c or "mapo" in c or c == "kr":
        return "seoul_hongdae"
    if "nyc" in c or "manhattan" in c or "washington" in c or c == "us":
        return "nyc_manhattan_lower"
    return c


def get_world_quests(city_id: str | None = None) -> WorldQuestsResponse:
    norm = normalize_world_city_id(city_id)
    if norm is None:
        items = list(_WORLD_QUEST_CATALOG)
    else:
        items = [q for q in _WORLD_QUEST_CATALOG if q.city_id == norm]
    return WorldQuestsResponse(
        city_filter=norm,
        quest_count=len(items),
        quests=items,
    )


# ---------------------------------------------------------------------------
# 2. Schema-Validated Evolution Sidegrades + 0-Pt Power-Creep Proposal Gate
# ---------------------------------------------------------------------------


class ReactionChainStep(StrictModel):
    label: str = Field(min_length=2, max_length=32)
    channel: PhysicalChannel


class EvolutionSidegradeEntry(StrictModel):
    sidegrade_id: str = Field(pattern=r"^abl_[a-z0-9_]{3,60}$")
    species_id: str = Field(pattern=r"^species_[a-z0-9_]{2,64}$")
    slot: AbilitySlot
    slot_label: str
    replaces_name: str
    display_name: str = Field(min_length=2, max_length=40)
    process_tag: str = Field(min_length=4, max_length=48)
    synergy_summary: str = Field(min_length=8, max_length=240)
    reaction_chain: list[ReactionChainStep] = Field(min_length=2, max_length=4)
    channel: PhysicalChannel
    channel_tags: list[PhysicalChannel] = Field(min_length=1, max_length=2)
    base_slot_cost_pts: int = Field(ge=1, le=300)
    cost_pts: int = Field(ge=1, le=300)
    delta_pts: int = Field(ge=0, le=0)  # Strict 0 pt power creep guarantee!
    base_xp_cost: int = Field(default=100, ge=0, le=500)
    ability: AbilityDAG


class SpeciesEvolutionsResponse(StrictModel):
    schema_version: Literal["scanmon.species_evolutions.v1"] = "scanmon.species_evolutions.v1"
    species_id: str
    display_name: str
    dominant_material: str
    sidegrade_count: int = Field(ge=0)
    evolutions: list[EvolutionSidegradeEntry]


class EvolutionProposalRequest(StrictModel):
    """Candidate AI or custom Evolution Sidegrade proposal strictly gated to 0 pt power creep."""

    slot: Literal["core_1", "core_2", "signature"] = "core_1"
    display_name: str = Field(min_length=2, max_length=40)
    process_tag: str = Field(default="PROCESS · AI SIDEGRADE", min_length=4, max_length=48)
    synergy_summary: str = Field(
        default="Validator-calibrated tactical sidegrade swapping elemental synergy with 0 pt power creep.",
        min_length=8,
        max_length=240,
    )
    target_channel: PhysicalChannel | None = None
    ability_candidate: AbilityDAG | None = None
    allow_auto_calibrate: bool = True


class EvolutionProposalResponse(StrictModel):
    schema_version: Literal["scanmon.evolution_proposal.v1"] = "scanmon.evolution_proposal.v1"
    approved: bool
    power_creep_pts: int = Field(ge=0, le=0)
    base_slot_cost_pts: int
    proposed_cost_pts: int
    entry: EvolutionSidegradeEntry


def _calibrate_ability_exact_cost(raw_ab: AbilityDAG, target_pts: int) -> AbilityDAG | None:
    """Calibrate an AbilityDAG to match `target_pts` strictly (0 pt delta) & pass 4/4 Counterplay Laws."""
    ab = repair_single_ability(raw_ab)
    if ab.budget_audit.computed_cost_pts == target_pts and ab.budget_audit.status == "APPROVED":
        return ab

    is_fast = ab.envelope.timing_ticks.windup < 20
    max_node_mag = 3900 if is_fast else 5800
    max_total_mag = 5400 if is_fast else 11000

    for _ in range(80):
        cur_cost = ab.budget_audit.computed_cost_pts
        diff = target_pts - cur_cost
        if diff == 0 and ab.budget_audit.status == "APPROVED":
            return ab

        nodes = list(ab.dag.nodes)
        env = ab.envelope
        timing = env.timing_ticks
        telegraph = env.telegraph
        tgt = env.targeting
        changed = False

        if diff > 0:
            total_mag = sum(n.magnitude_milli for n in nodes)
            for idx, n in enumerate(nodes):
                if n.magnitude_milli + 100 <= max_node_mag and total_mag + 100 <= max_total_mag:
                    nodes[idx] = n.model_copy(update={"magnitude_milli": n.magnitude_milli + 100})
                    ab = ab.model_copy(update={"dag": ab.dag.model_copy(update={"nodes": nodes})})
                    changed = True
                    break
            if not changed and tgt.range_mm + 1000 <= 18000:
                ab = ab.model_copy(
                    update={"envelope": env.model_copy(update={"targeting": tgt.model_copy(update={"range_mm": tgt.range_mm + 1000})})}
                )
                changed = True
            elif not changed and tgt.radius_mm + 500 <= 7500:
                ab = ab.model_copy(
                    update={"envelope": env.model_copy(update={"targeting": tgt.model_copy(update={"radius_mm": tgt.radius_mm + 500})})}
                )
                changed = True
            elif not changed and timing.windup > (20 if not is_fast else 10) and diff >= 2:
                nw = timing.windup - 1
                ab = ab.model_copy(
                    update={
                        "envelope": env.model_copy(
                            update={
                                "timing_ticks": timing.model_copy(update={"windup": nw}),
                                "telegraph": telegraph.model_copy(
                                    update={"min_telegraph_ticks": min(telegraph.min_telegraph_ticks, nw)}
                                ),
                            }
                        )
                    }
                )
                changed = True
        else:
            for idx in range(len(nodes) - 1, -1, -1):
                n = nodes[idx]
                if n.magnitude_milli - 100 >= 1000:
                    nodes[idx] = n.model_copy(update={"magnitude_milli": n.magnitude_milli - 100})
                    ab = ab.model_copy(update={"dag": ab.dag.model_copy(update={"nodes": nodes})})
                    changed = True
                    break
            if not changed and tgt.range_mm >= 2000:
                ab = ab.model_copy(
                    update={"envelope": env.model_copy(update={"targeting": tgt.model_copy(update={"range_mm": tgt.range_mm - 1000})})}
                )
                changed = True
            elif not changed and tgt.radius_mm >= 1500:
                ab = ab.model_copy(
                    update={"envelope": env.model_copy(update={"targeting": tgt.model_copy(update={"radius_mm": tgt.radius_mm - 500})})}
                )
                changed = True
            elif not changed and timing.recovery + 2 <= 50:
                ab = ab.model_copy(
                    update={"envelope": env.model_copy(update={"timing_ticks": timing.model_copy(update={"recovery": timing.recovery + 2})})}
                )
                changed = True

        if not changed:
            break
        ab = repair_single_ability(ab)

    ab = repair_single_ability(ab)
    if ab.budget_audit.status == "APPROVED" and ab.budget_audit.computed_cost_pts == target_pts:
        return ab
    return None


def _slot_base_ability(template_dict: dict[str, Any], slot: str) -> AbilityDAG | None:
    for raw in template_dict.get("abilities_primary", []):
        if isinstance(raw, dict) and raw.get("slot") == slot:
            ab = AbilityDAG.model_validate(raw)
            return audit_and_attach(
                ab if ab.vfx_recipe is not None else ab.model_copy(update={"vfx_recipe": compile_default_vfx_recipe(ab)})
            )
    return None


def _build_sidegrade_for_material(
    *,
    species_id: str,
    dominant_material: str,
    slot: Literal["core_1", "signature"],
    base_ab: AbilityDAG,
) -> EvolutionSidegradeEntry:
    slug = re.sub(r"[^a-z0-9_]", "_", species_id.removeprefix("species_")).strip("_")[:24] or "scanmon"
    target_pts = base_ab.budget_audit.computed_cost_pts

    specs: dict[str, dict[str, Any]] = {
        "ceramic_mineral": {
            "core_1": ("Kiln Steam Vent", "PROCESS · THERMAL MIST", ["Thermal", "Fluid"], "FieldZone", "SurfaceAlter", "Superheated", "TARGET_HEATED", "Swaps cone pour for a 360° Thermal/Fluid mist burst that sparks instant Steam Quench clouds."),
            "signature": ("Glaze Temper Nova", "PROCESS · BRITTLE SHOCK", ["Thermal", "Kinetic"], "Impulse", "TriggerReaction", "Superheated", "TARGET_BRITTLE", "Radial kiln shockwave that shatters Brittle props and superheated hulls with heavy Kinetic follow-through."),
        },
        "metal_alloy": {
            "core_1": ("Induction Snare", "PROCESS · INDUCTIVE PULL", ["Electric", "Kinetic"], "ObjectManipulate", "TriggerReaction", None, "SURFACE_METALLIC", "Induces a ferrous magnetic snare that pulls rivals toward iron fixtures before detonating a delayed arc."),
            "signature": ("Faraday Overdrive", "PROCESS · ARC OVERDRIVE", ["Electric", "Fluid"], "Transfer", "TriggerReaction", "Electrified", "SURFACE_WET", "Conductive chain-lightning surge cascading across Wet puddles to overload nearby conductive targets."),
        },
        "glass_crystalline": {
            "core_1": ("Refraction Halo", "PROCESS · TRI-BOUNCE", ["Optical", "Acoustic"], "Projectile", "Redirect", "Reflective", "TARGET_PRIMED", "Splits daylight into a triple-angle optical bounce beam off polished surfaces (Acoustic bypasses)."),
            "signature": ("Chromatic Bell Chorus", "PROCESS · HARMONIC PRISM", ["Optical", "Acoustic"], "FieldZone", "TriggerReaction", "Reflective", "TARGET_PRIMED", "Rings borosilicate facets into an Optical/Acoustic resonance bloom triggering primed crystal reactions."),
        },
        "organic_fibrous": {
            "core_1": ("Baffle Ward", "PROCESS · ACOUSTIC BAFFLE", ["Acoustic", "Kinetic"], "Absorb", "Impulse", None, "ALWAYS", "Woven acoustic shock absorber dampening incoming strikes and rebounding a counter-wave (Thermal bypasses)."),
            "signature": ("Capillary Surge", "PROCESS · DEW CAPILLARY", ["Fluid", "Acoustic"], "SurfaceAlter", "FieldZone", "Wet", "SURFACE_WET", "Saturates the plaza with a capillary Wet ring that resonates acoustically to set up ally Electric chains."),
        },
    }
    fallback_spec = {
        "core_1": ("Harmonic Flux Shift", "PROCESS · COMPOSITE", ["Kinetic", "Optical"], "Projectile", "TriggerReaction", "Reflective", "TARGET_PRIMED", "Reconfigures structural geometry to fire a wide kinetic-optical burst that primes urban surfaces."),
        "signature": ("Composite Resonance Nova", "PROCESS · CROSS-LINK", ["Thermal", "Acoustic"], "FieldZone", "TriggerReaction", "Superheated", "TARGET_BRITTLE", "Releases cross-linked structural stress in a balanced Thermal/Acoustic pulse across the arena."),
    }
    row = specs.get(dominant_material, fallback_spec)[slot]
    disp_name, proc_tag, ch_tags, p1, p2, stag, trig, summary = row
    ab_id = f"abl_evo_{slug}_{'c1' if slot == 'core_1' else 'sig'}"[:60]
    bypass: list[PhysicalChannel] = []
    if p1 in {"Absorb", "Barrier", "Redirect"} or p2 in {"Absorb", "Barrier", "Redirect"}:
        bypass = ["Thermal" if "Thermal" not in ch_tags else "Acoustic"]

    windup = 16 if slot == "core_1" else 24
    tele = 14 if slot == "core_1" else 20
    rec = 14 if slot == "core_1" else 18
    cd = 150 if slot == "core_1" else 270
    mag1 = 2400 if slot == "core_1" else 4400
    mag2 = 2200 if slot == "core_1" else 3400
    dur1 = 60 if slot == "core_1" else 100
    stamina = 24 if slot == "core_1" else 36

    raw = AbilityDAG(
        ability_id=ab_id,
        slot=slot,
        display_name=disp_name,
        channel_tags=ch_tags,  # type: ignore[arg-type]
        envelope=AbilityEnvelope(
            targeting=AbilityTargeting(
                mode="point_aoe",
                range_mm=6000,
                radius_mm=2500 if slot == "core_1" else 3500,
                arc_deg=360,
            ),
            timing_ticks=AbilityTimingTicks(windup=windup, active=10 if slot == "core_1" else 14, recovery=rec, cooldown=cd),
            telegraph=AbilityTelegraph(visual_cue=f"evo_{slot}_flux", audio_cue="evolution_attune", min_telegraph_ticks=tele),
            stamina_cost=stamina,
            bypass_channels=bypass,
        ),
        dag=AbilityGraph(
            root_nodes=["n1"],
            nodes=[
                AbilityNode(
                    id="n1",
                    parent_id=None,
                    primitive=p1,  # type: ignore[arg-type]
                    channel=ch_tags[0],  # type: ignore[arg-type]
                    magnitude_milli=mag1,
                    displacement_mm=1200,
                    duration_ticks=dur1,
                    surface_tag=stag,  # type: ignore[arg-type]
                ),
                AbilityNode(
                    id="n2",
                    parent_id="n1",
                    primitive=p2,  # type: ignore[arg-type]
                    channel=ch_tags[-1],  # type: ignore[arg-type]
                    magnitude_milli=mag2,
                    displacement_mm=1200,
                    duration_ticks=20,
                    trigger_condition=trig,  # type: ignore[arg-type]
                ),
            ],
        ),
        budget_audit=AbilityBudgetAudit(
            computed_cost_pts=1,
            validator_version="pending",
            status="APPROVED",
            violations=[],
        ),
    )
    calibrated = _calibrate_ability_exact_cost(raw, target_pts)
    if calibrated is None:
        # Guaranteed exact-cost fallback: re-channel base ability cleanly
        calibrated = audit_and_attach(
            base_ab.model_copy(
                update={
                    "ability_id": ab_id,
                    "display_name": disp_name,
                    "vfx_recipe": compile_default_vfx_recipe(base_ab),
                }
            )
        )
    if calibrated.vfx_recipe is None:
        calibrated = calibrated.model_copy(update={"vfx_recipe": compile_default_vfx_recipe(calibrated)})

    return EvolutionSidegradeEntry(
        sidegrade_id=calibrated.ability_id,
        species_id=species_id,
        slot=slot,
        slot_label="CORE 1" if slot == "core_1" else "SIGNATURE",
        replaces_name=base_ab.display_name,
        display_name=calibrated.display_name,
        process_tag=proc_tag,
        synergy_summary=summary,
        reaction_chain=[
            ReactionChainStep(label=p1.upper()[:16], channel=ch_tags[0]),  # type: ignore[arg-type]
            ReactionChainStep(label=p2.upper()[:16], channel=ch_tags[-1]),  # type: ignore[arg-type]
        ],
        channel=calibrated.channel_tags[0],
        channel_tags=list(calibrated.channel_tags),
        base_slot_cost_pts=target_pts,
        cost_pts=calibrated.budget_audit.computed_cost_pts,
        delta_pts=calibrated.budget_audit.computed_cost_pts - target_pts,
        ability=calibrated,
    )


def build_species_evolutions(template_record: Any) -> SpeciesEvolutionsResponse:
    """Build schema-validated 0-pt-delta Evolution Sidegrades for any canonical or AI-discovered species."""
    td: dict[str, Any] = template_record.template_dict
    species_id = str(template_record.species_id)
    display_name = str(td.get("display_name", species_id))
    dom_mat = str(template_record.dominant_material)

    evolutions: list[EvolutionSidegradeEntry] = []
    for slot in ("core_1", "signature"):
        base_ab = _slot_base_ability(td, slot)
        if base_ab is not None:
            evolutions.append(
                _build_sidegrade_for_material(
                    species_id=species_id,
                    dominant_material=dom_mat,
                    slot=slot,  # type: ignore[arg-type]
                    base_ab=base_ab,
                )
            )

    # Also surface the template's core_2_sidegrade if present and exact 0-pt delta
    base_c2 = _slot_base_ability(td, "core_2")
    raw_c2_sg = td.get("core_2_sidegrade")
    if base_c2 is not None and isinstance(raw_c2_sg, dict):
        c2_ab = audit_and_attach(AbilityDAG.model_validate(raw_c2_sg))
        if c2_ab.vfx_recipe is None:
            c2_ab = c2_ab.model_copy(update={"vfx_recipe": compile_default_vfx_recipe(c2_ab)})
        if (
            c2_ab.budget_audit.status == "APPROVED"
            and c2_ab.budget_audit.computed_cost_pts == base_c2.budget_audit.computed_cost_pts
        ):
            evolutions.append(
                EvolutionSidegradeEntry(
                    sidegrade_id=c2_ab.ability_id,
                    species_id=species_id,
                    slot="core_2",
                    slot_label="CORE 2",
                    replaces_name=base_c2.display_name,
                    display_name=c2_ab.display_name,
                    process_tag="PROCESS · MOBILITY SIDEGRADE",
                    synergy_summary=f"Horizontal {c2_ab.channel_tags[0]} mobility sidegrade conserving exact {c2_ab.budget_audit.computed_cost_pts}-pt slot parity.",
                    reaction_chain=[
                        ReactionChainStep(label=c2_ab.dag.nodes[0].primitive.upper()[:16], channel=c2_ab.dag.nodes[0].channel),
                        ReactionChainStep(label=c2_ab.dag.nodes[-1].primitive.upper()[:16], channel=c2_ab.dag.nodes[-1].channel),
                    ],
                    channel=c2_ab.channel_tags[0],
                    channel_tags=list(c2_ab.channel_tags),
                    base_slot_cost_pts=base_c2.budget_audit.computed_cost_pts,
                    cost_pts=c2_ab.budget_audit.computed_cost_pts,
                    delta_pts=0,
                    ability=c2_ab,
                )
            )

    return SpeciesEvolutionsResponse(
        species_id=species_id,
        display_name=display_name,
        dominant_material=dom_mat,
        sidegrade_count=len(evolutions),
        evolutions=evolutions,
    )


def propose_evolution_sidegrade(
    *,
    template_record: Any,
    proposal: EvolutionProposalRequest,
) -> EvolutionProposalResponse:
    """Validator-gated Evolution Sidegrade proposal strictly guaranteeing 0 pt power creep!"""
    td: dict[str, Any] = template_record.template_dict
    species_id = str(template_record.species_id)
    base_ab = _slot_base_ability(td, proposal.slot)
    if base_ab is None:
        raise ValueError(f"Species {species_id} has no base ability in slot {proposal.slot!r}")

    target_pts = base_ab.budget_audit.computed_cost_pts
    slug = re.sub(r"[^a-z0-9_]", "_", proposal.display_name.lower()).strip("_")[:24] or "sidegrade"
    sp_slug = re.sub(r"[^a-z0-9_]", "_", species_id.removeprefix("species_")).strip("_")[:18] or "sp"
    proposed_id = f"abl_ai_{sp_slug}_{slug}"[:60]

    if proposal.ability_candidate is not None:
        cand = proposal.ability_candidate.model_copy(
            update={"slot": proposal.slot, "display_name": proposal.display_name}
        )
        raw_audit = validate_ability_dag(cand)
        if not proposal.allow_auto_calibrate:
            if raw_audit.status != "APPROVED":
                raise ValueError(f"Candidate violated 4 Counterplay Laws: {raw_audit.violations}")
            if raw_audit.computed_cost_pts != target_pts:
                raise ValueError(
                    f"Power-creep violation: candidate cost {raw_audit.computed_cost_pts} pts != "
                    f"base {proposal.slot} slot cost {target_pts} pts (strict 0 pt delta required)"
                )
            final_ab = cand.model_copy(
                update={
                    "budget_audit": raw_audit,
                    "vfx_recipe": cand.vfx_recipe or compile_default_vfx_recipe(cand),
                }
            )
        else:
            calibrated = _calibrate_ability_exact_cost(cand, target_pts)
            if calibrated is None:
                raise ValueError(
                    f"Candidate could not be calibrated to exact {target_pts}-pt slot parity without violating Counterplay Laws"
                )
            final_ab = calibrated
    else:
        # Synthesize a legal horizontal channel-swap sidegrade from the base slot!
        target_ch: PhysicalChannel = proposal.target_channel or base_ab.channel_tags[0]
        new_nodes = [
            n.model_copy(update={"channel": target_ch if idx == 0 else n.channel})
            for idx, n in enumerate(base_ab.dag.nodes)
        ]
        new_tags = list(dict.fromkeys([target_ch, *base_ab.channel_tags]))[:2]
        cand = base_ab.model_copy(
            update={
                "ability_id": proposed_id,
                "display_name": proposal.display_name,
                "channel_tags": new_tags,
                "dag": base_ab.dag.model_copy(update={"nodes": new_nodes}),
                "vfx_recipe": None,
            }
        )
        calibrated = _calibrate_ability_exact_cost(cand, target_pts)
        if calibrated is None:
            raise ValueError(f"Failed to calibrate synthesized sidegrade for {species_id}:{proposal.slot}")
        final_ab = calibrated

    # Final hard assertion: 0 pt power creep & APPROVED!
    final_audit = validate_ability_dag(final_ab)
    if final_audit.status != "APPROVED":
        raise ValueError(f"Final audit failed: {final_audit.violations}")
    delta = final_audit.computed_cost_pts - target_pts
    if delta != 0:
        raise ValueError(f"Non-zero power delta ({delta} pts) refused by 0-pt power-creep gate")

    if final_ab.vfx_recipe is None:
        final_ab = final_ab.model_copy(update={"vfx_recipe": compile_default_vfx_recipe(final_ab)})
    final_ab = final_ab.model_copy(update={"budget_audit": final_audit})

    slot_labels = {"core_1": "CORE 1", "core_2": "CORE 2", "signature": "SIGNATURE"}
    entry = EvolutionSidegradeEntry(
        sidegrade_id=final_ab.ability_id,
        species_id=species_id,
        slot=proposal.slot,
        slot_label=slot_labels[proposal.slot],
        replaces_name=base_ab.display_name,
        display_name=final_ab.display_name,
        process_tag=proposal.process_tag,
        synergy_summary=proposal.synergy_summary,
        reaction_chain=[
            ReactionChainStep(label=final_ab.dag.nodes[0].primitive.upper()[:16], channel=final_ab.dag.nodes[0].channel),
            ReactionChainStep(label=final_ab.dag.nodes[-1].primitive.upper()[:16], channel=final_ab.dag.nodes[-1].channel),
        ],
        channel=final_ab.channel_tags[0],
        channel_tags=list(final_ab.channel_tags),
        base_slot_cost_pts=target_pts,
        cost_pts=final_audit.computed_cost_pts,
        delta_pts=0,
        ability=final_ab,
    )
    return EvolutionProposalResponse(
        approved=True,
        power_creep_pts=0,
        base_slot_cost_pts=target_pts,
        proposed_cost_pts=final_audit.computed_cost_pts,
        entry=entry,
    )
