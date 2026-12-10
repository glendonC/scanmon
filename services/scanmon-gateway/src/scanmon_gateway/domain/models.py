"""Strict Pydantic v2 domain models conforming 100% to Scanmon frozen JSON Schemas v1.

Zero legacy `element_primary` fields exist anywhere in these models.
"""

from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

# ---------------------------------------------------------------------------
# Shared Enums / Literals
# ---------------------------------------------------------------------------

SafetyVerdict = Literal[
    "safe",
    "reject_human_minor",
    "reject_pet",
    "reject_pii",
    "reject_unsafe",
]

IpRiskLevel = Literal["none", "brand_logo", "protected_character"]

TopologyTag = Literal[
    "hollow_vessel",
    "looped_handle",
    "helical_coiled",
    "elongated_filament",
    "faceted_polyhedron",
    "sharp_bevel",
    "hollow_bell_dome",
    "aerodynamic_vane",
    "articulated_hinged",
    "monolithic_block",
    "soft_cushioned",
    "porous_mesh",
    "stringed",
]

TranslucencyClass = Literal["opaque", "translucent", "transparent"]

PatinaWearCue = Literal[
    "clean_factory",
    "rim_chip",
    "kiln_speckle",
    "brushed_grain",
    "verdigris_oxidation",
    "surface_scratches",
    "knitted_pile",
    "caustic_prism",
    "weathered_moss",
]

PatternKind = Literal["solid", "banded", "speckled", "woven", "ribbed", "faceted"]

ScaleReferenceBasis = Literal["depth_sensor_fused", "monocular_prior", "unknown"]

MaterialFamily = Literal[
    "ceramic_mineral",
    "metal_alloy",
    "glass_crystalline",
    "polymer_plastic",
    "elastomer_rubber",
    "organic_fibrous",
    "composite_hybrid",
]

EvidenceBasis = Literal[
    "observed_visual",
    "sensor_fused",
    "inferred_from_object_class",
    "prior_default",
    "unknown",
]

RigArchetype = Literal[
    "biped_hopper",
    "quadruped",
    "avian_winged",
    "serpentine",
    "arachnid_multi",
    "floating_construct",
]

M1PlayableRig = Literal["biped_hopper", "quadruped", "floating_construct"]

ChassisForm = Literal[
    "VESSEL",
    "COIL",
    "PRISM",
    "RESONATOR",
    "VANE",
    "ARTICULON",
    "BULWARK",
    "DAMPER",
]

MatchZone = Literal["core_match", "divergent_morph", "wild_anomaly"]

DiscoveryRarityTier = Literal["raw", "tempered", "artisanal", "iconic"]

RarityTier = Literal["common", "uncommon", "rare", "epic", "mythic"]

ALL_RARITY_TIERS: tuple[RarityTier, ...] = ("common", "uncommon", "rare", "epic", "mythic")

ShaderVariant = Literal[
    "ceramic_mineral",
    "metal_iridescent",
    "organic_fibrous",
    "glass_resonant",
]

Temperament = Literal["curious", "bold", "mischievous", "serene", "vigilant"]

VoiceTimbre = Literal[
    "ceramic_chime",
    "metallic_ping",
    "felt_thump",
    "glass_harmonic",
    "wood_marimba",
]

PhysicalChannel = Literal[
    "Kinetic",
    "Electric",
    "Thermal",
    "Acoustic",
    "Optical",
    "Fluid",
]

AbilitySlot = Literal["basic", "core_1", "core_2", "signature"]

TargetingMode = Literal[
    "self",
    "melee_arc",
    "line_projectile",
    "cone_ground",
    "point_aoe",
    "dash_vector",
]

AbilityPrimitive = Literal[
    "Impulse",
    "Projectile",
    "FieldZone",
    "SurfaceAlter",
    "DashMod",
    "Redirect",
    "Absorb",
    "Transfer",
    "ObjectManipulate",
    "StateShift",
    "Barrier",
    "TriggerReaction",
]

SurfaceTag = Literal["Wet", "Electrified", "Superheated", "Reflective", "LowFriction"]

