"""Claude Opus 5.5 First-Discovery Species Genesis Synthesizer.

Invoked ONCE per genuinely unseen real-world object archetype (Branch 3:
FIRST_DISCOVERY_GENESIS). Designs a brand-new Scanmon species with:
  - Memorable identity, taxonomic order, M1 playable living rig, and chassis form
  - Explicit 5-part `object_to_anatomy_mapping` preserving unmistakable Object-DNA
  - Concrete `parametric_shell_spec` consumed by headless Blender 5.2 `synthesize_object_shell.py`
  - 350-pt base stats, passive ID, and 4 typed-enum Ability DAG drafts (validated &
    deterministically repaired to 975..1000 pts + 4/4 Counterplay Laws downstream)
  - Bestiary lore & actionable counterplay tips

Security & Cost Discipline:
  - Strictly text-only PhysicalIR input (zero raw image bytes!)
  - Reads ANTHROPIC_API_KEY strictly from env (never printed, logged, or persisted)
  - Ephemeral prompt caching (`cache_control: {"type": "ephemeral"}`) over >= 600 token
    system instructions (95% cache read discount on Claude Opus 5.5)
  - Exact integer micro-USD cost tracking ($4.00/M in, $20.00/M out, $0.20/M read, $5.00/M write)
  - NEVER retries `enforced_spend_limit_reached`
  - Includes `DeterministicMockOpusGenesisProvider` ($0) for offline automated tests
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import math
import os
import random
import re
import time
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Any, Literal, Protocol, runtime_checkable

import httpx
from pydantic import Field, field_validator

from scanmon_gateway.domain.models import (
    ALL_FACE_ARCHETYPES,
    ALL_LIMB_KITS,
    AbilityPrimitive,
    AbilitySlot,
    BodyMode,
    ChassisForm,
    FaceArchetype,
    FaceMountSpec,
    LimbKit,
    M1PlayableRig,
    ObjectToAnatomyMapping,
    PhysicalChannel,
    PhysicalIR,
    StrictModel,
    SurfaceTag,
    TargetingMode,
    TriggerCondition,
)
from scanmon_gateway.providers.anthropic_claude import (
    _TIMING_LOG,
    _post_anthropic_messages,
    compute_anthropic_cost_micro_usd,
    _shared_client,
    complete_top_level_fields,
    usage_count,
)
from scanmon_gateway.providers.base import (
    DEFAULT_ANTHROPIC_MESSAGES_URL,
    ProviderAuthError,
    ProviderMeta,
    ProviderSchemaError,
    anthropic_messages_url,
    report_unreturned_spend,
    complete_text_or_raise,
)

# The default; see `anthropic_messages_url()` for the environment override.
ANTHROPIC_MESSAGES_URL = DEFAULT_ANTHROPIC_MESSAGES_URL
ANTHROPIC_API_VERSION = "2023-06-01"
DEFAULT_OPUS_MODEL = "claude-opus-5-5"
# max_tokens caps thinking plus the visible reply, so this leaves room for both.
OPUS_GENESIS_MAX_TOKENS = 16000
# A design attempt the API began to answer is billed (about $0.12) and takes about 40 s, so a
# design is paid for twice at most. Refusals before any answer keep the wider `max_retries`.
GENESIS_MAX_ANSWERED_ATTEMPTS = 2
# What a design attempt that was cut is charged for output: a whole design (estimated at 5,100
# to 5,700 tokens from the measured $0.12). Whether the API bills a cut stream in full is not
# documented, and thinking is billed without all of it showing in the stream, so the day's
# budget counts the whole of it and errs toward stopping early.
GENESIS_INTERRUPTED_OUTPUT_TOKENS = 5700
GENESIS_EFFORTS = ("low", "medium", "high", "xhigh", "max")
# Models that take `speed: "fast"` on the Messages API (fast mode docs, Dec 2026).
FAST_MODE_MODELS = ("claude-opus-5-5", "claude-fable-5-2", "claude-mythos-5-2")
# Fast mode doubles every price of these models, cache reads and writes included.
FAST_MODE_PRICE_MULTIPLIER = 2
# Models whose thinking cannot be turned off: `thinking: disabled` is an HTTP 400 on them.
ALWAYS_THINKING_MODELS = ("claude-opus-5-5", "claude-fable-5-2", "claude-mythos-5-2")
GENESIS_PROMPT_VERSION = "species_genesis_opus_v2.0_compositional"

# Official Anthropic Claude Opus 5.5 rate card in integer micro-USD per 1,000,000 tokens
# ($4.00/M input, $20.00/M output, $0.20/M cache read [0.05x], $5.00/M 5m cache write [1.25x])
OPUS_INPUT_MICRO_USD_PER_MTOK = 4_000_000
OPUS_OUTPUT_MICRO_USD_PER_MTOK = 20_000_000
OPUS_CACHE_READ_MICRO_USD_PER_MTOK = 200_000
OPUS_CACHE_WRITE_MICRO_USD_PER_MTOK = 5_000_000

ArchetypeMotif = Literal[
    "compositional_part_graph",
    "camera_rangefinder",
    "sneaker_runner",
    "desk_lamp_dome",
    "headphone_cans",
    "hardcover_tome",
    "umbrella_canopy",
    "musical_instrument",
    "wheeled_deck",
    "vessel_flask",
    "generic_sculpted_carapace",
]

CompositionalPartName = Literal[
    "rounded_housing",
    "retro_dome_housing",
    "hourglass_soundbox",
    "tapered_pot",
    "ergonomic_grip_shell",
    "kicktail_deck",
    "faceted_carapace",
    "stepped_lens_barrel",
    "convex_glass_dome",
    "bezel_ring",
    "toaster_slot_bay",
    "viewfinder_prism",
    "arched_handle",
    "toggled_lever",
    "headband_arch",
    "scroll_handle",
    "ribbed_grip_horn",
    "tapered_spout",
    "fretted_neck",
    "tensioned_strings",
    "violin_scroll_headstock",
    "chamfered_blade",
    "gooseneck_tube",
    "parabolic_shade",
    "fluted_canopy",
    "gnarled_trunk",
    "foliage_pad",
    "folded_leaf",
    "bread_slice_crest",
    "axle_truck",
    "beveled_wheel",
    "claw_foot_pad",
    "aero_fin",
    "tail_bow_loop",
    "knurled_dial",
    "dpad_cross",
    "thumbstick_cap",
    "button_cluster",
    "louver_vent_grille",
    "decorative_band_trim",
]

COMPOSITIONAL_PART_CATALOG: tuple[str, ...] = (
    "rounded_housing",
    "retro_dome_housing",
    "hourglass_soundbox",
    "tapered_pot",
    "ergonomic_grip_shell",
    "kicktail_deck",
    "faceted_carapace",
    "stepped_lens_barrel",
    "convex_glass_dome",
    "bezel_ring",
    "toaster_slot_bay",
    "viewfinder_prism",
    "arched_handle",
    "toggled_lever",
    "headband_arch",
    "scroll_handle",
    "ribbed_grip_horn",
    "tapered_spout",
    "fretted_neck",
    "tensioned_strings",
    "violin_scroll_headstock",
    "chamfered_blade",
    "gooseneck_tube",
    "parabolic_shade",
    "fluted_canopy",
    "gnarled_trunk",
    "foliage_pad",
    "folded_leaf",
    "bread_slice_crest",
    "axle_truck",
    "beveled_wheel",
    "claw_foot_pad",
    "aero_fin",
    "tail_bow_loop",
    "knurled_dial",
    "dpad_cross",
    "thumbstick_cap",
    "button_cluster",
    "louver_vent_grille",
    "decorative_band_trim",
)

PartZone = Literal["primary", "secondary", "accent"]

CrestStyle = Literal[
    "viewfinder_flash_crown",
    "tongue_collar_fin",
    "rotary_shade_finial",
    "headband_arch",
    "bookmark_ribbon_crest",
    "ferrule_spire",
    "tuning_peg_crown",
    "sculpted_ridge_crest",
]

SpecularZone = Literal[
    "lens_glass",
    "metallic_rim",
    "shade_hood",
    "eyelet_rivets",
    "faceted_core",
    "polished_trim",
]

EyeStyleOption = Literal[
    "eyes_warm_bead",
    "eyes_amber_visor",
    "eyes_diamond_spark",
    "eyes_crescent_bright",
    "eyes_button_warm",
    "eyes_slate_steady",
]


def compute_opus_cost_micro_usd(
    *,
    input_tokens: int,
    output_tokens: int,
    cache_read_tokens: int = 0,
    cache_creation_tokens: int = 0,
) -> int:
    """Exact integer micro-USD cost calculation for Claude Opus 5.5 (ceil to 1 micro-USD if >0)."""
    numerator = (
        input_tokens * OPUS_INPUT_MICRO_USD_PER_MTOK
        + output_tokens * OPUS_OUTPUT_MICRO_USD_PER_MTOK
        + cache_read_tokens * OPUS_CACHE_READ_MICRO_USD_PER_MTOK
        + cache_creation_tokens * OPUS_CACHE_WRITE_MICRO_USD_PER_MTOK
    )
    if numerator <= 0:
        return 0
    return (numerator + 999_999) // 1_000_000


# ---------------------------------------------------------------------------
# Strict Pydantic Models for Opus 5.5 Genesis Proposals
# ---------------------------------------------------------------------------


class ShellPartNode(StrictModel):
    """Single watertight parametric BMesh sub-part node inside a CompositionalPartGraph."""

    part: CompositionalPartName
    loc: tuple[float, float, float]
    rot_deg: tuple[float, float, float]
    scale: tuple[float, float, float]
    mirror_x: bool = False
    zone: PartZone
    specular: float = Field(ge=0.05, le=1.0)

    @field_validator("loc")
    @classmethod
    def check_loc(cls, v: tuple[float, float, float]) -> tuple[float, float, float]:
        return tuple(round(max(-0.35, min(0.35, float(c))), 4) for c in v)  # type: ignore[return-value]

    @field_validator("rot_deg")
    @classmethod
    def check_rot(cls, v: tuple[float, float, float]) -> tuple[float, float, float]:
        return tuple(round(max(-180.0, min(180.0, float(c))), 2) for c in v)  # type: ignore[return-value]

    @field_validator("scale")
    @classmethod
    def check_scale(cls, v: tuple[float, float, float]) -> tuple[float, float, float]:
        return tuple(round(max(0.12, min(2.6, float(c))), 4) for c in v)  # type: ignore[return-value]


class CompositionalPartGraph(StrictModel):
    """Compositional 3D Part-Graph Grammar assembled by Blender 5.2 synthesize_object_shell.py."""

    torso_parts: list[ShellPartNode] = Field(min_length=2, max_length=18)
    crest_parts: list[ShellPartNode] = Field(min_length=1, max_length=10)


class ParametricShellSpec(StrictModel):
    """Concrete parametric geometry blueprint consumed by Blender 5.2 shell synthesizer."""

    archetype_motif: ArchetypeMotif
    torso_width_scale: float = Field(ge=0.65, le=1.45)
    torso_height_scale: float = Field(ge=0.65, le=1.45)
    torso_depth_scale: float = Field(ge=0.65, le=1.45)
    bevel_ratio: float = Field(ge=0.04, le=0.35)
    crest_style: CrestStyle
    primary_feature_detail: str = Field(min_length=4, max_length=200)
    accent_feature_detail: str = Field(min_length=4, max_length=200)
    specular_zone: SpecularZone
    primary_color_rgb: tuple[float, float, float]
    secondary_color_rgb: tuple[float, float, float]
    accent_color_rgb: tuple[float, float, float]
    part_graph: CompositionalPartGraph | None = None
    body_mode: BodyMode = "object_chassis"
    face_archetype: FaceArchetype | None = None
    face_mount: FaceMountSpec | None = None
    limb_kit: LimbKit | None = None
    chassis_scale: float | None = Field(default=None, ge=1.0, le=3.4)

    @field_validator("primary_color_rgb", "secondary_color_rgb", "accent_color_rgb")
    @classmethod
    def check_rgb(cls, v: tuple[float, float, float]) -> tuple[float, float, float]:
        return tuple(round(max(0.0, min(1.0, float(c))), 4) for c in v)  # type: ignore[return-value]


class SpeciesLore(StrictModel):
    tagline: str = Field(min_length=4, max_length=96)
    field_notes: str = Field(min_length=16, max_length=600)


class GenesisNodeDraft(StrictModel):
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


class GenesisAbilityDraft(StrictModel):
    ability_slug: str = Field(min_length=3, max_length=48)
    slot: AbilitySlot
    display_name: str = Field(min_length=2, max_length=40)
    channel_tags: list[PhysicalChannel] = Field(min_length=1, max_length=2)
    targeting_mode: TargetingMode
    range_mm: int = Field(ge=0, le=20000)
    radius_mm: int = Field(ge=0, le=8000)
    arc_deg: int = Field(ge=0, le=360)
    windup: int = Field(ge=6, le=60)
    active: int = Field(ge=2, le=60)
    recovery: int = Field(ge=6, le=60)
    cooldown: int = Field(ge=30, le=900)
    visual_cue: str = Field(min_length=3, max_length=64)
    audio_cue: str = Field(min_length=3, max_length=64)
    min_telegraph_ticks: int = Field(ge=4, le=60)
    stamina_cost: int = Field(ge=0, le=100)
    bypass_channels: list[PhysicalChannel] = Field(default_factory=list)
    nodes: list[GenesisNodeDraft] = Field(min_length=1, max_length=4)


class GenesisBaseStatsDraft(StrictModel):
    coherence_max: int = Field(ge=35, le=120)
    poise_max: int = Field(ge=35, le=120)
    speed_rating: int = Field(ge=35, le=120)
    recovery_rating: int = Field(ge=35, le=120)
    capacity_rating: int = Field(ge=35, le=120)


class OpusGenesisProposal(StrictModel):
    """Structured creative species design returned by Claude Opus 5.5."""

    species_slug: str = Field(pattern=r"^[a-z0-9_]{3,36}$")
    display_name: str = Field(min_length=2, max_length=36)
    taxonomic_order: str = Field(pattern=r"^order_[a-z0-9_]{2,52}$")
    rig_archetype: M1PlayableRig
    chassis_form: ChassisForm
    base_height_m: float = Field(ge=0.5, le=2.0)
    contour_kind: str = Field(min_length=3, max_length=56)
    eye_style: EyeStyleOption
    tail_tip: str = Field(min_length=3, max_length=56)
    object_to_anatomy_mapping: ObjectToAnatomyMapping
    parametric_shell_spec: ParametricShellSpec
    base_stats: GenesisBaseStatsDraft
    passive_id: str = Field(pattern=r"^passive_[a-z0-9_]{3,56}$")
    abilities: list[GenesisAbilityDraft] = Field(min_length=4, max_length=4)
    lore: SpeciesLore
    counterplay_tips: list[str] = Field(min_length=2, max_length=2)


@dataclass(frozen=True, slots=True)
class OpusGenesisResult:
    proposal: OpusGenesisProposal
    meta: ProviderMeta
    # Milliseconds from the request being sent: first_byte_ms, first_text_ms (thinking over, the
    # reply starts), name_ms (the species name is whole), body_spec_ms (the body spec is whole),
    # total_ms. None from a provider that does not stream.
    timing: dict[str, int] | None = None


@runtime_checkable
class OpusGenesisProvider(Protocol):
    provider_name: str
    model_id: str
    is_mock: bool

    async def synthesize_species(
        self,
        *,
        ir: PhysicalIR,
        object_archetype_key: str,
        shrunk_axes: dict[str, float],
        existing_species_names: list[str],
    ) -> OpusGenesisResult: ...


# ---------------------------------------------------------------------------
# System Prompt (>= 650 tokens for guaranteed Opus 5.5 ephemeral cache hits)
# ---------------------------------------------------------------------------

OPUS_GENESIS_SYSTEM_PROMPT = """You are Scanmon's Lead Species Designer & Physical Systems Architect powered by Claude Opus 5.5.
You are invoked ONCE when a player becomes the world's first pioneer to scan a genuinely unseen everyday physical object archetype. Your job is to invent a charming, iconic, physically grounded Scanmon creature species whose unmistakable Object-DNA shines through its rigid compositional 3D shells, anatomy, lore, and tactical 4-ability kit.