TriggerCondition = Literal[
    "ALWAYS",
    "TARGET_BRITTLE",
    "TARGET_CONDUCTIVE",
    "TARGET_WET",
    "TARGET_HEATED",
    "TARGET_PRIMED",
    "SURFACE_WET",
    "SURFACE_METALLIC",
    "THERMAL_SHOCK_DELTA",
]

AuditStatus = Literal["APPROVED", "REJECTED"]

VfxProfile = Literal[
    "beam",
    "orb_volley",
    "cone_sweep",
    "ground_geyser",
    "shock_ring",
    "orbit_shards",
]

TransientKind = Literal[
    "ceramic_tap",
    "metal_ring",
    "wood_knock",
    "glass_ping",
    "spring_twang",
    "felt_puff",
    "mechanical_click",
]

BodyMode = Literal["host_rig", "object_chassis"]

FaceArchetype = Literal[
    "aperture_lens_iris",
    "led_pixel_visor",
    "glowing_slot_eyes",
    "acoustic_fhole_eyes",
    "carved_ceramic_eyes",
    "watch_dial_eyes",
    "button_stitch_eyes",
    "sticker_decal_eyes",
]

ALL_FACE_ARCHETYPES: tuple[FaceArchetype, ...] = (
    "aperture_lens_iris",
    "led_pixel_visor",
    "glowing_slot_eyes",
    "acoustic_fhole_eyes",
    "carved_ceramic_eyes",
    "watch_dial_eyes",
    "button_stitch_eyes",
    "sticker_decal_eyes",
)

LimbKit = Literal[
    "stubby_mechanical_feet",
    "wheel_truck_legs",
    "braided_cord_limbs",
    "ceramic_pot_feet",
    "floating_orbit_parts",
]

ALL_LIMB_KITS: tuple[LimbKit, ...] = (
    "stubby_mechanical_feet",
    "wheel_truck_legs",
    "braided_cord_limbs",
    "ceramic_pot_feet",
    "floating_orbit_parts",
)

AXIS_NAMES: tuple[str, ...] = (
    "rigidity",
    "elasticity",
    "inertia_mass",
    "conductivity",
    "thermal_responsiveness",
    "optical_reflectivity",
    "acoustic_resonance",
)

MATERIAL_FAMILY_NAMES: tuple[MaterialFamily, ...] = (
    "ceramic_mineral",
    "metal_alloy",
    "glass_crystalline",
    "polymer_plastic",
    "elastomer_rubber",
    "organic_fibrous",
    "composite_hybrid",
)

ALL_PHYSICAL_CHANNELS: tuple[PhysicalChannel, ...] = (
    "Kinetic",
    "Electric",
    "Thermal",
    "Acoustic",
    "Optical",
    "Fluid",
)


class StrictModel(BaseModel):
    """Base model forbidding any undeclared fields (mirrors JSON Schema additionalProperties: false)."""

    model_config = ConfigDict(extra="forbid", frozen=False, str_strip_whitespace=False)


# ---------------------------------------------------------------------------
# 1. Physical Property IR v1 (schemas/physical_ir.v1.json)
# ---------------------------------------------------------------------------


class PipelineVersions(StrictModel):
    vision_extractor: str
    prompt_version: str
    calibrator: str


class IntegrityAttestation(StrictModel):
    on_device_privacy_passed: bool
    safety_verdict: SafetyVerdict
    ip_risk_level: IpRiskLevel
    screen_recapture_risk: float = Field(ge=0.0, le=1.0)
    sensor_depth_available: bool
    pdq_hash_hex: str = Field(pattern=r"^[0-9a-fA-F]{64}$")
    origin_h3_cell: str | None = None


class SilhouetteCues(StrictModel):
    aspect_ratio: float = Field(ge=0.1, le=10.0)
    solidity: float = Field(ge=0.0, le=1.0)
    symmetry_score: float = Field(ge=0.0, le=1.0)


class TopologyObservation(StrictModel):
    tag: TopologyTag
    confidence: float = Field(ge=0.0, le=1.0)


class SurfaceAppearance(StrictModel):
    specular_proxy: float = Field(ge=0.0, le=1.0)
    micro_roughness_proxy: float = Field(ge=0.0, le=1.0)
    translucency_class: TranslucencyClass
    patina_wear_cues: list[PatinaWearCue] = Field(default_factory=list, max_length=6)


class LabColorEntry(StrictModel):
    L: float = Field(ge=0.0, le=100.0)
    a: float = Field(ge=-128.0, le=127.0)
    b: float = Field(ge=-128.0, le=127.0)
    area_weight: float = Field(ge=0.01, le=1.0)


class ProceduralMotif(StrictModel):
    pattern_kind: PatternKind
    stripe_freq: float = Field(ge=0.0, le=1.0)
    speckle_density: float = Field(ge=0.0, le=1.0)
    weave_scale: float = Field(ge=0.0, le=1.0)
    wear_intensity: float = Field(ge=0.0, le=1.0)


class ScaleCues(StrictModel):
    estimated_longest_axis_cm: float = Field(ge=1.0, le=500.0)
    scale_confidence: float = Field(ge=0.0, le=1.0)
    reference_basis: ScaleReferenceBasis


class ObservedCues(StrictModel):
    object_category_generic: str = Field(min_length=2, max_length=80)
    silhouette: SilhouetteCues
    structural_topology: list[TopologyObservation] = Field(min_length=1, max_length=6)
    surface_appearance: SurfaceAppearance
    palette_cielab: list[LabColorEntry] = Field(min_length=1, max_length=4)
    procedural_motif: ProceduralMotif
    scale_cues: ScaleCues


class MaterialFamilyDist(StrictModel):
    ceramic_mineral: float = Field(ge=0.0, le=1.0)
    metal_alloy: float = Field(ge=0.0, le=1.0)
    glass_crystalline: float = Field(ge=0.0, le=1.0)
    polymer_plastic: float = Field(ge=0.0, le=1.0)
    elastomer_rubber: float = Field(ge=0.0, le=1.0)
    organic_fibrous: float = Field(ge=0.0, le=1.0)
    composite_hybrid: float = Field(ge=0.0, le=1.0)

    def as_dict(self) -> dict[MaterialFamily, float]:
        return {
            "ceramic_mineral": self.ceramic_mineral,
            "metal_alloy": self.metal_alloy,
            "glass_crystalline": self.glass_crystalline,
            "polymer_plastic": self.polymer_plastic,
            "elastomer_rubber": self.elastomer_rubber,
            "organic_fibrous": self.organic_fibrous,
            "composite_hybrid": self.composite_hybrid,
        }

    def dominant_family(self) -> MaterialFamily:
        pairs = self.as_dict()
        # Deterministic tie-break by canonical order in MATERIAL_FAMILY_NAMES
        best_fam: MaterialFamily = MATERIAL_FAMILY_NAMES[0]
        best_val = -1.0
        for fam in MATERIAL_FAMILY_NAMES:
            v = pairs[fam]
            if v > best_val:
                best_val = v
                best_fam = fam
        return best_fam


class AxisEstimate(StrictModel):
    value: float = Field(ge=0.0, le=1.0)
    ci: tuple[float, float]
    confidence: float = Field(ge=0.0, le=1.0)
    evidence_basis: EvidenceBasis
    cues: list[str] = Field(default_factory=list, max_length=6)

    @field_validator("ci")
    @classmethod
    def validate_ci(cls, v: tuple[float, float]) -> tuple[float, float]:
        lo, hi = v
        if not (0.0 <= lo <= 1.0 and 0.0 <= hi <= 1.0):
            raise ValueError("ci bounds must be within [0.0, 1.0]")
        if lo > hi:
            raise ValueError("ci[0] must be <= ci[1]")
        return v


class PhysicalAxes(StrictModel):
    rigidity: AxisEstimate
    elasticity: AxisEstimate
    inertia_mass: AxisEstimate
    conductivity: AxisEstimate
    thermal_responsiveness: AxisEstimate
    optical_reflectivity: AxisEstimate
    acoustic_resonance: AxisEstimate

    def get_axis(self, name: str) -> AxisEstimate:
        return getattr(self, name)


class RarityAssessment(StrictModel):
    """Vision-driven real-world intrinsic object rarity assessment (independent of First Discovery)."""

    real_world_scarcity: int = Field(ge=0, le=100)
    craftsmanship_complexity: int = Field(ge=0, le=100)
    material_preciousness: int = Field(ge=0, le=100)
    specimen_uniqueness: int = Field(ge=0, le=100)
    suggested_tier: RarityTier | None = None
    rationale: str | None = Field(default=None, max_length=200)