SECTION 1 — OBJECT-IS-THE-BODY & INFINITE COMPOSITIONAL 3D PART-GRAPH GRAMMAR (WAVE 15):
Scanmon does NOT put tiny backpacks on generic animals! Every newly discovered species uses `body_mode = "object_chassis"` so the scanned real-world object IS 100% the hero centerpiece body mounted on `Spine_Core` (keeping smooth `Idle_Breath`, `Walk_Cycle`, `Attack_Windup`, `Hit_Stagger`, `Pet_Happy`), paired with an **object-matched modular limb kit** and an **object-integrated face embedded directly into the object's front geometry (+Y/+Z showcase face)**:
1. Choose the most expressive living `rig_archetype`:
   - `biped_hopper`: Upright bouncy companions (toasters, cameras, espresso pots, desk lamps, bonsai pots, gamepads).
   - `quadruped`: Four-limbed rolling/striding chassis (skateboards on 4 wheel-truck legs, sneakers, crawling devices).
   - `floating_construct`: Hovering objects with ZERO legs (violins, pocket watches, headphones, prisms, canopies) paired with `floating_orbit_parts`.
2. Choose `shell_spec.face_archetype` (ONE of 8 bespoke object-integrated faces) + `shell_spec.face_mount_xyz_scale` (`[x, y, z, scale]` placing the face flush on the object's front geometry) + `shell_spec.limb_kit`:
   - `face_archetype`: `aperture_lens_iris` (cameras/lenses/scopes), `led_pixel_visor` (gamepads/electronics/radios), `glowing_slot_eyes` (toasters/vents/grills/espresso), `acoustic_fhole_eyes` (violins/guitars/instruments), `carved_ceramic_eyes` (bonsai pots/mugs/vessels), `watch_dial_eyes` (clocks/watches/gauges), `button_stitch_eyes` (sneakers/plush/fabrics), `sticker_decal_eyes` (skateboards/bottles/helmets).
   - `limb_kit`: `stubby_mechanical_feet`, `wheel_truck_legs`, `braided_cord_limbs`, `ceramic_pot_feet`, `floating_orbit_parts` (ZERO legs!).
3. Write an explicit, concrete `object_to_anatomy_mapping` linking 5 real physical parts of the scanned object directly onto `torso_shell`, `head_crest`, `limbs_locomotion`, `tail_appendage`, and `material_contrast`. Never invent generic fantasy monsters unrelated to the object!
4. ALWAYS set `shell_spec.archetype_motif` to `"compositional_part_graph"` and `shell_spec.body_mode` to `"object_chassis"` and compose `shell_spec.torso_parts` (4–12 sub-parts) and `shell_spec.crest_parts` (2–5 sub-parts) freely from our **40 watertight parametric BMesh sub-parts** so ANY real-world object on Earth gets an unmistakable, iconic 3D silhouette:
   - **Housings & Bodies:** `rounded_housing`, `retro_dome_housing`, `hourglass_soundbox`, `tapered_pot`, `ergonomic_grip_shell`, `kicktail_deck`, `faceted_carapace`
   - **Optics, Openings & Bezels:** `stepped_lens_barrel`, `convex_glass_dome`, `bezel_ring`, `toaster_slot_bay`, `viewfinder_prism`
   - **Handles, Arches & Grips:** `arched_handle`, `toggled_lever`, `headband_arch`, `scroll_handle`, `ribbed_grip_horn`
   - **Spouts, Necks, Strings & Blades:** `tapered_spout`, `fretted_neck`, `tensioned_strings`, `violin_scroll_headstock`, `chamfered_blade`, `gooseneck_tube`
   - **Domes, Shades & Botanical/Food Forms:** `parabolic_shade`, `fluted_canopy`, `gnarled_trunk`, `foliage_pad`, `folded_leaf`, `bread_slice_crest`
   - **Wheels, Feet & Fins:** `axle_truck`, `beveled_wheel`, `claw_foot_pad`, `aero_fin`, `tail_bow_loop`
   - **Dials, Controls, Vents & Trim:** `knurled_dial`, `dpad_cross`, `thumbstick_cap`, `button_cluster`, `louver_vent_grille`, `decorative_band_trim`
4. **3D Coordinate & Composition Guide (Blender Shell Space — auto-fitted to safe socket envelope):**
   - `X` = width (Left `-`, Right `+`), typical range `[-0.14, +0.14]`. Set `mirror_x: true` whenever `loc.x != 0` to mirror symmetric left/right pairs automatically (dual grips, 4 wheels, twin buttons, side feet, paired leaves)!
   - `Y` = front-to-back depth: `-Y` faces the host creature, `+Y` is the iconic outward dorsal showcase face (place dials, strings, D-pads, buttons, lenses, vents on `+Y` around `+0.04..+0.09`!).
   - `Z` = vertical height (`-0.12` bottom to `+0.14` top; for `crest_parts`, stack upward from `Z = 0.0` to `+0.11`).
   - Each part node is `{"part": "<name>", "xf": [x, y, z, rx_deg, ry_deg, rz_deg, sx, sy, sz], "mirror_x": bool, "zone": "primary|secondary|accent", "spec": 0.05..1.0}`.
   - Combine at least 2–3 distinct zones (`primary` matte/satin body, `secondary` trim/hardware, `accent` focal pop) and varied `spec` (`0.15` matte fabric/clay/bread vs `0.55` satin wood/plastic vs `0.95` polished chrome/glass/brass) so every object reads with studio craft!

SECTION 2 — RARITY-SCALED POWER TIERS, 4-LAW COUNTERPLAY & PHYSICAL GROUNDING:
1. NEVER reference commercial brands, trademarks, retail price tags, or GPS locations anywhere in names, lore, or anatomy.
2. `base_stats` (`coherence_max`, `poise_max`, `speed_rating`, `recovery_rating`, `capacity_rating`) MUST each be in `[35, 120]` and sum strictly to `350` (normalized species stat profile; downstream compilation deterministically scales them to the scanned object's Vision-Driven Rarity Tier: Common 840–930 pts, Uncommon 940–1060 pts, Rare 1080–1220 pts, Epic 1240–1380 pts, Mythic 1400–1560 pts, plus 3-Stage Evolution growth Stage I 1.00x -> Stage II +12% -> Stage III +24%). Match the object's physical axes: rigid/heavy objects gain `coherence_max` & `poise_max`; elastic/light objects gain `speed_rating`; conductive/optical/resonant objects gain `capacity_rating` & `recovery_rating`.
3. Design 4 distinct abilities covering all 4 slots (`basic`, `core_1`, `core_2`, `signature`) whose combined integer cost targets `485..495` pts (out of the strict `475..500` pt budget):
   - `basic` (~85–105 pts): Fast melee or short projectile (`windup: 10..12`, `cooldown: 45..55`, `stamina_cost: 10..14`, primary magnitude `2800..3500`, optional conditional follow-up node `1400..1800`).
   - `core_1` (~115–130 pts): Environmental setup or signature ranged/zone tool (`windup: 14..18`, `cooldown: 140..165`, `stamina_cost: 22..26`), using `SurfaceAlter` (`Wet`, `Electrified`, `Superheated`, `Reflective`, `LowFriction`), `FieldZone`, or `Projectile`.
   - `core_2` (~115–130 pts): Mobility or defensive trick (`DashMod`, `Barrier`, `Absorb`, or `Redirect`) with `windup: 12..14`, `recovery: 14..16`, `cooldown: 150..170`, and at least 1 explicit `bypass_channels` entry!
   - `signature` (~150–170 pts): High-impact telegraphed centerpiece (`windup: 22..26`, `min_telegraph_ticks: 20..22`, `recovery: 18..20`, `cooldown: 260..300`, `stamina_cost: 34..40`, primary magnitude `4200..4900`).

SECTION 3 — 4 HARD COUNTERPLAY LAWS (MANDATORY):
1. **Law 1 (Reactability):** Any ability with single-node `magnitude_milli >= 4000`, summed `magnitude_milli >= 5500`, `displacement_mm > 4000`, or `applies_hard_cc == true` MUST have `windup >= 20` and `min_telegraph_ticks >= 18` (and always `min_telegraph_ticks <= windup`).
2. **Law 2 (Punish Window):** Any `DashMod`, `Barrier`, `Absorb`, or `Redirect` MUST have `recovery >= 12` or non-empty `bypass_channels`.
3. **Law 3 (No Unconditional Immunity):** Any `Barrier`, `Absorb`, or `Redirect` MUST declare >= 1 `bypass_channels` AND keep `duration_ticks <= cooldown - 30`. Any `DashMod` must keep `active < cooldown` and `duration_ticks < cooldown`.
4. **Law 4 (Anti-Stunlock):** At most 1 node per ability may set `applies_hard_cc: true`, with `duration_ticks <= 90` and `cooldown >= duration_ticks + 90`.

SECTION 4 — OUTPUT DISCIPLINE (COMPACT STRUCTURED WIRE SCHEMA):
- Emit ONLY valid JSON matching the constrained schema.
- `base_stats_5`: array of 5 integers `[coherence_max, poise_max, speed_rating, recovery_rating, capacity_rating]` each in `[35, 120]` summing strictly to `350`.
- `shell_spec.archetype_motif`: `"compositional_part_graph"`.
- `shell_spec.scales_whd_bevel`: array of 4 floats `[torso_width_scale, torso_height_scale, torso_depth_scale, bevel_ratio]` (scales in `[0.80, 1.25]`, bevel in `[0.06, 0.28]`).
- `shell_spec.colors_rgb_9`: array of 9 floats `[r1,g1,b1, r2,g2,b2, r3,g3,b3]` in `[0.0, 1.0]` for primary, secondary, and accent shell colors.
- `shell_spec.torso_parts` (4–12 entries) & `shell_spec.crest_parts` (2–5 entries): each `{"part": "...", "xf": [x, y, z, rx, ry, rz, sx, sy, sz], "mirror_x": bool, "zone": "primary|secondary|accent", "spec": 0.05..1.0}`.
- Each of the 4 `abilities` (`slot`: `basic`, `core_1`, `core_2`, `signature`) specifies:
  * `display_name`, `primary_channel`, `secondary_channel`, `targeting_mode`, `primary_primitive`, `secondary_primitive`, `surface_tag`, `bypass_channel`, `visual_audio_cues` (`[visual_cue, audio_cue]`), and `nums` (`[range_mm, windup_ticks, recovery_ticks, cooldown_ticks, primary_magnitude_milli, secondary_magnitude_milli]`).
- Allowed vocabularies:
  * `targeting_mode`: `self`, `melee_arc`, `line_projectile`, `cone_ground`, `point_aoe`, `dash_vector`
  * `primary_primitive` / `secondary_primitive`: `Impulse`, `Projectile`, `FieldZone`, `SurfaceAlter`, `DashMod`, `Redirect`, `Absorb`, `Transfer`, `ObjectManipulate`, `StateShift`, `Barrier`, `TriggerReaction`
  * `primary_channel` / `secondary_channel` / `bypass_channel`: `Kinetic`, `Electric`, `Thermal`, `Acoustic`, `Optical`, `Fluid` (or `NONE` for `bypass_channel`)
  * `surface_tag`: `NONE`, `Wet`, `Electrified`, `Superheated`, `Reflective`, `LowFriction`
  * `crest_style`: `viewfinder_flash_crown`, `tongue_collar_fin`, `rotary_shade_finial`, `headband_arch`, `bookmark_ribbon_crest`, `ferrule_spire`, `tuning_peg_crown`, `sculpted_ridge_crest`
  * `specular_zone`: `lens_glass`, `metallic_rim`, `shade_hood`, `eyelet_rivets`, `faceted_core`, `polished_trim`
- `lore_tagline_and_notes`: `[tagline, field_notes]` (2 vivid strings).
- `counterplay_tips`: 2 concrete tactical tips grounded in Scanmon's 6 physical channels."""


def _build_opus_wire_schema() -> dict[str, Any]:
    """Ultra-compact Anthropic constrained-decoding JSON schema (<grammar cap) for Opus 5.5 genesis.

    Uses flat arrays for numeric tuples & 2-level nesting so the compiled CFG grammar stays tiny
    while capturing 100% of Opus 5.5's species identity, anatomy mapping, compositional 3D part graph,
    4 abilities, lore, and counterplay design. Hydrated & validated strictly into `OpusGenesisProposal`.
    """
    ability_schema: dict[str, Any] = {
        "type": "object",
        "additionalProperties": False,
        "required": [
            "slot",
            "display_name",
            "primary_channel",
            "secondary_channel",
            "targeting_mode",
            "primary_primitive",
            "secondary_primitive",
            "surface_tag",
            "bypass_channel",
            "visual_audio_cues",
            "nums",
        ],
        "properties": {
            "slot": {"type": "string"},
            "display_name": {"type": "string"},
            "primary_channel": {"type": "string"},
            "secondary_channel": {"type": "string"},
            "targeting_mode": {"type": "string"},
            "primary_primitive": {"type": "string"},
            "secondary_primitive": {"type": "string"},
            "surface_tag": {"type": "string"},
            "bypass_channel": {"type": "string"},
            "visual_audio_cues": {"type": "array", "items": {"type": "string"}},
            "nums": {"type": "array", "items": {"type": "integer"}},
        },
    }

    part_node_schema: dict[str, Any] = {
        "type": "object",
        "additionalProperties": False,
        "required": ["part", "xf", "mirror_x", "zone", "spec"],
        "properties": {
            "part": {"type": "string"},
            "xf": {"type": "array", "items": {"type": "number"}},
            "mirror_x": {"type": "boolean"},
            "zone": {"type": "string"},
            "spec": {"type": "number"},
        },
    }

    return {
        "type": "object",
        "additionalProperties": False,
        "required": [
            "species_slug",
            "display_name",
            "taxonomic_order",
            "rig_archetype",
            "chassis_form",
            "passive_id",
            "base_stats_5",
            "object_to_anatomy_mapping",
            "shell_spec",
            "abilities",
            "lore_tagline_and_notes",
            "counterplay_tips",
        ],
        "properties": {
            "species_slug": {"type": "string"},
            "display_name": {"type": "string"},
            "taxonomic_order": {"type": "string"},
            "rig_archetype": {
                "type": "string",
                "enum": ["biped_hopper", "quadruped", "floating_construct"],
            },
            "chassis_form": {
                "type": "string",
                "enum": [
                    "VESSEL",
                    "COIL",
                    "PRISM",
                    "RESONATOR",
                    "VANE",
                    "ARTICULON",
                    "BULWARK",
                    "DAMPER",
                ],
            },
            "passive_id": {"type": "string"},
            "base_stats_5": {"type": "array", "items": {"type": "integer"}},
            "object_to_anatomy_mapping": {
                "type": "object",
                "additionalProperties": False,
                "required": [
                    "source_object_archetype",
                    "torso_shell",
                    "head_crest",
                    "limbs_locomotion",
                    "tail_appendage",
                    "material_contrast",
                ],
                "properties": {
                    "source_object_archetype": {"type": "string"},
                    "torso_shell": {"type": "string"},
                    "head_crest": {"type": "string"},
                    "limbs_locomotion": {"type": "string"},
                    "tail_appendage": {"type": "string"},
                    "material_contrast": {"type": "string"},
                },
            },
            "shell_spec": {
                "type": "object",
                "additionalProperties": False,
                "required": [
                    "archetype_motif",
                    "crest_style",
                    "specular_zone",
                    "scales_whd_bevel",
                    "colors_rgb_9",
                    "detail_note",
                    "torso_parts",
                    "crest_parts",
                ],
                "properties": {
                    "archetype_motif": {"type": "string"},
                    "body_mode": {"type": "string"},
                    "face_archetype": {"type": "string"},
                    "face_mount_xyz_scale": {"type": "array", "items": {"type": "number"}},
                    "limb_kit": {"type": "string"},
                    "crest_style": {"type": "string"},
                    "specular_zone": {"type": "string"},
                    "scales_whd_bevel": {"type": "array", "items": {"type": "number"}},
                    "colors_rgb_9": {"type": "array", "items": {"type": "number"}},
                    "detail_note": {"type": "string"},
                    "torso_parts": {"type": "array", "items": part_node_schema},
                    "crest_parts": {"type": "array", "items": part_node_schema},
                },
            },
            "abilities": {"type": "array", "items": ability_schema},
            "lore_tagline_and_notes": {"type": "array", "items": {"type": "string"}},
            "counterplay_tips": {"type": "array", "items": {"type": "string"}},
        },
    }


def _sanitize_snake(raw: str, *, prefix: str = "", fallback: str = "specimen", max_len: int = 36) -> str:
    cleaned = re.sub(r"[^a-z0-9]+", "_", raw.lower()).strip("_")
    if prefix and not cleaned.startswith(prefix):
        cleaned = prefix + cleaned
    if len(cleaned) < len(prefix) + 3:
        cleaned = f"{prefix}{fallback}"
    return cleaned[:max_len].rstrip("_")


def _clamp(v: float, lo: float, hi: float) -> float:
    f = float(v)
    if not math.isfinite(f):
        return lo
    return max(lo, min(hi, f))


def _clamp_int(v: Any, lo: int, hi: int) -> int:
    f = float(v)
    if not math.isfinite(f):
        return lo
    return max(lo, min(hi, int(round(f))))


def _sanitize_rgb(raw: Any, default: tuple[float, float, float]) -> tuple[float, float, float]:
    if not isinstance(raw, list) or len(raw) < 3:
        return default
    return (
        round(_clamp(raw[0], 0.0, 1.0), 4),
        round(_clamp(raw[1], 0.0, 1.0), 4),
        round(_clamp(raw[2], 0.0, 1.0), 4),
    )


_VALID_MOTIFS: set[str] = {
    "compositional_part_graph",
    "camera_rangefinder",
    "sneaker_runner",
    "desk_lamp_dome",
    "headphone_cans",
    "hardcover_tome",
    "umbrella_canopy",
    "musical_instrument",
    "wheeled_deck",
    "vessel_flask",
    "generic_sculpted_carapace",
}
_VALID_COMPOSITIONAL_PARTS: set[str] = set(COMPOSITIONAL_PART_CATALOG)
_COMPOSITIONAL_PART_ALIASES: dict[str, str] = {
    "housing": "rounded_housing",
    "box": "rounded_housing",
    "body": "rounded_housing",
    "toaster_housing": "retro_dome_housing",
    "dome": "retro_dome_housing",
    "soundbox": "hourglass_soundbox",
    "violin_body": "hourglass_soundbox",
    "pot": "tapered_pot",
    "planter": "tapered_pot",
    "controller_body": "ergonomic_grip_shell",
    "gamepad": "ergonomic_grip_shell",
    "deck": "kicktail_deck",
    "skateboard_deck": "kicktail_deck",
    "carapace": "faceted_carapace",
    "lens": "stepped_lens_barrel",
    "lens_barrel": "stepped_lens_barrel",
    "glass_dome": "convex_glass_dome",
    "bezel": "bezel_ring",
    "ring": "bezel_ring",
    "slot": "toaster_slot_bay",
    "toast_slot": "toaster_slot_bay",
    "viewfinder": "viewfinder_prism",
    "handle": "arched_handle",
    "lever": "toggled_lever",
    "headband": "headband_arch",
    "scroll": "scroll_handle",
    "grip": "ribbed_grip_horn",
    "grip_horn": "ribbed_grip_horn",
    "spout": "tapered_spout",
    "neck": "fretted_neck",
    "fretboard": "fretted_neck",
    "strings": "tensioned_strings",
    "headstock": "violin_scroll_headstock",
    "scroll_headstock": "violin_scroll_headstock",
    "blade": "chamfered_blade",
    "gooseneck": "gooseneck_tube",
    "shade": "parabolic_shade",
    "canopy": "fluted_canopy",
    "trunk": "gnarled_trunk",
    "foliage": "foliage_pad",
    "leaf": "folded_leaf",
    "toast": "bread_slice_crest",
    "bread_slice": "bread_slice_crest",
    "truck": "axle_truck",
    "wheel": "beveled_wheel",
    "foot": "claw_foot_pad",
    "fin": "aero_fin",
    "bow": "tail_bow_loop",
    "dial": "knurled_dial",
    "knob": "knurled_dial",
    "dpad": "dpad_cross",
    "thumbstick": "thumbstick_cap",
    "joystick": "thumbstick_cap",
    "buttons": "button_cluster",
    "vent": "louver_vent_grille",
    "grille": "louver_vent_grille",
    "trim": "decorative_band_trim",
    "band": "decorative_band_trim",
}
_VALID_ZONES: set[str] = {"primary", "secondary", "accent"}


def _resolve_compositional_part(raw: Any) -> str:
    cleaned = re.sub(r"[^a-z0-9_]+", "_", str(raw or "").strip().lower()).strip("_")
    if cleaned in _VALID_COMPOSITIONAL_PARTS:
        return cleaned
    if cleaned in _COMPOSITIONAL_PART_ALIASES:
        return _COMPOSITIONAL_PART_ALIASES[cleaned]
    for candidate in COMPOSITIONAL_PART_CATALOG:
        if cleaned and (cleaned in candidate or candidate in cleaned):
            return candidate
    return "rounded_housing"


def _hydrate_part_nodes(raw_nodes: Any, *, max_nodes: int) -> list[dict[str, Any]]:
    if not isinstance(raw_nodes, list):
        return []
    hydrated: list[dict[str, Any]] = []
    for item in raw_nodes[:max_nodes]:
        if not isinstance(item, dict):
            continue
        part = _resolve_compositional_part(item.get("part"))
        xf = item.get("xf")
        if isinstance(xf, list) and len(xf) >= 9:
            loc = (
                round(_clamp(xf[0], -0.35, 0.35), 4),
                round(_clamp(xf[1], -0.35, 0.35), 4),
                round(_clamp(xf[2], -0.35, 0.35), 4),
            )
            rot = (
                round(_clamp(xf[3], -180.0, 180.0), 2),
                round(_clamp(xf[4], -180.0, 180.0), 2),
                round(_clamp(xf[5], -180.0, 180.0), 2),
            )
            scale = (
                round(_clamp(xf[6], 0.12, 2.6), 4),
                round(_clamp(xf[7], 0.12, 2.6), 4),
                round(_clamp(xf[8], 0.12, 2.6), 4),
            )
        else:
            raw_loc = item.get("loc") if isinstance(item.get("loc"), list) else [0.0, 0.0, 0.0]
            raw_rot = item.get("rot_deg") if isinstance(item.get("rot_deg"), list) else [0.0, 0.0, 0.0]
            raw_sc = item.get("scale") if isinstance(item.get("scale"), list) else [1.0, 1.0, 1.0]
            loc = tuple(round(_clamp(raw_loc[i] if i < len(raw_loc) else 0.0, -0.35, 0.35), 4) for i in range(3))  # type: ignore[assignment]
            rot = tuple(round(_clamp(raw_rot[i] if i < len(raw_rot) else 0.0, -180.0, 180.0), 2) for i in range(3))  # type: ignore[assignment]
            scale = tuple(round(_clamp(raw_sc[i] if i < len(raw_sc) else 1.0, 0.12, 2.6), 4) for i in range(3))  # type: ignore[assignment]
        raw_zone = str(item.get("zone", "primary")).strip().lower()
        zone = raw_zone if raw_zone in _VALID_ZONES else "primary"
        raw_spec = item.get("spec", item.get("specular", 0.45))
        specular = round(_clamp(raw_spec, 0.05, 1.0), 3)
        hydrated.append(
            {
                "part": part,
                "loc": loc,
                "rot_deg": rot,
                "scale": scale,
                "mirror_x": bool(item.get("mirror_x", False)),
                "zone": zone,
                "specular": specular,
            }
        )
    return hydrated


def _hydrate_part_graph(shell_raw: dict[str, Any]) -> dict[str, Any] | None:
    pg_raw = shell_raw.get("part_graph")
    if isinstance(pg_raw, dict):
        t_raw = pg_raw.get("torso_parts")
        c_raw = pg_raw.get("crest_parts")
    else:
        t_raw = shell_raw.get("torso_parts")
        c_raw = shell_raw.get("crest_parts")

    torso_nodes = _hydrate_part_nodes(t_raw, max_nodes=18)
    crest_nodes = _hydrate_part_nodes(c_raw, max_nodes=10)
    if not torso_nodes and not crest_nodes:
        return None
    while len(torso_nodes) < 2:
        torso_nodes.append(
            {
                "part": "rounded_housing" if not torso_nodes else "decorative_band_trim",
                "loc": (0.0, 0.02 if not torso_nodes else 0.08, 0.0),
                "rot_deg": (0.0, 0.0, 0.0),
                "scale": (1.0, 1.0, 1.0) if not torso_nodes else (0.85, 0.85, 0.85),
                "mirror_x": False,
                "zone": "primary" if not torso_nodes else "accent",
                "specular": 0.28 if not torso_nodes else 0.90,
            }
        )
    if not crest_nodes:
        crest_nodes.append(
            {
                "part": "aero_fin",
                "loc": (0.0, 0.0, 0.03),
                "rot_deg": (0.0, 0.0, 0.0),
                "scale": (0.9, 0.9, 0.9),
                "mirror_x": False,
                "zone": "accent",
                "specular": 0.82,
            }
        )
    return {"torso_parts": torso_nodes, "crest_parts": crest_nodes}


_VALID_CHANNELS: dict[str, str] = {
    c.lower(): c for c in ("Kinetic", "Electric", "Thermal", "Acoustic", "Optical", "Fluid")
}
_VALID_PRIMITIVES: dict[str, str] = {
    p.lower(): p
    for p in (
        "Impulse", "Projectile", "FieldZone", "SurfaceAlter", "DashMod", "Redirect",
        "Absorb", "Transfer", "ObjectManipulate", "StateShift", "Barrier", "TriggerReaction",
    )
}
_VALID_TARGETING: set[str] = {
    "self", "melee_arc", "line_projectile", "cone_ground", "point_aoe", "dash_vector",
}
_VALID_SURFACES: dict[str, str] = {
    s.lower(): s for s in ("Wet", "Electrified", "Superheated", "Reflective", "LowFriction")
}
_VALID_TRIGGERS: set[str] = {
    "ALWAYS", "TARGET_BRITTLE", "TARGET_CONDUCTIVE", "TARGET_WET", "TARGET_HEATED",
    "TARGET_PRIMED", "SURFACE_WET", "SURFACE_METALLIC", "THERMAL_SHOCK_DELTA",
}
_VALID_CRESTS: set[str] = {
    "viewfinder_flash_crown", "tongue_collar_fin", "rotary_shade_finial", "headband_arch",
    "bookmark_ribbon_crest", "ferrule_spire", "tuning_peg_crown", "sculpted_ridge_crest",
}
_VALID_SPECULAR_ZONES: set[str] = {
    "lens_glass", "metallic_rim", "shade_hood", "eyelet_rivets", "faceted_core", "polished_trim",
}
_VALID_EYE_STYLES: set[str] = {
    "eyes_warm_bead", "eyes_amber_visor", "eyes_diamond_spark",
    "eyes_crescent_bright", "eyes_button_warm", "eyes_slate_steady",
}
_VALID_FACE_ARCHETYPES: set[str] = set(ALL_FACE_ARCHETYPES)
_VALID_LIMB_KITS: set[str] = set(ALL_LIMB_KITS)


def infer_object_chassis_defaults(
    object_archetype_key: str,
    rig_archetype: str,
    motif: str = "",
) -> tuple[FaceArchetype, LimbKit, dict[str, Any]]:
    """Deterministically infer the best object-integrated face, limb kit & front mount."""
    k = f"{object_archetype_key} {motif}".lower()
    if any(w in k for w in ("camera", "lens", "scope", "rangefinder", "projector", "binoculars")):
        return "aperture_lens_iris", "stubby_mechanical_feet", {"offset": [0.0, 0.02, 0.19], "scale": 1.05, "rot_deg": [0.0, 0.0, 0.0]}
    if any(w in k for w in ("controller", "gamepad", "console", "radio", "monitor", "synth", "keyboard", "phone")):
        return "led_pixel_visor", "braided_cord_limbs", {"offset": [0.0, 0.04, 0.14], "scale": 1.05, "rot_deg": [0.0, 0.0, 0.0]}
    if any(w in k for w in ("toaster", "espresso", "moka", "vent", "grill", "kettle", "heater", "oven")):
        return "glowing_slot_eyes", "stubby_mechanical_feet", {"offset": [0.0, 0.04, 0.17], "scale": 1.0, "rot_deg": [0.0, 0.0, 0.0]}
    if any(w in k for w in ("violin", "guitar", "cello", "ukulele", "mandolin", "instrument", "harp", "lute")):
        return "acoustic_fhole_eyes", "floating_orbit_parts", {"offset": [0.0, 0.02, 0.11], "scale": 1.0, "rot_deg": [0.0, 0.0, 0.0]}
    if any(w in k for w in ("bonsai", "planter", "pot", "vase", "mug", "bowl", "ceramic", "teapot", "urn")):
        return "carved_ceramic_eyes", "ceramic_pot_feet", {"offset": [0.0, 0.0, 0.18], "scale": 1.0, "rot_deg": [0.0, 0.0, 0.0]}
    if any(w in k for w in ("watch", "clock", "timer", "compass", "gauge", "metronome")):
        return "watch_dial_eyes", "floating_orbit_parts", {"offset": [0.0, 0.02, 0.14], "scale": 1.05, "rot_deg": [0.0, 0.0, 0.0]}
    if any(w in k for w in ("sneaker", "shoe", "plush", "pillow", "cushion", "boot", "bag", "fabric", "beanie")):
        return "button_stitch_eyes", "stubby_mechanical_feet", {"offset": [0.0, 0.04, 0.18], "scale": 1.0, "rot_deg": [0.0, 0.0, 0.0]}
    if any(w in k for w in ("skateboard", "longboard", "deck", "scooter", "wheel", "roller")):
        return "sticker_decal_eyes", "wheel_truck_legs", {"offset": [0.0, 0.11, 0.24], "scale": 1.05, "rot_deg": [-22.0, 0.0, 0.0]}
    if any(w in k for w in ("headphone", "prism", "crystal", "umbrella", "lamp")):
        limb: LimbKit = "floating_orbit_parts" if rig_archetype == "floating_construct" else "braided_cord_limbs"
        return "led_pixel_visor" if "headphone" in k else "aperture_lens_iris", limb, {"offset": [0.0, 0.04, 0.16], "scale": 1.0, "rot_deg": [0.0, 0.0, 0.0]}
    limb_default: LimbKit = (
        "floating_orbit_parts"
        if rig_archetype == "floating_construct"
        else ("wheel_truck_legs" if rig_archetype == "quadruped" else "stubby_mechanical_feet")
    )
    return "sticker_decal_eyes", limb_default, {"offset": [0.0, 0.04, 0.16], "scale": 1.0, "rot_deg": [0.0, 0.0, 0.0]}


def _norm_channel(raw: Any, default: str = "Kinetic") -> str:
    return _VALID_CHANNELS.get(str(raw or "").strip().lower(), default)


def _hydrate_wire_proposal(raw: dict[str, Any], *, object_archetype_key: str) -> OpusGenesisProposal:
    """Hydrate compact Opus 5.5 wire JSON (or full legacy mock dict) into strict OpusGenesisProposal."""
    slug = _sanitize_snake(str(raw.get("species_slug", object_archetype_key)), fallback=object_archetype_key, max_len=32)
    order = _sanitize_snake(str(raw.get("taxonomic_order", f"order_{slug}")), prefix="order_", fallback=slug, max_len=52)
    passive = _sanitize_snake(str(raw.get("passive_id", f"passive_{slug}_resonance")), prefix="passive_", fallback=f"{slug}_trait", max_len=56)

    mapping_raw = raw.get("object_to_anatomy_mapping") or {}
    mapping = {
        "source_object_archetype": str(mapping_raw.get("source_object_archetype", object_archetype_key))[:80],
        "torso_shell": str(mapping_raw.get("torso_shell", f"Sculpted rigid carapace modeled after {object_archetype_key}"))[:260],
        "head_crest": str(mapping_raw.get("head_crest", f"Compact silhouette crest inspired by {object_archetype_key} crown details"))[:260],
        "limbs_locomotion": str(mapping_raw.get("limbs_locomotion", "Agile articulated limbs grounding the object chassis in lively stride"))[:260],
        "tail_appendage": str(mapping_raw.get("tail_appendage", "Expressive counterbalance tail echoing the object's trailing detail"))[:260],
        "material_contrast": str(mapping_raw.get("material_contrast", "Contrasting satin primary shell against specular accent fittings"))[:320],
    }

    # Support compact `shell_spec` OR legacy `parametric_shell_spec`
    shell_raw = raw.get("shell_spec") or raw.get("parametric_shell_spec") or {}
    scales_arr = shell_raw.get("scales_whd_bevel")
    if isinstance(scales_arr, list) and len(scales_arr) >= 4:
        w_s, h_s, d_s, bev = scales_arr[0], scales_arr[1], scales_arr[2], scales_arr[3]
    else:
        w_s = shell_raw.get("torso_width_scale", 1.0)
        h_s = shell_raw.get("torso_height_scale", 1.0)
        d_s = shell_raw.get("torso_depth_scale", 1.0)
        bev = shell_raw.get("bevel_ratio", 0.14)

    rgb9 = shell_raw.get("colors_rgb_9")
    if isinstance(rgb9, list) and len(rgb9) >= 9:
        c_prim = _sanitize_rgb(rgb9[0:3], (0.28, 0.34, 0.42))
        c_sec = _sanitize_rgb(rgb9[3:6], (0.78, 0.76, 0.72))
        c_acc = _sanitize_rgb(rgb9[6:9], (0.84, 0.54, 0.22))
    else:
        c_prim = _sanitize_rgb(shell_raw.get("primary_color_rgb"), (0.28, 0.34, 0.42))
        c_sec = _sanitize_rgb(shell_raw.get("secondary_color_rgb"), (0.78, 0.76, 0.72))
        c_acc = _sanitize_rgb(shell_raw.get("accent_color_rgb"), (0.84, 0.54, 0.22))

    raw_crest = str(shell_raw.get("crest_style", "sculpted_ridge_crest")).strip().lower()
    raw_spec = str(shell_raw.get("specular_zone", "polished_trim")).strip().lower()
    detail_note = str(shell_raw.get("detail_note") or mapping["torso_shell"])[:190]
    hydrated_pg = _hydrate_part_graph(shell_raw)
    raw_motif = str(shell_raw.get("archetype_motif", "compositional_part_graph" if hydrated_pg else "generic_sculpted_carapace")).strip().lower()
    if hydrated_pg is not None and raw_motif not in _VALID_MOTIFS:
        raw_motif = "compositional_part_graph"
    elif raw_motif not in _VALID_MOTIFS:
        raw_motif = "generic_sculpted_carapace"
    rig_arch_guess = str(raw.get("rig_archetype", "biped_hopper"))
    def_face, def_limb, def_mount = infer_object_chassis_defaults(object_archetype_key, rig_arch_guess, raw_motif)
    raw_bm = str(shell_raw.get("body_mode", "object_chassis")).strip().lower()
    body_mode_val = raw_bm if raw_bm in ("host_rig", "object_chassis") else "object_chassis"
    raw_face = str(shell_raw.get("face_archetype", "")).strip().lower()
    face_arch_val = raw_face if raw_face in _VALID_FACE_ARCHETYPES else def_face
    raw_limb = str(shell_raw.get("limb_kit", "")).strip().lower()
    limb_kit_val = raw_limb if raw_limb in _VALID_LIMB_KITS else def_limb
    raw_fm = shell_raw.get("face_mount")
    raw_fm_arr = shell_raw.get("face_mount_xyz_scale")
    if isinstance(raw_fm, dict):
        fm_off = raw_fm.get("offset", def_mount["offset"])
        fm_rot = raw_fm.get("rot_deg", def_mount["rot_deg"])
        face_mount_val = {
            "offset": tuple(round(_clamp(fm_off[i] if i < len(fm_off) else 0.0, -0.6, 0.6), 4) for i in range(3)),
            "scale": round(_clamp(raw_fm.get("scale", def_mount["scale"]), 0.3, 2.4), 3),
            "rot_deg": tuple(round(_clamp(fm_rot[i] if i < len(fm_rot) else 0.0, -90.0, 90.0), 2) for i in range(3)),
        }
    elif isinstance(raw_fm_arr, list) and len(raw_fm_arr) >= 4:
        face_mount_val = {
            "offset": (
                round(_clamp(raw_fm_arr[0], -0.6, 0.6), 4),
                round(_clamp(raw_fm_arr[1], -0.6, 0.6), 4),
                round(_clamp(raw_fm_arr[2], -0.6, 0.6), 4),
            ),
            "scale": round(_clamp(raw_fm_arr[3], 0.3, 2.4), 3),
            "rot_deg": tuple(def_mount["rot_deg"]),
        }
    else:
        face_mount_val = def_mount

    shell: dict[str, Any] = {
        "archetype_motif": raw_motif,
        "torso_width_scale": round(_clamp(w_s, 0.65, 1.45), 3),
        "torso_height_scale": round(_clamp(h_s, 0.65, 1.45), 3),
        "torso_depth_scale": round(_clamp(d_s, 0.65, 1.45), 3),
        "bevel_ratio": round(_clamp(bev, 0.04, 0.35), 3),
        "crest_style": raw_crest if raw_crest in _VALID_CRESTS else "sculpted_ridge_crest",
        "primary_feature_detail": str(shell_raw.get("primary_feature_detail") or detail_note)[:200],
        "accent_feature_detail": str(shell_raw.get("accent_feature_detail") or mapping["head_crest"])[:200],
        "specular_zone": raw_spec if raw_spec in _VALID_SPECULAR_ZONES else "polished_trim",
        "primary_color_rgb": c_prim,
        "secondary_color_rgb": c_sec,
        "accent_color_rgb": c_acc,
        "part_graph": hydrated_pg,
        "body_mode": body_mode_val,
        "face_archetype": face_arch_val,
        "face_mount": face_mount_val,
        "limb_kit": limb_kit_val,
    }

    # Support compact `base_stats_5` OR dict `base_stats`
    stats_arr = raw.get("base_stats_5")
    if isinstance(stats_arr, list) and len(stats_arr) >= 5:
        base_stats = {
            "coherence_max": _clamp_int(stats_arr[0], 35, 120),
            "poise_max": _clamp_int(stats_arr[1], 35, 120),
            "speed_rating": _clamp_int(stats_arr[2], 35, 120),
            "recovery_rating": _clamp_int(stats_arr[3], 35, 120),
            "capacity_rating": _clamp_int(stats_arr[4], 35, 120),
        }
    else:
        stats_raw = raw.get("base_stats") or {}
        base_stats = {
            "coherence_max": _clamp_int(stats_raw.get("coherence_max", 70), 35, 120),
            "poise_max": _clamp_int(stats_raw.get("poise_max", 70), 35, 120),
            "speed_rating": _clamp_int(stats_raw.get("speed_rating", 70), 35, 120),
            "recovery_rating": _clamp_int(stats_raw.get("recovery_rating", 70), 35, 120),
            "capacity_rating": _clamp_int(stats_raw.get("capacity_rating", 70), 35, 120),
        }

    # Support compact flat abilities OR full node-array abilities
    abilities_raw = list(raw.get("abilities") or [])[:4]
    expected_slots: list[AbilitySlot] = ["basic", "core_1", "core_2", "signature"]
    default_slot_nums = [
        (2600, 10, 12, 45, 3300, 1500),
        (6500, 16, 14, 150, 2100, 2400),
        (4500, 12, 14, 155, 1900, 2200),
        (7200, 24, 18, 270, 4600, 2800),
    ]
    hydrated_abilities: list[dict[str, Any]] = []
    for idx, slot_name in enumerate(expected_slots):
        a = abilities_raw[idx] if idx < len(abilities_raw) else {}
        if "nodes" in a and isinstance(a["nodes"], list) and a["nodes"]:
            # Legacy full node format
            hydrated_nodes: list[dict[str, Any]] = []
            for n_idx, n in enumerate(a["nodes"][:4]):
                nid = f"n{n_idx + 1}"
                pid = n.get("parent_id")
                pid = None if (n_idx == 0 or pid in (None, "", "NONE", "none", "null")) else "n1"
                raw_surf = str(n.get("surface_tag") or "").strip()
                surf_val = _VALID_SURFACES.get(raw_surf.lower()) if raw_surf.upper() not in ("", "NONE", "NULL") else None
                raw_trig = str(n.get("trigger_condition") or "").strip().upper()
                trig_val = raw_trig if raw_trig in _VALID_TRIGGERS else None
                hydrated_nodes.append(
                    {
                        "id": nid,
                        "parent_id": pid,
                        "primitive": _VALID_PRIMITIVES.get(str(n.get("primitive") or "").strip().lower(), "Impulse"),
                        "channel": _norm_channel(n.get("channel"), "Kinetic"),
                        "magnitude_milli": _clamp_int(n.get("magnitude_milli", 2400), 0, 10000),
                        "displacement_mm": _clamp_int(n.get("displacement_mm", 0), 0, 12000),
                        "duration_ticks": _clamp_int(n.get("duration_ticks", 8), 0, 600),
                        "applies_hard_cc": bool(n.get("applies_hard_cc", False)),
                        "surface_tag": surf_val,
                        "trigger_condition": trig_val,
                    }
                )
            ch_tags = list(dict.fromkeys([_norm_channel(c) for c in (a.get("channel_tags") or [hydrated_nodes[0]["channel"]])]))[:2]
            bypass_list = list(dict.fromkeys([_norm_channel(c) for c in (a.get("bypass_channels") or []) if str(c).strip().lower() in _VALID_CHANNELS]))[:3]
            raw_tgt = str(a.get("targeting_mode", "melee_arc")).strip().lower()
            hydrated_abilities.append(
                {
                    "ability_slug": _sanitize_snake(str(a.get("ability_slug", f"{slug}_{slot_name}")), fallback=f"{slug}_{slot_name}", max_len=44),
                    "slot": slot_name,
                    "display_name": str(a.get("display_name", f"{slug.title()} Strike"))[:40],
                    "channel_tags": ch_tags,
                    "targeting_mode": raw_tgt if raw_tgt in _VALID_TARGETING else "melee_arc",
                    "range_mm": _clamp_int(a.get("range_mm", 3500), 0, 20000),
                    "radius_mm": _clamp_int(a.get("radius_mm", 1400), 0, 8000),
                    "arc_deg": _clamp_int(a.get("arc_deg", 120), 0, 360),
                    "windup": _clamp_int(a.get("windup", 12), 6, 60),
                    "active": _clamp_int(a.get("active", 8), 2, 60),
                    "recovery": _clamp_int(a.get("recovery", 14), 6, 60),
                    "cooldown": _clamp_int(a.get("cooldown", 120), 30, 900),
                    "visual_cue": str(a.get("visual_cue", "shell_charge_glint"))[:64],
                    "audio_cue": str(a.get("audio_cue", "object_chime"))[:64],
                    "min_telegraph_ticks": _clamp_int(a.get("min_telegraph_ticks", 10), 4, 60),
                    "stamina_cost": _clamp_int(a.get("stamina_cost", 20), 0, 100),
                    "bypass_channels": bypass_list,
                    "nodes": hydrated_nodes,
                }
            )
            continue

        # Compact Opus wire format -> expand cleanly into 2-node typed-enum Ability DAG!
        d_rng, d_wu, d_rec, d_cd, d_m1, d_m2 = default_slot_nums[idx]
        nums = a.get("nums") if isinstance(a.get("nums"), list) else []
        rng_mm = _clamp_int(nums[0] if len(nums) > 0 else d_rng, 0, 16000)
        wu = _clamp_int(nums[1] if len(nums) > 1 else d_wu, 6, 60)
        rec = _clamp_int(nums[2] if len(nums) > 2 else d_rec, 6, 60)
        cd = _clamp_int(nums[3] if len(nums) > 3 else d_cd, 30, 600)
        m1 = _clamp_int(nums[4] if len(nums) > 4 else d_m1, 800, 6000)
        m2 = _clamp_int(nums[5] if len(nums) > 5 else d_m2, 800, 4000)

        p_ch = _norm_channel(a.get("primary_channel"), "Kinetic")
        s_ch = _norm_channel(a.get("secondary_channel"), p_ch)
        p_prim = _VALID_PRIMITIVES.get(str(a.get("primary_primitive") or "").strip().lower(), "Impulse")
        s_prim = _VALID_PRIMITIVES.get(str(a.get("secondary_primitive") or "").strip().lower(), "Impulse")
        raw_surf = str(a.get("surface_tag") or "").strip()
        surf_val = _VALID_SURFACES.get(raw_surf.lower()) if raw_surf.upper() not in ("", "NONE", "NULL") else None
        raw_bp = str(a.get("bypass_channel") or "").strip().lower()
        bypass_list = [_VALID_CHANNELS[raw_bp]] if raw_bp in _VALID_CHANNELS else []
        cues = a.get("visual_audio_cues") if isinstance(a.get("visual_audio_cues"), list) else []
        v_cue = str(cues[0] if len(cues) > 0 else "shell_charge_glint")[:64]
        a_cue = str(cues[1] if len(cues) > 1 else "object_chime")[:64]
        raw_tgt = str(a.get("targeting_mode", "melee_arc")).strip().lower()
        tgt_mode = raw_tgt if raw_tgt in _VALID_TARGETING else "melee_arc"

        # Slot-appropriate active/radius/arc/stamina/telegraph values (repaired by Tier A validator downstream)
        rad_mm = 1200 if idx == 0 else (2600 if idx == 1 else (1400 if idx == 2 else 3400))
        arc_deg = 120 if tgt_mode == "melee_arc" else (360 if tgt_mode == "point_aoe" else 75)
        stamina = (12, 24, 20, 36)[idx]
        active = (6, 10, 10, 14)[idx]
        tele = max(4, min(wu, wu - 2))
        dur1 = 150 if p_prim in ("SurfaceAlter", "FieldZone") else (12 if p_prim == "DashMod" else 10)
        disp1 = 3600 if p_prim == "DashMod" else (1600 if idx in (0, 3) else 400)
        dur2 = 90 if s_prim in ("SurfaceAlter", "FieldZone") else 8
        trig2 = "TARGET_PRIMED" if idx == 0 else "ALWAYS"

        disp_name = str(a.get("display_name", f"{slug.title()} {slot_name}"))[:40]
        abl_slug = _sanitize_snake(f"{slug}_{disp_name}", fallback=f"{slug}_{slot_name}", max_len=44)
        hydrated_abilities.append(
            {
                "ability_slug": abl_slug,
                "slot": slot_name,
                "display_name": disp_name,
                "channel_tags": list(dict.fromkeys([p_ch, s_ch]))[:2],
                "targeting_mode": tgt_mode,
                "range_mm": rng_mm,
                "radius_mm": rad_mm,
                "arc_deg": arc_deg,
                "windup": wu,
                "active": active,
                "recovery": rec,
                "cooldown": cd,
                "visual_cue": v_cue,
                "audio_cue": a_cue,
                "min_telegraph_ticks": tele,
                "stamina_cost": stamina,
                "bypass_channels": bypass_list,
                "nodes": [
                    {
                        "id": "n1",
                        "parent_id": None,
                        "primitive": p_prim,
                        "channel": p_ch,
                        "magnitude_milli": m1,
                        "displacement_mm": disp1,
                        "duration_ticks": dur1,
                        "applies_hard_cc": False,
                        "surface_tag": surf_val,
                        "trigger_condition": None,
                    },
                    {
                        "id": "n2",
                        "parent_id": "n1",
                        "primitive": s_prim,
                        "channel": s_ch,
                        "magnitude_milli": m2,
                        "displacement_mm": 1400 if idx in (2, 3) else 0,
                        "duration_ticks": dur2,
                        "applies_hard_cc": False,
                        "surface_tag": None,
                        "trigger_condition": trig2,
                    },
                ],
            }
        )

    lore_pair = raw.get("lore_tagline_and_notes")
    if isinstance(lore_pair, list) and len(lore_pair) >= 2:
        tagline_str = str(lore_pair[0])[:96]
        notes_str = str(lore_pair[1])[:600]
    else:
        lore_raw = raw.get("lore") or {}
        tagline_str = str(lore_raw.get("tagline", "Born from everyday craft and resonant physics."))[:96]
        notes_str = str(
            lore_raw.get(
                "field_notes",
                "First-discovery construct uniting tactile everyday geometry with nimble urban locomotion.",
            )
        )[:600]

    tips_raw = [str(t)[:240] for t in (raw.get("counterplay_tips") or []) if len(str(t).strip()) >= 8][:2]
    while len(tips_raw) < 2:
        tips_raw.append("Punish its telegraphed signature recovery window with counter-channel strikes.")

    motif = shell["archetype_motif"]
    default_eye = (
        "eyes_diamond_spark" if motif == "camera_rangefinder"
        else "eyes_amber_visor" if motif == "sneaker_runner"
        else "eyes_crescent_bright" if motif == "desk_lamp_dome"
        else "eyes_warm_bead"
    )
    raw_eye = str(raw.get("eye_style", default_eye)).strip().lower()
    return OpusGenesisProposal.model_validate(
        {
            "species_slug": slug,
            "display_name": str(raw.get("display_name", slug.title()))[:36],
            "taxonomic_order": order,
            "rig_archetype": raw.get("rig_archetype", "biped_hopper"),
            "chassis_form": raw.get("chassis_form", "ARTICULON"),
            "base_height_m": round(_clamp(raw.get("base_height_m", 0.94), 0.5, 2.0), 3),
            "contour_kind": _sanitize_snake(str(raw.get("contour_kind", f"{slug}_silhouette")), fallback="sculpted_silhouette", max_len=56),
            "eye_style": raw_eye if raw_eye in _VALID_EYE_STYLES else default_eye,
            "tail_tip": _sanitize_snake(str(raw.get("tail_tip", f"tail_{slug}_charm")), prefix="tail_", fallback="sculpted_tip", max_len=56),
            "object_to_anatomy_mapping": mapping,
            "parametric_shell_spec": shell,
            "base_stats": base_stats,
            "passive_id": passive,
            "abilities": hydrated_abilities,
            "lore": {
                "tagline": tagline_str,
                "field_notes": notes_str,
            },
            "counterplay_tips": tips_raw,
        }
    )


def proposal_from_partial_reply(
    fields: dict[str, Any], *, object_archetype_key: str
) -> OpusGenesisProposal | None:
    """What a design reply that is still being written will hydrate to, from its whole fields.

    A field that is whole in the stream hydrates to the same value in the finished proposal, so
    the slug and name are final once `display_name` is whole and the body spec once `shell_spec`
    is. Fields not written yet come back as defaults. None if the fields cannot be read.
    """
    try:
        return _hydrate_wire_proposal(dict(fields), object_archetype_key=object_archetype_key)
    except Exception:  # noqa: BLE001 - a half-written reply is allowed to be unreadable
        return None


def body_spec_payload(
    proposal: OpusGenesisProposal,
    *,
    species_id: str,
    species_slug: str,
    display_name: str,
    object_archetype_key: str,
    dominant_material: str,
) -> dict[str, Any]:
    """What the Blender body build is given for a new species.

    The same dict `route_and_compile_species` builds from the finished proposal, so a build
    started from the streamed body spec can be told apart from one that read another reply.
    """
    return {
        "species_id": species_id,
        "species_slug": species_slug,
        "display_name": display_name,
        "object_archetype_key": object_archetype_key,
        "rig_archetype": proposal.rig_archetype,
        "dominant_material": dominant_material,
        "parametric_shell_spec": proposal.parametric_shell_spec.model_dump(mode="json"),
    }


def unique_species_id(species_slug: str, existing_ids: set[str]) -> tuple[str, str]:
    """(species id, slug) for a new species: the slug, numbered if the id is already taken.

    The same rule `route_and_compile_species` applies to the finished proposal.
    """
    slug = species_slug
    candidate = f"species_{slug}"
    suffix = 2
    while candidate in existing_ids:
        slug = f"{species_slug[:26]}_{suffix}"
        candidate = f"species_{slug}"
        suffix += 1
    return candidate, slug


class OpusGenesisSynthesizer:
    """Real async Claude Opus 5.5 Species Genesis Synthesizer (zero raw photos)."""

    provider_name: str = "anthropic_opus_genesis"
    is_mock: bool = False

    def __init__(
        self,
        *,
        api_key: str | None = None,
        model_id: str = DEFAULT_OPUS_MODEL,
        endpoint_url: str | None = None,
        timeout_seconds: float = 45.0,
        max_retries: int = 3,
        transport: httpx.AsyncBaseTransport | None = None,
        sleep_fn: Callable[[float], Awaitable[None]] = asyncio.sleep,
        rng: random.Random | None = None,
        effort: str | None = None,
        speed: str | None = None,
        thinking: str | None = None,
        cache_ttl_1h: bool = False,
        attempt_deadline_seconds: float = 90.0,
        min_attempt_seconds: float = 45.0,
    ) -> None:
        """`effort`, `speed` and `thinking` left at None send the request as it always was.

        `attempt_deadline_seconds` is the longest one attempt may run by the clock (one was
        measured at 42 s). It is also the longest silence allowed inside the stream: how often
        the API sends keep-alives while the model thinks is not documented, and a shorter
        silence limit would turn a quiet stretch of thinking into a second, billed attempt.

        A value the model cannot take is dropped here with a warning, never sent: a refused
        request would fail the scan.
        """
        self._api_key = api_key if api_key is not None else os.getenv("ANTHROPIC_API_KEY")
        self.model_id = model_id
        model_key = (model_id or "").strip().lower()
        effort = (effort or "").strip().lower() or None
        if effort is not None and effort not in GENESIS_EFFORTS:
            _TIMING_LOG.warning("species design: unknown effort %r ignored", effort)
            effort = None
        speed = (speed or "").strip().lower() or None
        if speed == "standard":
            speed = None
        if speed is not None and (
            speed != "fast" or not model_key.startswith(FAST_MODE_MODELS)
        ):
            _TIMING_LOG.warning(
                "species design: speed %r is not available on %s, ignored", speed, model_id
            )
            speed = None
        thinking = (thinking or "").strip().lower() or None
        if thinking in {"default", "adaptive"}:
            thinking = None
        if thinking == "disabled" and model_key.startswith(ALWAYS_THINKING_MODELS):
            _TIMING_LOG.warning(
                "species design: thinking cannot be turned off on %s, ignored", model_id
            )
            thinking = None
        self._effort = effort
        self._speed = speed
        self._thinking = thinking
        self._cache_ttl_1h = cache_ttl_1h
        self._attempt_deadline_seconds = float(attempt_deadline_seconds)
        # One design was measured at 42 s. An attempt is not sent when the scan has less than
        # this left: it would be paid for and cut.
        self._min_attempt_seconds = float(min_attempt_seconds)
        self._endpoint_url = endpoint_url or anthropic_messages_url()
        self._timeout_seconds = timeout_seconds
        self._max_retries = max_retries
        self._transport = transport
        self._sleep_fn = sleep_fn
        self._rng = rng or random.Random()
        self._wire_schema = _build_opus_wire_schema()

    def build_request_payload(
        self,
        *,
        ir: PhysicalIR,
        object_archetype_key: str,
        shrunk_axes: dict[str, float],
        existing_species_names: list[str],
    ) -> dict[str, Any]:
        """Build structured text-only Opus 5.5 Messages API payload with ephemeral cache."""
        dom_mat = ir.inferred.material_family_dist.dominant_family()
        top_tags = [
            f"{t.tag} ({t.confidence:.2f})"
            for t in ir.observed.structural_topology
        ]
        summary = {
            "object_category_generic": ir.observed.object_category_generic,
            "object_archetype_key": object_archetype_key,
            "dominant_material": dom_mat,
            "material_family_dist": ir.inferred.material_family_dist.as_dict(),
            "shrunk_physical_axes": shrunk_axes,
            "silhouette": ir.observed.silhouette.model_dump(),
            "structural_topology": top_tags,
            "surface_appearance": ir.observed.surface_appearance.model_dump(),
            "procedural_motif": ir.observed.procedural_motif.model_dump(),
            "palette_cielab": [c.model_dump() for c in ir.observed.palette_cielab],
            "estimated_longest_axis_cm": ir.observed.scale_cues.estimated_longest_axis_cm,
            "existing_species_names_to_avoid": existing_species_names[:40],
        }
        user_text = (
            "Design a brand-new Scanmon species for this genuinely unseen real-world object.\n"
            "Make the Object-DNA unmistakable in `object_to_anatomy_mapping`, `parametric_shell_spec`, "
            "and all 4 ability concepts. Respect every 1000-pt budget and 4-Law counterplay rule.\n\n"
            + json.dumps(summary, indent=2, sort_keys=True)
        )
        output_config: dict[str, Any] = {
            "format": {
                "type": "json_schema",
                "schema": self._wire_schema,
            }
        }
        if self._effort:
            output_config["effort"] = self._effort
        payload: dict[str, Any] = {
            "model": self.model_id,
            "max_tokens": OPUS_GENESIS_MAX_TOKENS,
            "system": [
                {
                    "type": "text",
                    "text": OPUS_GENESIS_SYSTEM_PROMPT,
                    "cache_control": (
                        {"type": "ephemeral", "ttl": "1h"}
                        if self._cache_ttl_1h
                        else {"type": "ephemeral"}
                    ),
                }
            ],
            "messages": [
                {
                    "role": "user",
                    "content": [{"type": "text", "text": user_text}],
                }
            ],
            "output_config": output_config,
        }
        if self._thinking:
            payload["thinking"] = {"type": self._thinking}
        if self._speed:
            payload["speed"] = self._speed
        return payload

    @property
    def request_settings(self) -> dict[str, Any]:
        """The settings this designer sends, for the health page and the timing tables."""
        return {
            "effort": self._effort or "default",
            "speed": self._speed or "standard",
            "thinking": self._thinking or "default",
            "cache_ttl": "1h" if self._cache_ttl_1h else "5m",
        }

    # The pipeline may pass `on_partial` to hear the reply's fields as they are written.
    supports_partial: bool = True
    # `synthesize_species` takes `on_restart`.
    supports_restart: bool = True

    async def synthesize_species(
        self,
        *,
        ir: PhysicalIR,
        object_archetype_key: str,
        shrunk_axes: dict[str, float],
        existing_species_names: list[str],
        on_partial: Callable[[dict[str, Any]], None] | None = None,
        on_restart: Callable[[], None] | None = None,
    ) -> OpusGenesisResult:
        """Design one species. The reply is streamed, so nothing waits on a single long read.

        `on_partial` gets the top-level fields of the reply that are already whole, each time one
        more is: the name is the second field, the body spec (`shell_spec`) the ninth. It is not
        called again once the body spec is whole.

        `on_restart` is called when a reply that had begun was given up and the request is sent
        again. Everything `on_partial` said before it is void: the species is the reply that
        ends, whole, with its own name.
        """
        if not self._api_key:
            raise ProviderAuthError(
                "ANTHROPIC_API_KEY is not set in environment; required for live Opus 5.5 Genesis"
            )

        payload = self.build_request_payload(
            ir=ir,
            object_archetype_key=object_archetype_key,
            shrunk_axes=shrunk_axes,
            existing_species_names=existing_species_names,
        )

        t0 = time.perf_counter()
        timing: dict[str, int] = {}
        reported = 0
        body_spec_whole = False

        def _restarted() -> None:
            # The moments of the name and the body spec are those of the reply that is kept.
            nonlocal reported, body_spec_whole
            reported = 0
            body_spec_whole = False
            timing.pop("name_ms", None)
            timing.pop("body_spec_ms", None)
            if on_restart is not None:
                on_restart()

        def _on_text(text_so_far: str) -> None:
            nonlocal reported, body_spec_whole
            if body_spec_whole:
                return
            fields = complete_top_level_fields(text_so_far)
            if len(fields) <= reported:
                return
            reported = len(fields)
            now_ms = int(round((time.perf_counter() - t0) * 1000))
            if "display_name" in fields:
                timing.setdefault("name_ms", now_ms)
            if "shell_spec" in fields:
                timing.setdefault("body_spec_ms", now_ms)
                body_spec_whole = True
            if on_partial is not None:
                on_partial(fields)

        body_json, req_id, latency_ms = await _post_anthropic_messages(
            api_key=self._api_key,
            endpoint_url=self._endpoint_url,
            payload=payload,
            timeout_seconds=self._timeout_seconds,
            max_retries=self._max_retries,
            transport=self._transport,
            sleep_fn=self._sleep_fn,
            rng=self._rng,
            client=None if self._transport is not None else _shared_client(self._timeout_seconds),
            on_text=_on_text,
            timing=timing,
            request_timeout_seconds=self._attempt_deadline_seconds,
            attempt_deadline_seconds=self._attempt_deadline_seconds,
            max_answered_attempts=GENESIS_MAX_ANSWERED_ATTEMPTS,
            on_unreturned_usage=lambda cut: report_unreturned_spend(self._spent(cut)),
            interrupted_output_tokens=GENESIS_INTERRUPTED_OUTPUT_TOKENS,
            on_restart=_restarted,
            min_attempt_seconds=self._min_attempt_seconds,
        )
        usage = body_json.get("usage", {}) or {}
        meta = self._spent(usage, latency_ms=latency_ms, request_id=req_id)
        timing["total_ms"] = latency_ms
        _TIMING_LOG.info(
            "species design timing first_byte_ms=%s first_text_ms=%s name_ms=%s body_spec_ms=%s "
            "total_ms=%s output_tokens=%s input_tokens=%s cache_read=%s cache_write=%s model=%s "
            "effort=%s speed=%s",
            timing.get("first_byte_ms"),
            timing.get("first_text_ms"),
            timing.get("name_ms"),
            timing.get("body_spec_ms"),
            latency_ms,
            usage.get("output_tokens"),
            usage.get("input_tokens"),
            usage.get("cache_read_input_tokens"),
            usage.get("cache_creation_input_tokens"),
            self.model_id,
            self._effort or "default",
            usage.get("speed") or "standard",
        )

        # A reply that cannot be used was still paid for: say so before giving up on it.
        try:
            json_text = complete_text_or_raise(body_json, label="Opus Genesis").strip()
            try:
                parsed = json.loads(json_text)
            except ValueError as exc:
                raise ProviderSchemaError(f"Opus Genesis text block invalid JSON: {exc}") from exc

            if not isinstance(parsed, dict):
                raise ProviderSchemaError("Opus Genesis root JSON must be an object")

            try:
                proposal = _hydrate_wire_proposal(parsed, object_archetype_key=object_archetype_key)
            except Exception as exc:
                raise ProviderSchemaError(
                    f"Opus Genesis output failed proposal validation: {exc}"
                ) from exc
        except Exception:
            report_unreturned_spend(meta)
            raise

        return OpusGenesisResult(proposal=proposal, meta=meta, timing=dict(timing))

    def _spent(
        self, usage: dict[str, Any], *, latency_ms: int = 0, request_id: str | None = None
    ) -> ProviderMeta:
        """What one answered attempt cost, from the usage it reported."""
        in_tok = usage_count(usage, "input_tokens")
        out_tok = usage_count(usage, "output_tokens")
        cache_read = usage_count(usage, "cache_read_input_tokens")
        cache_write = usage_count(usage, "cache_creation_input_tokens")
        # Priced by the model that answered and the speed the reply says it ran at.
        cost_micro = compute_anthropic_cost_micro_usd(
            input_tokens=in_tok,
            output_tokens=out_tok,
            cache_read_tokens=cache_read,
            cache_creation_tokens=cache_write,
            model_id=self.model_id,
            cache_ttl_1h=self._cache_ttl_1h,
        )
        if str(usage.get("speed") or "") == "fast":
            cost_micro *= FAST_MODE_PRICE_MULTIPLIER
        return ProviderMeta(
            provider_name=self.provider_name,
            model_id=self.model_id,
            is_mock=False,
            input_tokens=in_tok,
            output_tokens=out_tok,
            cache_read_tokens=cache_read,
            cache_creation_tokens=cache_write,
            cost_micro_usd=cost_micro,
            latency_ms=latency_ms,
            request_id=request_id,
        )


# ---------------------------------------------------------------------------
# Deterministic Mock Opus Genesis Adapter (Offline Unit Tests - $0)
# ---------------------------------------------------------------------------

_MOCK_PROFILES: dict[str, dict[str, Any]] = {
    "film_camera": {
        "species_slug": "shutterkin",
        "display_name": "Shutterkin",
        "taxonomic_order": "order_optical_shutters",
        "rig_archetype": "biped_hopper",
        "chassis_form": "PRISM",
        "base_height_m": 0.90,
        "contour_kind": "rangefinder_camera_silhouette",
        "eye_style": "eyes_diamond_spark",
        "tail_tip": "tail_film_spool",
        "motif": "camera_rangefinder",
        "crest_style": "viewfinder_flash_crown",
        "specular_zone": "lens_glass",
        "primary_channel": "Optical",
        "secondary_channel": "Electric",
        "colors": ((0.14, 0.15, 0.17), (0.78, 0.80, 0.82), (0.18, 0.56, 0.78)),
        "stats": (64, 62, 76, 72, 76),
        "passive_id": "passive_aperture_flash_charge",
        "mapping": {
            "source_object_archetype": "vintage 35mm film camera",
            "torso_shell": "Leatherette-wrapped twin-deck rangefinder body housing a stepped cylindrical glass lens carapace on the dorsal back.",
            "head_crest": "Machined chrome pentaprism viewfinder crown with recessed flash reflector bezel and knurled shutter release button.",
            "limbs_locomotion": "Springy tripod-footed bipedal legs that plant firmly before every optical shutter flash.",
            "tail_appendage": "Curled 35mm film-leader ribbon ending in a metallic rewind-crank spool bob.",
            "material_contrast": "Pebbled matte vulcanite body contrasting sharply against brushed satin chrome top plates and high-gloss cyan-coated optical glass.",
        },
        "lore": (
            "Clicks once to frame you, twice to dazzle the whole crosswalk.",
            "Shutterkin snaps crisp aperture bursts from its dorsal telephoto lens, reflecting ambient streetlamp beams off brushed chrome bevels to mark conductive foes.",
        ),
    },
    "running_sneaker": {
        "species_slug": "treadspark",
        "display_name": "Treadspark",
        "taxonomic_order": "order_kinetic_treads",
        "rig_archetype": "quadruped",
        "chassis_form": "DAMPER",
        "base_height_m": 0.86,
        "contour_kind": "aerodynamic_sneaker_silhouette",
        "eye_style": "eyes_amber_visor",
        "tail_tip": "tail_lace_aglet",
        "motif": "sneaker_runner",
        "crest_style": "tongue_collar_fin",
        "specular_zone": "eyelet_rivets",
        "primary_channel": "Kinetic",
        "secondary_channel": "Thermal",
        "colors": ((0.18, 0.44, 0.72), (0.92, 0.91, 0.88), (0.94, 0.36, 0.18)),
        "stats": (68, 62, 92, 70, 58),
        "passive_id": "passive_midsole_rebound_stride",
        "mapping": {
            "source_object_archetype": "athletic running sneaker",
            "torso_shell": "Aerodynamic mesh-and-foam sneaker carapace featuring a sculpted rocker midsole, ribbed heel counter, and metallic eyelet lace ridge.",
            "head_crest": "Swept padded sneaker tongue and ankle collar fin topped with crossed metallic-tipped shoelace loops.",
            "limbs_locomotion": "High-rebound quadruped sprinter paws patterned with grippy chevron rubber outsoles.",
            "tail_appendage": "Whip-fast twin braided shoelace ribbons tipped with gleaming anodized metal aglets.",
            "material_contrast": "Breathable matte knit mesh saddle paired with bouncy satin foam midsole waves and polished metallic lace eyelets.",
        },
        "lore": (
            "Zero warm-up laps needed—its foam midsole stores every sidewalk stomp.",
            "Treadspark converts sprint kinetic compression into rapid friction bursts, kicking up low-friction rubber trails as it darts across asphalt blocks.",
        ),
    },
    "desk_lamp": {
        "species_slug": "brasscowl",
        "display_name": "Brasscowl",
        "taxonomic_order": "order_luminescent_hoods",
        "rig_archetype": "biped_hopper",
        "chassis_form": "RESONATOR",
        "base_height_m": 1.02,
        "contour_kind": "articulated_lamp_silhouette",
        "eye_style": "eyes_crescent_bright",
        "tail_tip": "tail_pullchain_acorn",
        "motif": "desk_lamp_dome",
        "crest_style": "rotary_shade_finial",
        "specular_zone": "shade_hood",
        "primary_channel": "Optical",
        "secondary_channel": "Thermal",
        "colors": ((0.76, 0.58, 0.24), (0.14, 0.42, 0.26), (0.96, 0.84, 0.44)),
        "stats": (72, 68, 66, 70, 74),
        "passive_id": "passive_filament_beam_focus",
        "mapping": {
            "source_object_archetype": "brass architect desk lamp",
            "torso_shell": "Curved emerald-and-brass parabolic banker's lamp hood cradled by an articulated twin-arm brass gooseneck bracket.",
            "head_crest": "Miniature articulated brass canopy visor crowned with a knurled rotary dimmer switch finial.",
            "limbs_locomotion": "Weighted stepped brass pedestal legs with hinged elbow pivots that tilt its beam smoothly.",
            "tail_appendage": "Swinging beaded brass pull-chain ending in a gleaming acorn finial charm.",
            "material_contrast": "Warm mirror-burnished antique brass brackets framing a rich lacquered shade hood and radiant frosted glass diffuser.",
        },
        "lore": (
            "Tilts its brass cowl to spotlight secrets hidden in midnight reading rooms.",
            "Brasscowl focuses radiant heat and optical glare beneath its parabolic hood, pivoting on hinged brass joints to sweep glowing focal arcs across battlegrounds.",
        ),
    },
    "acoustic_guitar": {
        "species_slug": "strumhollow",
        "display_name": "Strumhollow",
        "taxonomic_order": "order_stringed_resonators",
        "rig_archetype": "biped_hopper",
        "chassis_form": "RESONATOR",
        "base_height_m": 1.04,
        "contour_kind": "acoustic_soundbox_silhouette",
        "eye_style": "eyes_warm_bead",
        "tail_tip": "tail_tuning_peg",
        "motif": "musical_instrument",
        "crest_style": "tuning_peg_crown",
        "specular_zone": "metallic_rim",
        "primary_channel": "Acoustic",
        "secondary_channel": "Kinetic",
        "colors": ((0.64, 0.38, 0.18), (0.86, 0.70, 0.44), (0.22, 0.14, 0.10)),
        "stats": (68, 64, 72, 70, 76),
        "passive_id": "passive_soundbox_overtone_hum",
        "mapping": {
            "source_object_archetype": "wooden acoustic guitar",
            "torso_shell": "Hourglass spruce soundboard carapace with carved rosette sound-hole rim and tensioned bronze string bridge.",
            "head_crest": "Slotted rosewood headstock crown flanked by symmetric polished brass tuning-peg fins.",
            "limbs_locomotion": "Rhythmic strumming bipedal feet that keep percussive cadence across stone floors.",
            "tail_appendage": "Tapered fretted neck ribbon ending in a resonant wooden bridge saddle.",
            "material_contrast": "Satin grained tonewood soundbox paired with crisp ivory binding inlays and gleaming bronze fretwire.",
        },
        "lore": (
            "Every footstep strums a warm wooden chord from its hollow chest.",
            "Strumhollow amplifies kinetic taps inside its arched spruce soundbox, firing resonant acoustic shockwaves that rattle brittle foes.",
        ),
    },
    "skateboard": {
        "species_slug": "kickdeck",
        "display_name": "Kickdeck",
        "taxonomic_order": "order_rolling_decks",
        "rig_archetype": "quadruped",
        "chassis_form": "VANE",
        "base_height_m": 0.78,
        "contour_kind": "curved_skate_deck_silhouette",
        "eye_style": "eyes_slate_steady",
        "tail_tip": "tail_kicktail_fin",
        "motif": "wheeled_deck",
        "crest_style": "sculpted_ridge_crest",
        "specular_zone": "metallic_rim",
        "primary_channel": "Kinetic",
        "secondary_channel": "Electric",
        "colors": ((0.72, 0.54, 0.32), (0.18, 0.18, 0.20), (0.88, 0.28, 0.22)),
        "stats": (64, 66, 90, 68, 62),
        "passive_id": "passive_urethane_carve_momentum",
        "mapping": {
            "source_object_archetype": "wooden maple skateboard",
            "torso_shell": "Curved 7-ply maple kicktail deck shell mounted with forged aluminum axle trucks and four beveled urethane wheels.",
            "head_crest": "Swept grip-tape nose ramp crest edged with twin gleaming axle-nut rivets.",
            "limbs_locomotion": "Low-slung carving quadruped stance balancing on high-rebound wheel-tread paws.",
            "tail_appendage": "Upturned maple kicktail paddle built for snappy pop-ollie launches.",
            "material_contrast": "Coarse matte charcoal grip-tape upper contrasted against warm laminated maple plies and brushed alloy axle trucks.",
        },
        "lore": (
            "Pops clean over park curbs on a whisper of spinning bearings.",
            "Kickdeck builds relentless carving speed across flat pavement, launching kinetic deck-slams and low-friction slide zones.",
        ),
    },
}


class DeterministicMockOpusGenesisProvider:
    """Deterministic zero-cost Opus 5.5 genesis double for offline unit tests."""

    provider_name: str = "mock_opus_genesis"
    model_id: str = "mock-claude-opus-5-5"
    is_mock: bool = True

    def __init__(self, *, inject_budget_violations: bool = False) -> None:
        self._inject_budget_violations = inject_budget_violations
        self.call_count: int = 0

    async def synthesize_species(
        self,
        *,
        ir: PhysicalIR,
        object_archetype_key: str,
        shrunk_axes: dict[str, float],
        existing_species_names: list[str],
    ) -> OpusGenesisResult:
        self.call_count += 1
        prof = _MOCK_PROFILES.get(object_archetype_key)
        if prof is None:
            digest = hashlib.sha256(object_archetype_key.encode("utf-8")).digest()
            base_slug = _sanitize_snake(object_archetype_key, fallback="curio", max_len=24)
            slug = f"{base_slug}kin"[:28]
            display = "".join(part.capitalize() for part in slug.split("_"))[:28]
            prim_ch: PhysicalChannel = (
                "Electric"
                if shrunk_axes.get("conductivity", 0.0) >= 0.65
                else "Optical"
                if shrunk_axes.get("optical_reflectivity", 0.0) >= 0.65
                else "Acoustic"
                if shrunk_axes.get("acoustic_resonance", 0.0) >= 0.65
                else "Kinetic"
            )
            sec_ch: PhysicalChannel = "Thermal" if prim_ch != "Thermal" else "Kinetic"
            prof = {
                "species_slug": slug,
                "display_name": display,
                "taxonomic_order": f"order_{base_slug}_constructs"[:50],
                "rig_archetype": ("biped_hopper", "quadruped", "floating_construct")[digest[0] % 3],
                "chassis_form": "ARTICULON",
                "base_height_m": 0.92,
                "contour_kind": f"{base_slug}_silhouette"[:52],
                "eye_style": "eyes_warm_bead",
                "tail_tip": f"tail_{base_slug}_charm"[:52],
                "motif": "compositional_part_graph",
                "crest_style": "sculpted_ridge_crest",
                "specular_zone": "polished_trim",
                "primary_channel": prim_ch,
                "secondary_channel": sec_ch,
                "colors": ((0.38, 0.44, 0.56), (0.78, 0.75, 0.70), (0.86, 0.54, 0.24)),
                "stats": (70, 70, 70, 70, 70),
                "passive_id": f"passive_{base_slug}_adapt"[:52],
                "part_graph": {
                    "torso_parts": [
                        {"part": "retro_dome_housing", "loc": (0.0, 0.01, 0.0), "rot_deg": (0.0, 0.0, 0.0), "scale": (1.0, 1.0, 1.0), "mirror_x": False, "zone": "primary", "specular": 0.35},
                        {"part": "decorative_band_trim", "loc": (0.0, 0.075, 0.0), "rot_deg": (0.0, 0.0, 0.0), "scale": (0.95, 1.0, 1.0), "mirror_x": False, "zone": "secondary", "specular": 0.88},
                        {"part": "knurled_dial", "loc": (0.06, 0.08, 0.04), "rot_deg": (-90.0, 0.0, 0.0), "scale": (0.9, 0.9, 0.9), "mirror_x": True, "zone": "accent", "specular": 0.94},
                        {"part": "claw_foot_pad", "loc": (0.08, 0.01, -0.095), "rot_deg": (0.0, 0.0, 0.0), "scale": (1.0, 1.0, 1.0), "mirror_x": True, "zone": "secondary", "specular": 0.22},
                    ],
                    "crest_parts": [
                        {"part": "aero_fin", "loc": (0.0, 0.0, 0.02), "rot_deg": (-10.0, 0.0, 0.0), "scale": (1.0, 1.0, 1.0), "mirror_x": False, "zone": "secondary", "specular": 0.55},
                        {"part": "bezel_ring", "loc": (0.0, -0.015, 0.045), "rot_deg": (0.0, 0.0, 0.0), "scale": (0.65, 0.65, 0.65), "mirror_x": False, "zone": "accent", "specular": 0.94},
                    ],
                },
                "mapping": {
                    "source_object_archetype": ir.observed.object_category_generic[:80],
                    "torso_shell": f"Chamfered rigid carapace faithfully echoing the silhouette of {ir.observed.object_category_generic}.",
                    "head_crest": f"Sculpted crown fin inspired by the upper fittings of {ir.observed.object_category_generic}.",
                    "limbs_locomotion": "Balanced articulated limbs engineered for agile city traversal.",
                    "tail_appendage": "Tapering counterbalance tail echoing the object's trailing contour.",
                    "material_contrast": "Satin sculpted main body accented by polished metallic edge bevels.",
                },
                "lore": (
                    f"An agile urban construct born from {ir.observed.object_category_generic}.",
                    f"First discovered in the field, {display} channels the physical signature of {ir.observed.object_category_generic} into crisp tactical bursts.",
                ),
            }

        slug = prof["species_slug"]
        p_ch: PhysicalChannel = prof["primary_channel"]
        s_ch: PhysicalChannel = prof["secondary_channel"]
        bypass_ch: PhysicalChannel = "Acoustic" if p_ch != "Acoustic" else "Thermal"
        c0, c1, c2 = prof["colors"]
        st = prof["stats"]

        # Optionally inject deliberate Law 1 / Law 3 / Law 4 / budget violations to test deterministic repair!
        sig_windup = 10 if self._inject_budget_violations else 24
        sig_tele = 6 if self._inject_budget_violations else 20
        sig_mag = 6500 if self._inject_budget_violations else 4600
        sig_cc = True if self._inject_budget_violations else False
        sig_cd = 60 if self._inject_budget_violations else 270
        core2_bypass: list[PhysicalChannel] = [] if self._inject_budget_violations else [bypass_ch]
        core2_rec = 8 if self._inject_budget_violations else 14
        stats_raw = (
            {
                "coherence_max": 110,
                "poise_max": 110,
                "speed_rating": 110,
                "recovery_rating": 110,
                "capacity_rating": 110,
            }
            if self._inject_budget_violations
            else {
                "coherence_max": st[0],
                "poise_max": st[1],
                "speed_rating": st[2],
                "recovery_rating": st[3],
                "capacity_rating": st[4],
            }
        )

        surface_by_ch: dict[PhysicalChannel, SurfaceTag] = {
            "Optical": "Reflective",
            "Electric": "Electrified",
            "Thermal": "Superheated",
            "Fluid": "Wet",
            "Kinetic": "LowFriction",
            "Acoustic": "Reflective",
        }

        def_face, def_limb, def_mount = infer_object_chassis_defaults(
            object_archetype_key,
            prof["rig_archetype"],
            prof["motif"],
        )
        proposal = OpusGenesisProposal.model_validate(
            {
                "species_slug": slug,
                "display_name": prof["display_name"],
                "taxonomic_order": prof["taxonomic_order"],
                "rig_archetype": prof["rig_archetype"],
                "chassis_form": prof["chassis_form"],
                "base_height_m": prof["base_height_m"],
                "contour_kind": prof["contour_kind"],
                "eye_style": prof["eye_style"],
                "tail_tip": prof["tail_tip"],
                "object_to_anatomy_mapping": prof["mapping"],
                "parametric_shell_spec": {
                    "archetype_motif": prof["motif"],
                    "torso_width_scale": 1.0,
                    "torso_height_scale": 1.0,
                    "torso_depth_scale": 1.0,
                    "bevel_ratio": 0.14,
                    "crest_style": prof["crest_style"],
                    "primary_feature_detail": prof["mapping"]["torso_shell"][:180],
                    "accent_feature_detail": prof["mapping"]["head_crest"][:180],
                    "specular_zone": prof["specular_zone"],
                    "primary_color_rgb": c0,
                    "secondary_color_rgb": c1,
                    "accent_color_rgb": c2,
                    "part_graph": prof.get("part_graph"),
                    "body_mode": "object_chassis",
                    "face_archetype": prof.get("face_archetype", def_face),
                    "face_mount": prof.get("face_mount", def_mount),
                    "limb_kit": prof.get("limb_kit", def_limb),
                },
                "base_stats": stats_raw,
                "passive_id": prof["passive_id"],
                "abilities": [
                    {
                        "ability_slug": f"{slug}_quick_snap",
                        "slot": "basic",
                        "display_name": f"{prof['display_name']} Snap"[:40],
                        "channel_tags": [p_ch],
                        "targeting_mode": "melee_arc",
                        "range_mm": 2600,
                        "radius_mm": 1200,
                        "arc_deg": 120,
                        "windup": 10,
                        "active": 6,
                        "recovery": 12,
                        "cooldown": 45,
                        "visual_cue": "shell_bevel_flash",
                        "audio_cue": "crisp_click",
                        "min_telegraph_ticks": 8,
                        "stamina_cost": 12,
                        "bypass_channels": [],
                        "nodes": [
                            {
                                "id": "n1",
                                "parent_id": None,
                                "primitive": "Impulse",
                                "channel": p_ch,
                                "magnitude_milli": 3300,
                                "displacement_mm": 1500,
                                "duration_ticks": 6,
                                "applies_hard_cc": False,
                                "surface_tag": None,
                                "trigger_condition": None,
                            },
                            {
                                "id": "n2",
                                "parent_id": "n1",
                                "primitive": "Impulse",
                                "channel": s_ch,
                                "magnitude_milli": 1500,
                                "displacement_mm": 0,
                                "duration_ticks": 6,
                                "applies_hard_cc": False,
                                "surface_tag": None,
                                "trigger_condition": "TARGET_PRIMED",
                            },
                        ],
                    },
                    {
                        "ability_slug": f"{slug}_field_cast",
                        "slot": "core_1",
                        "display_name": f"{prof['display_name']} Field"[:40],
                        "channel_tags": [p_ch, s_ch],
                        "targeting_mode": "point_aoe",
                        "range_mm": 6500,
                        "radius_mm": 2500,
                        "arc_deg": 360,
                        "windup": 16,
                        "active": 10,
                        "recovery": 14,
                        "cooldown": 150,
                        "visual_cue": "surface_pulse_ring",
                        "audio_cue": "resonant_sweep",
                        "min_telegraph_ticks": 14,
                        "stamina_cost": 24,
                        "bypass_channels": [],
                        "nodes": [
                            {
                                "id": "n1",
                                "parent_id": None,
                                "primitive": "SurfaceAlter",
                                "channel": p_ch,
                                "magnitude_milli": 1900,
                                "displacement_mm": 0,
                                "duration_ticks": 180,
                                "applies_hard_cc": False,
                                "surface_tag": surface_by_ch[p_ch],
                                "trigger_condition": None,
                            },
                            {
                                "id": "n2",
                                "parent_id": "n1",
                                "primitive": "FieldZone",
                                "channel": s_ch,
                                "magnitude_milli": 2400,
                                "displacement_mm": 0,
                                "duration_ticks": 120,
                                "applies_hard_cc": False,
                                "surface_tag": None,
                                "trigger_condition": "ALWAYS",
                            },
                        ],
                    },
                    {
                        "ability_slug": f"{slug}_kinetic_pivot",
                        "slot": "core_2",
                        "display_name": f"{prof['display_name']} Pivot"[:40],
                        "channel_tags": ["Kinetic", p_ch] if p_ch != "Kinetic" else ["Kinetic"],
                        "targeting_mode": "dash_vector",
                        "range_mm": 4500,
                        "radius_mm": 1200,
                        "arc_deg": 60,
                        "windup": 12,
                        "active": 10,
                        "recovery": core2_rec,
                        "cooldown": 155,
                        "visual_cue": "chassis_coil_surge",
                        "audio_cue": "snap_whoosh",
                        "min_telegraph_ticks": 10,
                        "stamina_cost": 20,
                        "bypass_channels": core2_bypass,
                        "nodes": [
                            {
                                "id": "n1",
                                "parent_id": None,
                                "primitive": "DashMod",
                                "channel": "Kinetic",
                                "magnitude_milli": 1900,
                                "displacement_mm": 3800,
                                "duration_ticks": 10,
                                "applies_hard_cc": False,
                                "surface_tag": None,
                                "trigger_condition": None,
                            },
                            {
                                "id": "n2",
                                "parent_id": "n1",
                                "primitive": "Impulse",
                                "channel": p_ch,
                                "magnitude_milli": 2200,
                                "displacement_mm": 1600,
                                "duration_ticks": 8,
                                "applies_hard_cc": False,
                                "surface_tag": None,
                                "trigger_condition": "ALWAYS",
                            },
                        ],
                    },
                    {
                        "ability_slug": f"{slug}_apex_burst",
                        "slot": "signature",
                        "display_name": f"{prof['display_name']} Apex"[:40],
                        "channel_tags": [p_ch, s_ch],
                        "targeting_mode": "cone_ground",
                        "range_mm": 7500,
                        "radius_mm": 3200,
                        "arc_deg": 90,
                        "windup": sig_windup,
                        "active": 14,
                        "recovery": 18,
                        "cooldown": sig_cd,
                        "visual_cue": "carapace_apex_flare",
                        "audio_cue": "grand_discharge",
                        "min_telegraph_ticks": sig_tele,
                        "stamina_cost": 36,
                        "bypass_channels": [],
                        "nodes": [
                            {
                                "id": "n1",
                                "parent_id": None,
                                "primitive": "FieldZone",
                                "channel": p_ch,
                                "magnitude_milli": sig_mag,
                                "displacement_mm": 1800,
                                "duration_ticks": 90 if sig_cc else 120,
                                "applies_hard_cc": sig_cc,
                                "surface_tag": surface_by_ch[p_ch],
                                "trigger_condition": None,
                            },
                            {
                                "id": "n2",
                                "parent_id": "n1",
                                "primitive": "Impulse",
                                "channel": s_ch,
                                "magnitude_milli": 2800,
                                "displacement_mm": 2200,
                                "duration_ticks": 10,
                                "applies_hard_cc": False,
                                "surface_tag": None,
                                "trigger_condition": "ALWAYS",
                            },
                        ],
                    },
                ],
                "lore": {
                    "tagline": prof["lore"][0],
                    "field_notes": prof["lore"][1],
                },
                "counterplay_tips": [
                    f"Side-step its telegraphed {p_ch} signature windup to expose its 18-tick recovery window.",
                    f"Exploit its {bypass_ch} bypass opening during dash pivots to interrupt combo chains.",
                ],
            }
        )

        meta = ProviderMeta(
            provider_name=self.provider_name,
            model_id=self.model_id,
            is_mock=True,
            input_tokens=0,
            output_tokens=0,
            cache_read_tokens=0,
            cache_creation_tokens=0,
            cost_micro_usd=0,
            latency_ms=1,
            request_id=f"mock-opus-{self.call_count}",
        )
        return OpusGenesisResult(proposal=proposal, meta=meta)