class InferredProperties(StrictModel):
    material_family_dist: MaterialFamilyDist
    physical_axes: PhysicalAxes
    rarity_assessment: RarityAssessment | None = None


class PhysicalIR(StrictModel):
    schema_version: Literal["scanmon.ir.v1"] = "scanmon.ir.v1"
    scan_id: str = Field(min_length=8, max_length=64)
    pipeline_versions: PipelineVersions
    integrity_attestation: IntegrityAttestation
    observed: ObservedCues
    inferred: InferredProperties
    unknown_flags: list[str] = Field(default_factory=list, max_length=12)

    @field_validator("unknown_flags")
    @classmethod
    def validate_unknown_flags(cls, flags: list[str]) -> list[str]:
        import re

        pat = re.compile(r"^[A-Z0-9_]{3,64}$")
        for flag in flags:
            if not pat.match(flag):
                raise ValueError(f"Invalid unknown_flag format: {flag!r}")
        return flags


# ---------------------------------------------------------------------------
# 2. Ability DAG v1 (schemas/ability_dag.v1.json)
# ---------------------------------------------------------------------------


class AbilityTargeting(StrictModel):
    mode: TargetingMode
    range_mm: int = Field(ge=0, le=20000)
    radius_mm: int = Field(ge=0, le=8000)
    arc_deg: int = Field(ge=0, le=360)


class AbilityTimingTicks(StrictModel):
    windup: int = Field(ge=6, le=60)
    active: int = Field(ge=2, le=60)
    recovery: int = Field(ge=6, le=60)
    cooldown: int = Field(ge=30, le=900)


class AbilityTelegraph(StrictModel):
    visual_cue: str
    audio_cue: str
    min_telegraph_ticks: int = Field(ge=4, le=60)


class AbilityEnvelope(StrictModel):
    targeting: AbilityTargeting
    timing_ticks: AbilityTimingTicks
    telegraph: AbilityTelegraph
    stamina_cost: int = Field(ge=0, le=100)
    bypass_channels: list[PhysicalChannel] = Field(default_factory=list)


class AbilityNode(StrictModel):
    id: str = Field(pattern=r"^n[1-6]$")
    parent_id: str | None = None
    primitive: AbilityPrimitive
    channel: PhysicalChannel
    magnitude_milli: int = Field(ge=0, le=10000)
    displacement_mm: int = Field(default=0, ge=0, le=12000)
    duration_ticks: int = Field(ge=0, le=600)
    applies_hard_cc: bool = False
    surface_tag: SurfaceTag | None = None
    trigger_condition: TriggerCondition | None = None


class AbilityGraph(StrictModel):
    root_nodes: list[str] = Field(min_length=1, max_length=3)
    nodes: list[AbilityNode] = Field(min_length=1, max_length=6)


class AbilityBudgetAudit(StrictModel):
    computed_cost_pts: int = Field(ge=1, le=300)
    validator_version: str
    status: AuditStatus
    violations: list[str] = Field(default_factory=list)


class VfxRecipe(StrictModel):
    """Data-driven parameterized VFX recipe rendered by ReactionVFXPool without per-move code."""

    profile: VfxProfile
    palette_hex: list[str] = Field(min_length=2, max_length=3)
    scale: float = Field(ge=0.5, le=2.5)
    trail_density: float = Field(ge=0.1, le=1.0)
    hit_stop_ms: int = Field(ge=0, le=140)

    @field_validator("palette_hex")
    @classmethod
    def validate_palette_hex(cls, colors: list[str]) -> list[str]:
        import re

        pat = re.compile(r"^#[0-9A-Fa-f]{6}$")
        for c in colors:
            if not pat.match(c):
                raise ValueError(f"Invalid VFX hex color: {c!r}")
        return colors


class AudioTimbre(StrictModel):
    """Parametric vocal timbre recipe synthesized dynamically by ScanmonAudioEngine at runtime."""

    base_freq_hz: float = Field(ge=110.0, le=1200.0)
    harmonic_ratios: list[float] = Field(min_length=2, max_length=5)
    attack_ms: float = Field(ge=2.0, le=80.0)
    decay_ms: float = Field(ge=60.0, le=900.0)
    resonance_q: float = Field(ge=1.0, le=24.0)
    chirp_semitones: float = Field(ge=-12.0, le=12.0)
    transient_kind: TransientKind

    @field_validator("harmonic_ratios")
    @classmethod
    def validate_harmonic_ratios(cls, ratios: list[float]) -> list[float]:
        for r in ratios:
            if not (1.0 <= r <= 9.0):
                raise ValueError(f"harmonic_ratios entry out of [1.0, 9.0]: {r}")
        return ratios


class AbilityDAG(StrictModel):
    schema_version: Literal["scanmon.ability.v1"] = "scanmon.ability.v1"
    ability_id: str = Field(pattern=r"^abl_[a-z0-9_]{3,60}$")
    slot: AbilitySlot
    display_name: str = Field(min_length=2, max_length=40)
    channel_tags: list[PhysicalChannel] = Field(min_length=1, max_length=2)
    envelope: AbilityEnvelope
    dag: AbilityGraph
    budget_audit: AbilityBudgetAudit
    vfx_recipe: VfxRecipe | None = None


# ---------------------------------------------------------------------------
# 3. Creature Blueprint v1 (schemas/creature_blueprint.v1.json)
# ---------------------------------------------------------------------------


class RarityBreakdown(StrictModel):
    real_world_scarcity: int = Field(ge=0, le=100)
    craftsmanship_complexity: int = Field(ge=0, le=100)
    material_preciousness: int = Field(ge=0, le=100)
    specimen_uniqueness: int = Field(ge=0, le=100)
    rationale: str = Field(default="", max_length=200)


class CreatureTaxonomy(StrictModel):
    rig_archetype: RigArchetype
    chassis_form: ChassisForm
    taxonomic_order: str
    dominant_material: MaterialFamily
    match_zone: MatchZone
    discovery_rarity_tier: DiscoveryRarityTier
    rarity_tier: RarityTier = "uncommon"
    rarity_score: int = Field(default=50, ge=0, le=100)
    rarity_breakdown: RarityBreakdown | None = None
    is_first_discovery: bool = False
    evolution_stage: int = Field(default=1, ge=1, le=3)


class Blendshapes(StrictModel):
    torso_roundness: float = Field(ge=0.0, le=1.0)
    torso_elongation: float = Field(ge=0.0, le=1.0)
    limb_length_ratio: float = Field(ge=0.0, le=1.0)
    head_scale_ratio: float = Field(ge=0.0, le=1.0)
    crest_prominence: float = Field(ge=0.0, le=1.0)
    tail_volume: float = Field(ge=0.0, le=1.0)


class ModularParts(StrictModel):
    head_crest: str
    back_shell: str
    tail_tip: str
    eye_style: str


class ShellHashes(StrictModel):
    torso_sha256: str | None = Field(default=None, pattern=r"^[0-9a-f]{64}$")
    crest_sha256: str | None = Field(default=None, pattern=r"^[0-9a-f]{64}$")


class FaceMountSpec(StrictModel):
    """Exact placement of an object-integrated face embedded on the front of the object chassis."""

    offset: tuple[float, float, float] = (0.0, 0.04, 0.16)
    scale: float = Field(default=1.0, ge=0.3, le=2.4)
    rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0)

    @field_validator("offset")
    @classmethod
    def check_offset(cls, v: tuple[float, float, float]) -> tuple[float, float, float]:
        return tuple(round(max(-0.6, min(0.6, float(c))), 4) for c in v)  # type: ignore[return-value]

    @field_validator("rot_deg")
    @classmethod
    def check_rot(cls, v: tuple[float, float, float]) -> tuple[float, float, float]:
        return tuple(round(max(-90.0, min(90.0, float(c))), 2) for c in v)  # type: ignore[return-value]


class CreatureMorphology(StrictModel):
    height_m: float = Field(ge=0.4, le=2.4)
    blendshapes: Blendshapes
    modular_parts: ModularParts
    shell_hashes: ShellHashes | None = None
    body_mode: BodyMode = "host_rig"
    face_archetype: FaceArchetype | None = None
    face_mount: FaceMountSpec | None = None
    limb_kit: LimbKit | None = None
    chassis_scale: float | None = Field(default=None, ge=1.0, le=3.4)


class ShaderUniforms(StrictModel):
    shader_variant: ShaderVariant
    albedo_primary_rgb: tuple[float, float, float]
    albedo_secondary_rgb: tuple[float, float, float]
    accent_rgb: tuple[float, float, float]
    roughness: float = Field(ge=0.05, le=0.98)
    metallic: float = Field(ge=0.0, le=1.0)
    rim_strength: float = Field(ge=0.1, le=0.5)
    sheen_weight: float = Field(ge=0.0, le=1.0)
    iridescence_weight: float = Field(ge=0.0, le=1.0)
    sss_weight: float = Field(ge=0.0, le=1.0)
    patina_wear: float = Field(ge=0.0, le=1.0)
    pattern_kind: PatternKind
    pattern_scale: float = Field(ge=0.5, le=12.0)

    @field_validator("albedo_primary_rgb", "albedo_secondary_rgb", "accent_rgb")
    @classmethod
    def validate_rgb_tuple(cls, rgb: tuple[float, float, float]) -> tuple[float, float, float]:
        for c in rgb:
            if not (0.0 <= c <= 1.0):
                raise ValueError(f"RGB component out of [0.0, 1.0]: {c}")
        return rgb


class PersonalIdentity(StrictModel):
    temperament: Temperament
    voice_timbre: VoiceTimbre
    voice_pitch_semitones: float = Field(ge=-6.0, le=6.0)
    origin_quirk: str = Field(max_length=80)
    audio_timbre: AudioTimbre | None = None


class CombatStats(StrictModel):
    coherence_max: int = Field(ge=35, le=240)
    poise_max: int = Field(ge=35, le=240)
    speed_rating: int = Field(ge=35, le=240)
    recovery_rating: int = Field(ge=35, le=240)
    capacity_rating: int = Field(ge=35, le=240)

    def total_sum(self) -> int:
        return (
            self.coherence_max
            + self.poise_max
            + self.speed_rating
            + self.recovery_rating
            + self.capacity_rating
        )

    @model_validator(mode="after")
    def check_stat_sum_bounds(self) -> "CombatStats":
        total = self.total_sum()
        if not (280 <= total <= 760):
            raise ValueError(f"CombatStats total must be within [280, 760], got {total}")
        return self


class CombatBudget(StrictModel):
    total_pts: int = Field(ge=840, le=1560)
    stats_pts: int = Field(ge=280, le=620)
    passive_pts: int = Field(ge=100, le=420)
    abilities_pts: int = Field(ge=475, le=500)
    stats: CombatStats
    passive_id: str
    rarity_tier: RarityTier = "uncommon"
    rarity_passive_id: str | None = None
    rarity_passive_label: str | None = None
    rarity_passive_desc: str | None = None
    xp_curve_mult: float = Field(default=1.0, ge=0.5, le=2.5)
    evolution_stage: int = Field(default=1, ge=1, le=3)
    evolution_stat_mult: float = Field(default=1.0, ge=1.0, le=1.5)
    evolution_applied: bool = False

    @model_validator(mode="after")
    def check_budget_sum(self) -> "CombatBudget":
        expected = self.stats_pts + self.passive_pts + self.abilities_pts
        if self.total_pts != expected:
            raise ValueError(
                f"total_pts ({self.total_pts}) must equal stats_pts + passive_pts + abilities_pts ({expected})"
            )
        if not self.evolution_applied and self.stats.total_sum() != self.stats_pts:
            raise ValueError(
                f"stats sum ({self.stats.total_sum()}) must equal stats_pts ({self.stats_pts})"
            )
        return self


class OriginSwatchCard(StrictModel):
    generic_origin_label: str = Field(max_length=48)
    material_tags: list[str] = Field(min_length=1, max_length=3)
    swatch_hex_colors: list[str] = Field(min_length=1, max_length=4)
    contour_kind: str

    @field_validator("swatch_hex_colors")
    @classmethod
    def validate_hex_colors(cls, colors: list[str]) -> list[str]:
        import re

        pat = re.compile(r"^#[0-9A-Fa-f]{6}$")
        for c in colors:
            if not pat.match(c):
                raise ValueError(f"Invalid hex color: {c!r}")
        return colors


class CreatureBlueprint(StrictModel):
    schema_version: Literal["scanmon.blueprint.v1"] = "scanmon.blueprint.v1"
    specimen_id: str
    species_id: str
    display_name: str = Field(min_length=2, max_length=48)
    taxonomy: CreatureTaxonomy
    morphology: CreatureMorphology
    shader_uniforms: ShaderUniforms
    personal_identity: PersonalIdentity
    combat_budget: CombatBudget
    abilities: list[AbilityDAG] = Field(min_length=4, max_length=4)
    origin_swatch_card: OriginSwatchCard

    @model_validator(mode="after")
    def check_abilities_budget_parity(self) -> "CreatureBlueprint":
        slots = [a.slot for a in self.abilities]
        if set(slots) != {"basic", "core_1", "core_2", "signature"}:
            raise ValueError(f"Blueprint must have one ability per slot, got {slots}")
        ability_sum = sum(a.budget_audit.computed_cost_pts for a in self.abilities)
        if ability_sum != self.combat_budget.abilities_pts:
            raise ValueError(
                f"Sum of ability computed_cost_pts ({ability_sum}) != combat_budget.abilities_pts ({self.combat_budget.abilities_pts})"
            )
        for a in self.abilities:
            if a.budget_audit.status != "APPROVED":
                raise ValueError(f"Unapproved ability in blueprint: {a.ability_id}")
        return self


# ---------------------------------------------------------------------------
# 4. Species & Ability Concept Enrichment v1 (Cosmetic / Tactical Bestiary)
# ---------------------------------------------------------------------------


class ObjectToAnatomyMapping(StrictModel):
    """Explicit Object-DNA traceability mapping real scanned object features to creature anatomy."""

    source_object_archetype: str = Field(min_length=3, max_length=80)
    torso_shell: str = Field(min_length=8, max_length=260)
    head_crest: str = Field(min_length=8, max_length=260)
    limbs_locomotion: str = Field(min_length=8, max_length=260)
    tail_appendage: str = Field(min_length=8, max_length=260)
    material_contrast: str = Field(min_length=8, max_length=320)


class SpeciesEnrichment(StrictModel):
    """Strictly additive Claude Opus 5.5 / Sonnet 5.5 species concept & bestiary enrichment.

    NEVER modifies combat_budget, stats, abilities DAG math, or creature_blueprint.v1 fields.
    """

    schema_version: Literal["scanmon.species_enrichment.v1"] = "scanmon.species_enrichment.v1"
    species_id: str = Field(pattern=r"^species_[a-z0-9_]{2,48}$")
    tagline: str = Field(min_length=4, max_length=80)
    field_notes: str = Field(min_length=20, max_length=520)
    silhouette_design_cues: list[str] = Field(min_length=3, max_length=3)
    counterplay_tips: list[str] = Field(min_length=2, max_length=2)
    ability_flavor: dict[str, str] = Field(min_length=4, max_length=6)
    object_to_anatomy_mapping: ObjectToAnatomyMapping
    model_id: str = Field(min_length=2, max_length=80)
    prompt_version: str = Field(min_length=2, max_length=64)

    @field_validator("silhouette_design_cues", "counterplay_tips")
    @classmethod
    def validate_non_empty_entries(cls, items: list[str]) -> list[str]:
        for item in items:
            if len(item.strip()) < 4:
                raise ValueError(f"Enrichment text entry too short: {item!r}")
        return items

    @field_validator("ability_flavor")
    @classmethod
    def validate_ability_flavor_keys(cls, mapping: dict[str, str]) -> dict[str, str]:
        import re

        key_pat = re.compile(r"^abl_[a-z0-9_]{3,60}$")
        for abl_id, desc in mapping.items():
            if not key_pat.match(abl_id):
                raise ValueError(f"Invalid ability_id in ability_flavor: {abl_id!r}")
            if len(desc.strip()) < 8 or len(desc) > 280:
                raise ValueError(f"Invalid ability_flavor description length for {abl_id!r}")
        return mapping
