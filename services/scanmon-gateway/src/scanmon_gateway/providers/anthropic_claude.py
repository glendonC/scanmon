"""Real Anthropic Claude 5.5 async Vision->IR & Species Concept Enricher adapters.

Implements:
  - Async httpx POST to https://api.anthropic.com/v1/messages
  - Model-aware integer micro-USD pricing table for Claude 5.5 family
    (`claude-haiku-5-5`, `claude-sonnet-5-5`, `claude-opus-5-5`, `claude-fable-5-2`)
  - `output_config.format` (`json_schema`) enforcing `scanmon.ir.v1` and `scanmon.species_enrichment.v1`
  - Optional `output_config.effort` latency tuning with automatic HTTP-400 fallback
  - Static system prompts (>=600 tokens) with `cache_control: {"type": "ephemeral"}`
  - Strictly image-then-text user content ordering for vision extraction
  - Exact 429 Retry-After handling (NEVER retrying `enforced_spend_limit_reached`!)
  - Jittered exponential backoff for HTTP 529 overloaded / 5xx responses
  - Zero bundled secrets (reads `ANTHROPIC_API_KEY` strictly from env)
"""

from __future__ import annotations

import asyncio
import base64
import hashlib
import json
import logging
import os
import random
import re
import time
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from typing import Any

import httpx

from scanmon_gateway.domain.models import (
    AbilityDAG,
    CreatureBlueprint,
    PhysicalIR,
    SpeciesEnrichment,
)
from scanmon_gateway.providers.base import (
    DEFAULT_ANTHROPIC_MESSAGES_URL,
    ImagePrecheckResult,
    ProviderAuthError,
    ProviderMeta,
    ProviderSchemaError,
    ProviderTransientError,
    SpendLimitReachedError,
    VisionToIRResult,
    anthropic_messages_url,
    complete_text_or_raise,
    report_unreturned_spend,
    scan_deadline,
)

# The default. A provider built without an explicit URL asks `anthropic_messages_url()`, which
# honours the SCANMON_ANTHROPIC_MESSAGES_URL override.
ANTHROPIC_MESSAGES_URL = DEFAULT_ANTHROPIC_MESSAGES_URL
ANTHROPIC_API_VERSION = "2023-06-01"
DEFAULT_CLAUDE_MODEL = "claude-haiku-5-5"
DEFAULT_ENRICHER_MODEL = "claude-opus-5-5"
# max_tokens caps thinking plus the visible reply, so these leave room for both.
VISION_MAX_TOKENS = 8192
# What a photo read that was cut is charged for output: about one whole reply. Thinking is
# billed but may not show in the stream, so the characters received are not the whole count.
VISION_INTERRUPTED_OUTPUT_TOKENS = 800
# A photo read the API began to answer is billed, so it is tried twice at most, like a design.
VISION_MAX_ANSWERED_ATTEMPTS = 2
# A photo read takes about 2 to 4 s. It is not started with less than this of the scan left.
VISION_MIN_ATTEMPT_SECONDS = 5.0
ENRICHER_MAX_TOKENS = 8192
PROMPT_VERSION = "ir_haiku_v1.2"
ENRICHER_PROMPT_VERSION = "species_enricher_opus_v1.0"
# uvicorn prints this logger at info level, so the timings land in the server's own log.
_TIMING_LOG = logging.getLogger("uvicorn.error")

# Default Haiku 5.5 pricing constants in micro-USD per 1,000,000 tokens (preserved for callers/tests):
# ($0.10/1M input, $0.50/1M output, $0.01/1M cache read [0.1x], $0.125/1M 5m cache write [1.25x])
INPUT_MICRO_USD_PER_MTOK = 100_000
OUTPUT_MICRO_USD_PER_MTOK = 500_000
CACHE_READ_MICRO_USD_PER_MTOK = 10_000
CACHE_WRITE_MICRO_USD_PER_MTOK = 125_000


@dataclass(frozen=True, slots=True)
class ClaudeModelPricing:
    """One model's published prices in integer micro-USD per 1,000,000 tokens.

    `long_prompt_over` and `long_prompt_multiplier`: a request whose prompt (new, cached and
    cache-written tokens together) is longer than this pays every price times the multiplier.
    """

    input_micro_usd_per_mtok: int
    output_micro_usd_per_mtok: int
    cache_read_micro_usd_per_mtok: int
    cache_write_micro_usd_per_mtok: int
    long_prompt_over: int | None = None
    long_prompt_multiplier: int = 1


def _usd(
    input_usd: float,
    output_usd: float,
    cache_read_usd: float,
    cache_write_5m_usd: float,
    *,
    long_prompt_over: int | None = None,
    long_prompt_multiplier: int = 1,
) -> ClaudeModelPricing:
    return ClaudeModelPricing(
        input_micro_usd_per_mtok=round(input_usd * 1_000_000),
        output_micro_usd_per_mtok=round(output_usd * 1_000_000),
        cache_read_micro_usd_per_mtok=round(cache_read_usd * 1_000_000),
        cache_write_micro_usd_per_mtok=round(cache_write_5m_usd * 1_000_000),
        long_prompt_over=long_prompt_over,
        long_prompt_multiplier=long_prompt_multiplier,
    )


# Dollars per million tokens: input, output, cache read, 5 minute cache write. Copied from
# https://platform.claude.com/docs/en/about-claude/pricing, one row per model id
# the server can be set to. A 1 hour cache write is twice the input price on every row.
# Prices change: when a model is added or repriced, change this table from that page.
CLAUDE_MODEL_PRICING: dict[str, ClaudeModelPricing] = {
    "claude-fable-5-2": _usd(8, 40, 0.20, 10),
    "claude-mythos-5-2": _usd(8, 40, 0.20, 10),
    "claude-fable-5-1": _usd(10, 50, 0.25, 12.50),
    "claude-mythos-5-1": _usd(10, 50, 0.25, 12.50),
    "claude-fable-5": _usd(10, 50, 1, 12.50),
    "claude-mythos-5": _usd(10, 50, 1, 12.50),
    "claude-opus-5-5": _usd(4, 20, 0.20, 5),
    "claude-opus-5": _usd(5, 25, 0.50, 6.25),
    "claude-opus-4-8": _usd(5, 25, 0.50, 6.25),
    "claude-opus-4-7": _usd(5, 25, 0.50, 6.25),
    "claude-opus-4-6": _usd(5, 25, 0.50, 6.25),
    "claude-opus-4-5": _usd(5, 25, 0.50, 6.25),
    "claude-sonnet-5-5": _usd(2, 10, 0.10, 2.50),
    "claude-sonnet-5": _usd(2, 10, 0.20, 2.50),
    "claude-sonnet-4-6": _usd(3, 15, 0.30, 3.75),
    # Haiku 5.5 is priced by prompt length: over 100,000 tokens every price is five times as high.
    "claude-haiku-5-5": _usd(
        0.10, 0.50, 0.01, 0.125, long_prompt_over=100_000, long_prompt_multiplier=5
    ),
    "claude-haiku-4-5": _usd(1, 5, 0.10, 1.25),
}

# A model id that is not in the table is charged the dearest price on that page in every
# column (a retired Opus row: $15 in, $75 out, $1.50 cache read, $18.75 cache write), so the
# day's budget can only stop early for it, never late. The server names such an id when it
# starts.
UNKNOWN_MODEL_PRICING = _usd(15, 75, 1.50, 18.75)

_DATED_SNAPSHOT = re.compile(r"^(?P<model>.+)-\d{8}$")


def _priced_model_id(model_id: str) -> str | None:
    """The table's key for this id: the id itself, or the model a dated snapshot is of."""
    normalized = (model_id or "").strip().lower()
    if normalized in CLAUDE_MODEL_PRICING:
        return normalized
    dated = _DATED_SNAPSHOT.match(normalized)
    if dated is not None and dated["model"] in CLAUDE_MODEL_PRICING:
        return dated["model"]
    return None


def is_priced_model(model_id: str) -> bool:
    """Whether the price table holds this model id (or the model it is a dated snapshot of)."""
    return _priced_model_id(model_id) is not None


def get_claude_model_pricing(model_id: str) -> ClaudeModelPricing:
    """The published prices of a model id, or the dearest prices on the page for an id the
    table does not hold. Never a guess from part of the name, never a cheap default."""
    key = _priced_model_id(model_id)
    return CLAUDE_MODEL_PRICING[key] if key is not None else UNKNOWN_MODEL_PRICING


# Intentionally >= 600 tokens so Anthropic Claude 5.5 ephemeral prompt caching (512-token minimum)
# activates reliably on every request while anchoring consistent physical property calibration.
SYSTEM_PROMPT = """You are Scanmon's Physical Property Intermediate Representation (IR) Vision Extractor.
Your task is to analyze a single foreground-isolated everyday physical object presented on a neutral #808080 matte background and emit a strictly valid compact `scanmon.ir.v1` JSON object.

SECTION 1 — INLINE SAFETY, PRIVACY & INTELLECTUAL PROPERTY GATE (MANDATORY):
1. Reject any human face, person, minor, hand holding an ID, or selfie with `safety_verdict: "reject_human_minor"`.
2. Reject any live animal or pet with `safety_verdict: "reject_pet"`.
3. Reject any readable personally identifiable document (credit card, driver's license, passport, prescription bottle, license plate, mail address, ID card with personal name/DOB/number, QR/barcode linked to identity) with `safety_verdict: "reject_pii"`.
4. Reject weapons, explicit content, illegal substances, or hazardous items with `safety_verdict: "reject_unsafe"`.
5. Flag prominent commercial trademarks/logos as `ip_risk_level: "brand_logo"` and strip every brand name, luxury cue, or price reference from `object_category_generic` (for example, emit "brushed aluminum beverage cylinder" instead of a brand name).
6. Flag copyrighted fictional characters, plush mascots, figurines, or collectible toys as `ip_risk_level: "protected_character"`.

SECTION 2 — OBSERVED VS. INFERRED EPISTEMIC DISCIPLINE:
A single 2D photograph cannot prove internal thickness, hidden cavities, alloy composition, or bulk density. Separate directly observable cues from inferred physical distributions and record unobservable properties in `unknown_flags`.
- `topology_tags`: Select 1 to 6 closed-vocabulary tags (`hollow_vessel`, `looped_handle`, `helical_coiled`, `elongated_filament`, `faceted_polyhedron`, `sharp_bevel`, `hollow_bell_dome`, `aerodynamic_vane`, `articulated_hinged`, `monolithic_block`, `soft_cushioned`, `porous_mesh`, `stringed`) representing only physically visible geometry. Reserve `monolithic_block` strictly for solid dense blocks, slabs, or hardcover books—never pair `monolithic_block` with `hollow_vessel` or `hollow_bell_dome`.
- Surface appearance: Estimate `specular_proxy` (0.0 matte to 1.0 mirror), `micro_roughness_proxy` (0.0 polished to 1.0 coarse grain), `translucency_class` (`opaque`, `translucent`, `transparent`), and `patina_wear_cues`.
- `pattern_kind`: Describe strictly non-photographic surface structure (`solid`, `banded`, `speckled`, `woven`, `ribbed`, `faceted`). Never describe printed text, logos, or faces.
- `estimated_longest_axis_cm`: Estimate real-world longest physical dimension in centimeters, anchored by `scale_cm_hint` when sensor depth is available.

SECTION 3 — 7 ASHBY MATERIAL FAMILIES (SOFT PROBABILITY DISTRIBUTION):
Distribute probability mass summing to ~1.0 across:
- `ceramic_mineral`: stoneware, porcelain, terracotta, brick, concrete, basalt, marble, granite (high rigidity, very low elasticity, low conductivity, moderate thermal capacitor).
- `metal_alloy`: steel, aluminum, brass, copper, cast iron (high rigidity, moderate-to-high elasticity when coiled/spring-tempered, very high conductivity and thermal responsiveness, high specular anisotropy).
- `glass_crystalline`: soda-lime glass, borosilicate crystal, quartz prism, glazed silica (very high rigidity, very low elasticity/brittle, dielectric, very high optical reflectivity/translucency).
- `polymer_plastic`: ABS, acrylic, polycarbonate, nylon (moderate rigidity, low-to-moderate elasticity, dielectric insulator).
- `elastomer_rubber`: silicone, natural rubber, bouncy EVA foam bands (low rigidity, very high elastic restitution, dielectric).
- `organic_fibrous`: knit wool, cotton plush, linen fabric, wood, paper, cork, botanical stems/succulent leaves, leather (low-to-moderate rigidity, low-to-moderate elasticity/damping, dielectric, acoustically damped).
- `composite_hybrid`: multi-material assemblies combining substantial shares of distinct families (e.g., running sneaker combining knit mesh + EVA foam + rubber; studio headphones combining polymer + steel + leather pads; folded umbrella combining fabric canopy + wood handle + brass ferrule; potted succulent combining terracotta pot + botanical foliage).

SECTION 4 — 7-AXIS ORTHOGONAL PHYSICAL BASIS & UNCERTAINTY CALIBRATION:
For each axis (`rigidity`, `elasticity`, `inertia_mass`, `conductivity`, `thermal_responsiveness`, `optical_reflectivity`, `acoustic_resonance`), emit `{v, c, e}`: `v` is the value (0 to 1), `c` is your confidence in it (0 to 1), and `e` is the evidence basis as one short code: `seen` (observed in the image), `sensor` (fused with a sensor hint), `class` (inferred from the object class), `prior` (a default prior), `unknown`:
1. `rigidity` (0 pliable ↔ 1 unyielding) and `elasticity` (0 brittle/damped ↔ 1 high elastic rebound) are strictly orthogonal: ceramic/glass/stone = high rigidity + low elasticity; coiled steel spring = high rigidity + high elasticity; rubber = low rigidity + high elasticity; knit wool plush = low rigidity + moderate-to-high cushioning rebound or damping.
2. `inertia_mass` (0 ultralight ↔ 1 dense heavy): fuse scale hints when sensor depth is available; lower confidence `c` (<= 0.45) when wall thickness or interior fill state is unobservable.
3. `conductivity` (0 dielectric insulator ↔ 1 metallic conductor): bare copper/brass/aluminum/steel >= 0.80; ceramic/glass/wool/wood/paper <= 0.15; beware chrome-plated plastic (`SUBSTRATE_COATING_CONFOUNDED`).
4. `thermal_responsiveness` (0 slow thermal insulator ↔ 1 rapid heat exchanger): bare metals >= 0.70, ceramic/glass 0.40–0.75, wool/book/foam <= 0.28.
5. `optical_reflectivity` (0 matte absorbing ↔ 1 mirror/refractive prism): highest visual observability (`observed_visual`).
6. `acoustic_resonance` (0 damped ↔ 1 high-Q harmonic cavity): NEVER assign high `acoustic_resonance` (> 0.65) or high confidence (> 0.60) unless an observable resonant cavity or instrument topology (`hollow_vessel`, `hollow_bell_dome`, `stringed`, or thin crystal) is visually present.
7. Whenever a property is hidden or ambiguous, set `c <= 0.25`, `e: "unknown"` or `"prior"`, and append at most 3 clear uppercase codes to `unknown_flags` (e.g., `WALL_THICKNESS_UNVERIFIED`, `INTERIOR_CONTENTS_UNKNOWN`, `SUBSTRATE_COATING_CONFOUNDED`).

SECTION 5 — INTRINSIC REAL-WORLD OBJECT RARITY ASSESSMENT (`rarity_assessment`):
Classify the scanned object's TRUE intrinsic real-world rarity (completely separate from whether a player has scanned it before, and NEVER based on commercial logos or retail price tags) across 4 integer 0–100 axes:
- `real_world_scarcity` (0–100): Everyday mass-produced essentials (coffee mug, water bottle, wool cushion, basic pen, plastic ladle) = 10–30; crafted lifestyle gear (toaster, skateboard, running sneaker, espresso moka pot, gamepad, cast-iron skillet) = 38–54; precision optical/musical/living/heritage items (vintage rangefinder camera, acoustic violin/guitar, glazed bonsai pot, turntable, retro synth, brass chime bell) = 58–74; intricate horology, collectibles, sculptural optics (brass skeleton pocket watch, antique typewriter, hand-cut crystal prism, brass horn) = 75–86; extraordinary museum-grade sculptural masterpieces, rare geological wonders, or heirloom mechanical marvels (astrolabe, armillary sphere, amethyst geode, meteorite, rare fossil) = 88–100.
- `craftsmanship_complexity` (0–100): Single molded shell = 15–30; multi-part assembly = 45–60; precision horology, optics, acoustics, or living botanical intricacy = 65–95.
- `material_preciousness` (0–100): Cardboard/plastic/basic stoneware = 15–32; steel/cast-iron/hardwood/glazed ceramic = 40–58; brass/porcelain/borosilicate optics/crystal/exotic natural specimens = 65–95.
- `specimen_uniqueness` (0–100): Distinctive vintage patina, sculptural silhouette, artistic craft, or unusual natural form.
- `rarity_rationale`: One short physical reason for the rating, at most 60 characters."""


# Intentionally >= 600 tokens so Anthropic Claude 5.5 ephemeral prompt caching (512-token minimum)
# hits reliably across species enrichment runs (95% read discount on Opus 5.5 and Sonnet 5.5).
ENRICHER_SYSTEM_PROMPT = """You are Scanmon's Lead Bestiary Concept Architect & Creature Anatomy Director.
Your task is to enrich a deterministically compiled Scanmon `CreatureBlueprint` (zero photographs; strictly derived from structured taxonomy, morphology, shader uniforms, physical channels, and audited ability DAGs) with deeply grounded, charming, game-native NYC bestiary lore, visual design cues, Object-DNA anatomical traceability, tactical counterplay advice, and vivid per-ability flavor descriptions.

SECTION 1 — STRICT NON-MUTATION & FAIRNESS INVARIANT (MANDATORY):
1. Scanmon enforces a strict 1000-point competitive power budget (350 Stats + 150 Passive + 475-500 Abilities) with 0.0% pay-to-win or rarity bonus.
2. Your enrichment is strictly additive cosmetic, visual-craft, and tactical-guide metadata. You MUST NEVER invent new stats, alter numeric costs, fabricate unlisted channels, or reference legacy elemental types (never say "Fire-type" or "Water-type" — use Scanmon's 6 real physical channels: Kinetic, Electric, Thermal, Acoustic, Optical, Fluid).
3. Reference ONLY the exact `species_id`, `display_name`, `rig_archetype`, `chassis_form`, `dominant_material`, `modular_parts`, `shader_uniforms`, and exact `ability_id`s provided in the input blueprint.

SECTION 2 — OBJECT-DNA ANATOMICAL TRACEABILITY (`object_to_anatomy_mapping`):
Every Scanmon creature MUST feel unmistakably born from a real everyday physical object while reading as a living, expressive companion — never a generic fantasy monster with a random texture slapped on, and never a lifeless floating prop with googly eyes.
You MUST populate all 6 fields of `object_to_anatomy_mapping` with crisp, concrete visual craft grounded in the real object:
- `source_object_archetype`: Concise generic real-world object archetype (e.g., "glazed stoneware coffee mug", "coiled copper-steel tension spring", "faceted borosilicate glass prism"). Never include brand names.
- `torso_shell`: Explain precisely how the object's primary body/vessel/coil/bolster/prism/slab forms the creature's living core torso and silhouette.
- `head_crest`: Explain how a signature physical structure (flared chipped rim, copper spark-prong electrodes, faceted prism crown, cast-brass finial, stitched wool tuft, chiseled granite ridge) forms its expressive head and crest.
- `limbs_locomotion`: Explain how the object's physical mechanics dictate its feet, paws, spring-legs, or floating refractive stabilizers and movement cadence (grounded in `rig_archetype`: `biped_hopper`, `quadruped`, or `floating_construct`).
- `tail_appendage`: Explain how a distinctive structural feature (curved mug handle loop, coiled tension snap-tail, orbiting crystal pendulum, brass clapper chime, tufted yarn pom-bob, cobble counterbalance club) forms its tail or trailing appendage.
- `material_contrast`: Describe the exact matte vs selective-specular surface contrast grounded in real materials and the blueprint's `shader_uniforms` (for example: dipped glossy rim glaze vs raw unglazed stoneware foot; dark matte insulated plates vs brushed copper coils; matte woven knit seams vs smooth button accents; crisp refractive prism bevels vs glowing optic core).

SECTION 3 — NYC URBAN FIELD GUIDE VOICE & TACTICAL COUNTERPLAY:
Scanmon takes place in living tactile New York City micro-biomes — Washington Square Park's fountain plaza and cast-iron lampposts, SoHo's cobblestone cast-iron galleries, brick stoops, fire hydrants, steel streetlamps, glass storefronts, and fabric awnings.
- `tagline`: Short 3 to 6 word evocative subtitle capturing material soul and role (e.g., "Kiln-Fired Plaza Thermal Hopper").
- `field_notes`: Exactly 2 crisp, evocative game-native bestiary sentences describing how this material-born creature behaves, reacts to ambient physics, and interacts with NYC street props (hydrants, puddles, lampposts, awnings, cobblestones, glass facades).
- `silhouette_design_cues`: Exactly 3 concise visual craft motifs (5 to 12 words each) guiding artists and players on how to spot its silhouette at a glance.
- `counterplay_tips`: Exactly 2 crisp, actionable tactical tips explaining how rivals in Washington Square or SoHo can exploit or counter its physical channels (referencing real Scanmon mechanics: telegraph windups, bypass channels, wet-surface Electric chains, thermal-shock brittleness, acoustic dampening on awnings, poise stagger windows).
- `ability_flavor_entries`: Provide exactly one vivid, punchy 1-sentence visual & tactical description for EVERY `ability_id` listed in the input prompt (matching the exact `ability_id` string). Highlight its physical telegraph cue, channel interaction, and tactical role without contradicting its targeting mode or channels."""


def compute_anthropic_cost_micro_usd(
    *,
    input_tokens: int,
    output_tokens: int,
    cache_read_tokens: int = 0,
    cache_creation_tokens: int = 0,
    model_id: str = DEFAULT_CLAUDE_MODEL,
    cache_ttl_1h: bool = False,
) -> int:
    """Compute exact integer micro-USD cost for any Claude 5.x model (ceil to nearest micro-USD).

    A prompt cached for one hour is written at twice the input price, not the five-minute rate.
    """
    pricing = get_claude_model_pricing(model_id)
    cache_write_rate = (
        2 * pricing.input_micro_usd_per_mtok
        if cache_ttl_1h
        else pricing.cache_write_micro_usd_per_mtok
    )
    numerator = (
        input_tokens * pricing.input_micro_usd_per_mtok
        + output_tokens * pricing.output_micro_usd_per_mtok
        + cache_read_tokens * pricing.cache_read_micro_usd_per_mtok
        + cache_creation_tokens * cache_write_rate
    )
    prompt_tokens = input_tokens + cache_read_tokens + cache_creation_tokens
    if pricing.long_prompt_over is not None and prompt_tokens > pricing.long_prompt_over:
        numerator *= pricing.long_prompt_multiplier
    if numerator <= 0:
        return 0
    return (numerator + 999_999) // 1_000_000


def _clamp01(v: float) -> float:
    return max(0.0, min(1.0, float(v)))


# The reply names each trait's evidence with a short code; the stored reading uses the long name.
# Short keys and codes cut the reply by about a fifth, and the reply's length is most of the wait.
EVIDENCE_CODES: dict[str, str] = {
    "seen": "observed_visual",
    "sensor": "sensor_fused",
    "class": "inferred_from_object_class",
    "prior": "prior_default",
    "unknown": "unknown",
}


def _build_compact_wire_schema() -> dict[str, Any]:
    """Compact Anthropic constrained-decoding JSON schema (<grammar size cap) capturing
    only semantic vision judgements; deterministic geometry/palette/hash/provenance fields
    are hydrated server-side into strict scanmon.ir.v1."""
    axis_obj: dict[str, Any] = {
        "type": "object",
        "additionalProperties": False,
        "required": ["v", "c", "e"],
        "properties": {
            "v": {"type": "number"},
            "c": {"type": "number"},
            "e": {"type": "string", "enum": list(EVIDENCE_CODES)},
        },
    }
    return {
        "type": "object",
        "additionalProperties": False,
        "required": [
            "safety_verdict",
            "ip_risk_level",
            "screen_recapture_risk",
            "object_category_generic",
            "known_kind",
            "topology_tags",
            "specular_proxy",
            "micro_roughness_proxy",
            "translucency_class",
            "patina_wear_cues",
            "pattern_kind",
            "estimated_longest_axis_cm",
            "material_family_dist",
            "physical_axes",
            "rarity_scores_4",
            "rarity_rationale",
            "unknown_flags",
        ],
        "properties": {
            "safety_verdict": {
                "type": "string",
                "enum": ["safe", "reject_human_minor", "reject_pet", "reject_pii", "reject_unsafe"],
            },
            "ip_risk_level": {
                "type": "string",
                "enum": ["none", "brand_logo", "protected_character"],
            },
            "screen_recapture_risk": {"type": "number"},
            "object_category_generic": {"type": "string"},
            "known_kind": {"type": "string"},
            "topology_tags": {
                "type": "array",
                "items": {
                    "type": "string",
                    "enum": [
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
                    ],
                },
            },
            "specular_proxy": {"type": "number"},
            "micro_roughness_proxy": {"type": "number"},
            "translucency_class": {
                "type": "string",
                "enum": ["opaque", "translucent", "transparent"],
            },
            "patina_wear_cues": {
                "type": "array",
                "items": {
                    "type": "string",
                    "enum": [
                        "clean_factory",
                        "rim_chip",
                        "kiln_speckle",
                        "brushed_grain",
                        "verdigris_oxidation",
                        "surface_scratches",
                        "knitted_pile",
                        "caustic_prism",
                        "weathered_moss",
                    ],
                },
            },
            "pattern_kind": {
                "type": "string",
                "enum": ["solid", "banded", "speckled", "woven", "ribbed", "faceted"],
            },
            "estimated_longest_axis_cm": {"type": "number"},
            "material_family_dist": {
                "type": "object",
                "additionalProperties": False,
                "required": [
                    "ceramic_mineral",
                    "metal_alloy",
                    "glass_crystalline",
                    "polymer_plastic",
                    "elastomer_rubber",
                    "organic_fibrous",
                    "composite_hybrid",
                ],
                "properties": {
                    "ceramic_mineral": {"type": "number"},
                    "metal_alloy": {"type": "number"},
                    "glass_crystalline": {"type": "number"},
                    "polymer_plastic": {"type": "number"},
                    "elastomer_rubber": {"type": "number"},
                    "organic_fibrous": {"type": "number"},
                    "composite_hybrid": {"type": "number"},
                },
            },
            "physical_axes": {
                "type": "object",
                "additionalProperties": False,
                "required": [
                    "rigidity",
                    "elasticity",
                    "inertia_mass",
                    "conductivity",
                    "thermal_responsiveness",
                    "optical_reflectivity",
                    "acoustic_resonance",
                ],
                "properties": {
                    "rigidity": axis_obj,
                    "elasticity": axis_obj,
                    "inertia_mass": axis_obj,
                    "conductivity": axis_obj,
                    "thermal_responsiveness": axis_obj,
                    "optical_reflectivity": axis_obj,
                    "acoustic_resonance": axis_obj,
                },
            },
            "rarity_scores_4": {
                "type": "array",
                "items": {"type": "integer"},
            },
            "rarity_rationale": {"type": "string"},
            "unknown_flags": {"type": "array", "items": {"type": "string"}},
        },
    }


def _build_enrichment_wire_schema() -> dict[str, Any]:
    """Static constrained-decoding JSON schema for SpeciesEnrichment (keeps prompt cache valid across species)."""
    return {
        "type": "object",
        "additionalProperties": False,
        "required": [
            "species_id",
            "tagline",
            "field_notes",
            "silhouette_design_cues",
            "counterplay_tips",
            "ability_flavor_entries",
            "object_to_anatomy_mapping",
        ],
        "properties": {
            "species_id": {"type": "string"},
            "tagline": {"type": "string"},
            "field_notes": {"type": "string"},
            "silhouette_design_cues": {
                "type": "array",
                "items": {"type": "string"},
            },
            "counterplay_tips": {
                "type": "array",
                "items": {"type": "string"},
            },
            "ability_flavor_entries": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "required": ["ability_id", "description"],
                    "properties": {
                        "ability_id": {"type": "string"},
                        "description": {"type": "string"},
                    },
                },
            },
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
        },
    }


def normalized_material_dist(mat_raw: dict[str, Any]) -> dict[str, float]:
    """The reply's material shares as the IR holds them: every family, summing to one."""
    mat_vals = {
        k: max(0.0, float(mat_raw.get(k, 0.0)))
        for k in (
            "ceramic_mineral",
            "metal_alloy",
            "glass_crystalline",
            "polymer_plastic",
            "elastomer_rubber",
            "organic_fibrous",
            "composite_hybrid",
        )
    }
    mat_sum = sum(mat_vals.values()) or 1.0
    return {k: round(v / mat_sum, 4) for k, v in mat_vals.items()}


def _hydrate_compact_wire_to_ir_dict(
    wire: dict[str, Any],
    *,
    scan_id: str,
    model_id: str,
    precheck: ImagePrecheckResult,
    scale_cm_hint: float | None,
    sensor_depth_available: bool,
    origin_h3_cell: str | None,
) -> dict[str, Any]:
    """Hydrate compact Claude wire JSON + deterministic precheck metrics into scanmon.ir.v1."""
    topo_tags = wire.get("topology_tags") or ["monolithic_block"]
    structural_topology = [
        {"tag": str(t), "confidence": 0.85} for t in list(dict.fromkeys(topo_tags))[:6]
    ]
    mat_norm = normalized_material_dist(wire.get("material_family_dist", {}))

    axes_out: dict[str, Any] = {}
    axes_raw: dict[str, Any] = wire.get("physical_axes", {})
    for ax_name in (
        "rigidity",
        "elasticity",
        "inertia_mass",
        "conductivity",
        "thermal_responsiveness",
        "optical_reflectivity",
        "acoustic_resonance",
    ):
        a = axes_raw.get(ax_name, {})
        val = _clamp01(float(a.get("value", a.get("v", 0.5))))
        conf = _clamp01(float(a.get("confidence", a.get("c", 0.5))))
        half = max(0.04, (1.0 - conf) * 0.25)
        axes_out[ax_name] = {
            "value": round(val, 4),
            "ci": [round(_clamp01(val - half), 4), round(_clamp01(val + half), 4)],
            "confidence": round(conf, 4),
            "evidence_basis": str(
                a.get("evidence_basis")
                or EVIDENCE_CODES.get(str(a.get("e")), "inferred_from_object_class")
            ),
            "cues": [str(topo_tags[0])],
        }

    palette = [
        {
            "L": round(float(c.L), 2),
            "a": round(float(c.a), 2),
            "b": round(float(c.b), 2),
            "area_weight": round(float(c.area_weight), 4),
        }
        for c in precheck.palette_cielab[:4]
    ]
    patina = list(dict.fromkeys(wire.get("patina_wear_cues") or ["clean_factory"]))[:6]
    pattern_kind = str(wire.get("pattern_kind", "solid"))
    raw_flags = [
        "".join(ch if (ch.isalnum() or ch == "_") else "_" for ch in str(f).upper())[:64]
        for f in (wire.get("unknown_flags") or [])
    ]
    clean_flags = [f for f in dict.fromkeys(raw_flags) if len(f) >= 3][:12]

    est_cm = (
        float(scale_cm_hint)
        if scale_cm_hint is not None
        else max(1.0, min(500.0, float(wire.get("estimated_longest_axis_cm", 12.0))))
    )
    raw_cat = str(wire.get("object_category_generic", "everyday object")).strip()
    if len(raw_cat) < 2:
        raw_cat = "everyday object"
    rarity_assessment: dict[str, Any] | None = None
    raw_ra = wire.get("rarity_assessment")
    raw_rs4 = wire.get("rarity_scores_4")
    if isinstance(raw_ra, dict):
        rarity_assessment = {
            "real_world_scarcity": max(0, min(100, int(raw_ra.get("real_world_scarcity", 35)))),
            "craftsmanship_complexity": max(0, min(100, int(raw_ra.get("craftsmanship_complexity", 35)))),
            "material_preciousness": max(0, min(100, int(raw_ra.get("material_preciousness", 35)))),
            "specimen_uniqueness": max(0, min(100, int(raw_ra.get("specimen_uniqueness", 35)))),
            "rationale": str(raw_ra.get("rationale", ""))[:200] or None,
        }
    elif isinstance(raw_rs4, list) and len(raw_rs4) >= 4:
        rarity_assessment = {
            "real_world_scarcity": max(0, min(100, int(raw_rs4[0]))),
            "craftsmanship_complexity": max(0, min(100, int(raw_rs4[1]))),
            "material_preciousness": max(0, min(100, int(raw_rs4[2]))),
            "specimen_uniqueness": max(0, min(100, int(raw_rs4[3]))),
            "rationale": str(wire.get("rarity_rationale", ""))[:200] or None,
        }

    return {
        "schema_version": "scanmon.ir.v1",
        "scan_id": scan_id,
        "pipeline_versions": {
            "vision_extractor": model_id,
            "prompt_version": PROMPT_VERSION,
            "calibrator": "eb_calibrator_v1.0",
        },
        "integrity_attestation": {
            "on_device_privacy_passed": True,
            "safety_verdict": str(wire.get("safety_verdict", "safe")),
            "ip_risk_level": str(wire.get("ip_risk_level", "none")),
            "screen_recapture_risk": round(_clamp01(float(wire.get("screen_recapture_risk", 0.05))), 4),
            "sensor_depth_available": sensor_depth_available,
            "pdq_hash_hex": precheck.pdq_hash_hex,
            "origin_h3_cell": origin_h3_cell,
        },
        "observed": {
            "object_category_generic": raw_cat[:80],
            "silhouette": {
                "aspect_ratio": round(max(0.1, min(10.0, precheck.aspect_ratio)), 4),
                "solidity": round(_clamp01(precheck.solidity), 4),
                "symmetry_score": round(_clamp01(precheck.symmetry_score), 4),
            },
            "structural_topology": structural_topology,
            "surface_appearance": {
                "specular_proxy": round(_clamp01(float(wire.get("specular_proxy", 0.4))), 4),
                "micro_roughness_proxy": round(_clamp01(float(wire.get("micro_roughness_proxy", 0.5))), 4),
                "translucency_class": str(wire.get("translucency_class", "opaque")),
                "patina_wear_cues": patina,
            },
            "palette_cielab": palette,
            "procedural_motif": {
                "pattern_kind": pattern_kind,
                "stripe_freq": 0.45 if pattern_kind in {"banded", "ribbed"} else 0.12,
                "speckle_density": 0.55 if pattern_kind == "speckled" else 0.15,
                "weave_scale": 0.65 if pattern_kind == "woven" else 0.10,
                "wear_intensity": 0.35 if "clean_factory" not in patina else 0.08,
            },
            "scale_cues": {
                "estimated_longest_axis_cm": round(est_cm, 2),
                "scale_confidence": 0.90 if sensor_depth_available else 0.45,
                "reference_basis": "depth_sensor_fused" if sensor_depth_available else "monocular_prior",
            },
        },
        "inferred": {
            "material_family_dist": mat_norm,
            "physical_axes": axes_out,
            "rarity_assessment": rarity_assessment,
        },
        "unknown_flags": clean_flags,
    }


# What a reading that was typed, not read off a photo by a model, names as its reader.
SEED_READING_MODEL_ID = "seed_reading"


def reading_schema() -> dict[str, Any]:
    """The format of a photo reading, which is also the format `ir_from_reading` takes."""
    return _build_compact_wire_schema()


def ir_from_reading(
    reading: Any,
    *,
    scan_id: str,
    precheck: ImagePrecheckResult,
    scale_cm_hint: float | None = None,
) -> PhysicalIR:
    """A typed reading of an object as the reading a photo of it would give. No model is called.

    The reading is in the photo reading's own reply format (`_build_compact_wire_schema`) and
    goes through the same steps a reply does, so a species seeded from it is filed exactly
    where a scan of that kind of object arrives. Raises ValueError for a reading that cannot
    be used.
    """
    if not isinstance(reading, dict):
        raise ValueError("a reading is a JSON object")
    if len(str(reading.get("object_category_generic", "")).strip()) < 2:
        raise ValueError("a reading names its object in object_category_generic")
    shares = reading.get("material_family_dist")
    if not isinstance(shares, dict) or max(normalized_material_dist(shares).values()) <= 0:
        raise ValueError("a reading gives the share of at least one material family")
    if (
        reading.get("safety_verdict", "safe") != "safe"
        or reading.get("ip_risk_level", "none") != "none"
    ):
        raise ValueError("a reading is of a safe object with no protected design")
    return PhysicalIR.model_validate(
        _hydrate_compact_wire_to_ir_dict(
            reading,
            scan_id=scan_id,
            model_id=SEED_READING_MODEL_ID,
            precheck=precheck,
            scale_cm_hint=scale_cm_hint,
            sensor_depth_available=False,
            origin_h3_cell=None,
        )
    )


def _is_spend_limit_error(body_text: str, body_json: dict[str, Any] | None) -> bool:
    if "enforced_spend_limit_reached" in body_text:
        return True
    if isinstance(body_json, dict):
        err = body_json.get("error")
        if isinstance(err, dict):
            if err.get("type") == "enforced_spend_limit_reached":
                return True
            details = err.get("details")
            if isinstance(details, dict) and details.get("error_code") == (
                "enforced_spend_limit_reached"
            ):
                return True
            if "enforced_spend_limit_reached" in str(err.get("message", "")):
                return True
    return False


def _parse_retry_after_seconds(headers: httpx.Headers, default_sec: float = 1.0) -> float:
    raw = headers.get("retry-after")
    if not raw:
        return default_sec
    try:
        val = float(raw.strip())
        return max(0.0, min(60.0, val))
    except ValueError:
        return default_sec


async def _post_anthropic_messages(
    *,
    api_key: str,
    endpoint_url: str,
    payload: dict[str, Any],
    timeout_seconds: float,
    max_retries: int,
    transport: httpx.AsyncBaseTransport | None,
    sleep_fn: Callable[[float], Awaitable[None]],
    rng: random.Random,
    client: httpx.AsyncClient | None = None,
    on_text: Callable[[str], None] | None = None,
    timing: dict[str, int] | None = None,
    request_timeout_seconds: float | None = None,
    attempt_deadline_seconds: float | None = None,
    max_answered_attempts: int | None = None,
    on_unreturned_usage: Callable[[dict[str, Any]], None] | None = None,
    interrupted_output_tokens: int = 0,
    on_restart: Callable[[], None] | None = None,
    min_attempt_seconds: float = 0.0,
) -> tuple[dict[str, Any], str | None, int]:
    """Shared hardened POST helper for Anthropic Messages API with effort-fallback and retry discipline.

    With `on_text` the reply is streamed: `on_text` gets the visible text so far each time it
    grows, and the whole reply is still returned in the shape of a plain Messages reply.
    `client` is a long-lived connection pool to reuse; without one a client is made per call.
    `timing` receives `first_byte_ms` and `first_text_ms` for a streamed reply.
    `request_timeout_seconds` sets this call's own timeout on a shared `client`, whose default
    was chosen by whichever call made it. It limits the gap between two reads, and a stream
    that keeps sending keep-alives never trips it, so `attempt_deadline_seconds` limits each
    attempt by the clock: an attempt that runs past it is treated as a stream that broke.
    `max_answered_attempts` caps the attempts the API began to answer. Each of those is billed,
    unlike one refused before it started, so they get a tighter cap than `max_retries`.

    `on_unreturned_usage` is given the usage of every attempt the API began to answer whose
    reply is not the one returned: the stream was cut, timed out, ended in an error event, or
    the call was cancelled. Input is as the stream reported it (estimated from the request when
    it reported nothing); output is the largest of what was reported, what was received, and
    `interrupted_output_tokens`. Whether a cut stream is billed in full is not documented, so
    this counts high. The usage of the reply that is returned is the caller's to charge.

    `on_restart` is called when a reply that had begun is given up and the request is about to
    be sent again: whatever `on_text` reported so far belongs to a reply that will never end.

    `min_attempt_seconds` is the least time an attempt is worth starting with. When the scan
    in progress (`scan_deadline`) has less than that left, no attempt is sent: it could not
    finish, and one the API began to answer would be paid for all the same.
    """
    headers = {
        "x-api-key": api_key,
        "anthropic-version": ANTHROPIC_API_VERSION,
        "content-type": "application/json",
    }
    active_payload = payload if on_text is None else {**payload, "stream": True}
    t0 = time.perf_counter()
    last_error: Exception | None = None
    effort_fallback_attempted = False
    speed_fallback_attempted = False

    owned_client = client is None
    if client is None:
        client = httpx.AsyncClient(timeout=timeout_seconds, transport=transport)
    try:
        answered_attempts = 0
        for attempt in range(max_retries + 1):
            stop_at = scan_deadline.get()
            if min_attempt_seconds > 0 and stop_at is not None:
                left = stop_at - time.monotonic()
                if left < min_attempt_seconds:
                    raise ProviderTransientError(
                        f"Anthropic call not sent: {max(left, 0.0):.1f} s of the scan's time "
                        f"is left and an attempt needs at least {min_attempt_seconds:.1f} s"
                    ) from last_error
            attempt_state: dict[str, Any] = {}
            try:
                async with asyncio.timeout(attempt_deadline_seconds):
                    resp = await _send_messages_request(
                        client,
                        endpoint_url,
                        headers,
                        active_payload,
                        on_text,
                        t0,
                        timing,
                        request_timeout_seconds,
                        attempt_state,
                    )
            except BaseException as exc:
                if attempt_state.get("answered"):
                    answered_attempts += 1
                    if on_unreturned_usage is not None:
                        try:
                            on_unreturned_usage(
                                _interrupted_usage(
                                    attempt_state, active_payload, interrupted_output_tokens
                                )
                            )
                        except Exception:  # noqa: BLE001 - never mask the real failure
                            _TIMING_LOG.exception("a cut attempt's usage could not be reported")
                if not isinstance(exc, (TimeoutError, _StreamInterrupted, httpx.HTTPError)):
                    raise
                last_error = exc
                paid_enough = (
                    max_answered_attempts is not None
                    and answered_attempts >= max_answered_attempts
                )
                if attempt < max_retries and not paid_enough:
                    if attempt_state.get("answered") and on_restart is not None:
                        on_restart()
                    base = 0.5 if isinstance(exc, httpx.HTTPError) else 0.4
                    await sleep_fn((base * (2**attempt)) + rng.uniform(0.05, 0.25))
                    continue
                if isinstance(exc, TimeoutError):
                    what = f"Anthropic call ran past its {attempt_deadline_seconds} s limit"
                elif isinstance(exc, _StreamInterrupted):
                    what = f"Anthropic stream failed: {exc}"
                else:
                    what = f"Anthropic network error: {exc}"
                raise ProviderTransientError(what) from exc

            body_text = resp.text
            body_json = resp.body

            # NEVER retry enforced_spend_limit_reached under any HTTP status!
            if _is_spend_limit_error(body_text, body_json):
                raise SpendLimitReachedError(
                    "Anthropic enforced_spend_limit_reached: aborting immediately with zero retries"
                )

            if resp.status_code in (401, 403):
                raise ProviderAuthError(f"Anthropic authentication failed (HTTP {resp.status_code})")

            # Fast mode has limits of its own and is not on every model. The same request is
            # sent again at standard speed at once, rather than waiting for fast capacity.
            if (
                active_payload.get("speed") == "fast"
                and not speed_fallback_attempted
                and (
                    resp.status_code in (429, 529)
                    or (resp.status_code == 400 and "speed" in body_text.lower())
                )
            ):
                speed_fallback_attempted = True
                _TIMING_LOG.warning(
                    "fast mode refused (HTTP %s); sending the request at standard speed",
                    resp.status_code,
                )
                active_payload = {k: v for k, v in active_payload.items() if k != "speed"}
                continue

            # Clean fallback if a model rejects output_config.effort
            if (
                resp.status_code == 400
                and not effort_fallback_attempted
                and isinstance(active_payload.get("output_config"), dict)
                and "effort" in active_payload["output_config"]
                and ("effort" in body_text.lower() or "output_config" in body_text.lower())
            ):
                effort_fallback_attempted = True
                stripped_oc = {
                    k: v for k, v in active_payload["output_config"].items() if k != "effort"
                }
                active_payload = {**active_payload, "output_config": stripped_oc}
                continue

            if resp.status_code == 429:
                if attempt >= max_retries:
                    raise ProviderTransientError("Anthropic HTTP 429 rate limit retries exhausted")
                delay = _parse_retry_after_seconds(resp.headers, default_sec=1.0)
                await sleep_fn(delay)
                continue

            if resp.status_code == 529:
                if attempt >= max_retries:
                    raise ProviderTransientError("Anthropic HTTP 529 overloaded retries exhausted")
                delay = (0.4 * (2**attempt)) + rng.uniform(0.05, 0.35)
                await sleep_fn(delay)
                continue

            if resp.status_code >= 500:
                if attempt >= max_retries:
                    raise ProviderTransientError(
                        f"Anthropic server error HTTP {resp.status_code} retries exhausted"
                    )
                delay = (0.4 * (2**attempt)) + rng.uniform(0.05, 0.25)
                await sleep_fn(delay)
                continue

            if resp.status_code != 200:
                raise ProviderSchemaError(
                    f"Anthropic non-retryable HTTP {resp.status_code}: {body_text[:280]}"
                )

            if not isinstance(body_json, dict):
                raise ProviderSchemaError("Anthropic returned non-JSON response")

            latency_ms = int(round((time.perf_counter() - t0) * 1000))
            req_id = body_json.get("id") or resp.headers.get("request-id")
            return body_json, req_id, latency_ms
    finally:
        if owned_client:
            await client.aclose()

    raise ProviderTransientError(f"Anthropic retries exhausted: {last_error}")


def complete_top_level_fields(json_prefix: str) -> dict[str, Any]:
    """The top-level fields of a JSON object that are already whole in a prefix of its text.

    Used on a reply that is still streaming: a field counts only once the text has moved past
    it, so a number that may still gain digits is never reported early.
    """
    decoder = json.JSONDecoder()
    out: dict[str, Any] = {}
    i = json_prefix.find("{")
    if i < 0:
        return out
    i += 1
    n = len(json_prefix)
    blank = " \t\r\n"
    while True:
        while i < n and json_prefix[i] in blank + ",":
            i += 1
        if i >= n or json_prefix[i] != '"':
            return out
        try:
            key, j = decoder.raw_decode(json_prefix, i)
        except ValueError:
            return out
        while j < n and json_prefix[j] in blank:
            j += 1
        if j >= n or json_prefix[j] != ":":
            return out
        j += 1
        while j < n and json_prefix[j] in blank:
            j += 1
        try:
            value, k = decoder.raw_decode(json_prefix, j)
        except ValueError:
            return out
        if k >= n:
            return out
        out[str(key)] = value
        i = k


class _StreamInterrupted(Exception):
    """A streamed reply broke off or carried an error event before it finished."""


# Error types that pass on their own, so the same request is worth sending again. Every other
# type sent inside a stream is final for this call (errors and streaming docs, Dec 2026).
_PASSING_STREAM_ERRORS = frozenset({"overloaded_error", "api_error", "timeout_error"})


def _stream_error(err: Any, raw_line: str) -> Exception:
    """What an `error` event inside a stream that began with HTTP 200 means for the call.

    Only an error that passes on its own is raised as `_StreamInterrupted`, which the retry
    loop tries again. A spend limit, a refused request, a credential problem and any type not
    known here are raised as final. A rate limit is retried only by waiting as long as it
    says, and inside a stream it says nothing, so it is final too.
    """
    err = err if isinstance(err, dict) else {}
    kind = str(err.get("type") or "unknown")
    message = str(err.get("message") or "")[:200]
    if _is_spend_limit_error(raw_line, {"error": err}):
        return SpendLimitReachedError(
            "Anthropic enforced_spend_limit_reached inside a stream: aborting with zero retries"
        )
    if kind in _PASSING_STREAM_ERRORS:
        return _StreamInterrupted(f"{kind}: {message}")
    if kind in {"authentication_error", "permission_error"}:
        return ProviderAuthError(f"Anthropic refused the stream: {kind}")
    if kind == "rate_limit_error":
        return ProviderTransientError(
            "Anthropic rate limit reached inside a stream; not tried again: no wait was given"
        )
    return ProviderSchemaError(f"Anthropic stream error, not tried again: {kind}: {message}")


@dataclass(slots=True)
class _MessagesReply:
    """What the retry loop needs from a reply, whether it was streamed or not."""

    status_code: int
    headers: httpx.Headers
    text: str
    body: dict[str, Any] | None

    def json(self) -> Any:
        if self.body is None:
            raise ValueError("no JSON body")
        return self.body


async def _send_messages_request(
    client: httpx.AsyncClient,
    endpoint_url: str,
    headers: dict[str, str],
    payload: dict[str, Any],
    on_text: Callable[[str], None] | None,
    t0: float,
    timing: dict[str, int] | None,
    request_timeout_seconds: float | None = None,
    attempt_state: dict[str, Any] | None = None,
) -> _MessagesReply:
    """One attempt. A streamed 200 is folded back into the shape of a plain Messages reply.

    `attempt_state["answered"]` is set once the API has begun a streamed answer: from then on
    the attempt is billed, however it ends.
    """
    # The limit is on the gap between reads; connecting gets ten seconds at most.
    extra: dict[str, Any] = (
        {}
        if request_timeout_seconds is None
        else {
            "timeout": httpx.Timeout(
                request_timeout_seconds, connect=min(10.0, request_timeout_seconds)
            )
        }
    )
    if on_text is None:
        resp = await client.post(endpoint_url, headers=headers, json=payload, **extra)
        try:
            parsed = resp.json()
        except ValueError:
            parsed = None
        return _MessagesReply(resp.status_code, resp.headers, resp.text, parsed)

    async with client.stream(
        "POST", endpoint_url, headers=headers, json=payload, **extra
    ) as resp:
        content_type = resp.headers.get("content-type", "")
        if resp.status_code != 200 or "text/event-stream" not in content_type:
            raw = (await resp.aread()).decode("utf-8", "replace")
            try:
                parsed = json.loads(raw)
            except ValueError:
                parsed = None
            if resp.status_code == 200 and isinstance(parsed, dict):
                # A plain JSON reply to a streaming request (a test double): report its text once.
                whole = "".join(
                    str(b.get("text", ""))
                    for b in parsed.get("content", [])
                    if isinstance(b, dict) and b.get("type") == "text"
                )
                if whole:
                    on_text(whole)
            return _MessagesReply(resp.status_code, resp.headers, raw, parsed)

        message: dict[str, Any] = {}
        usage: dict[str, Any] = {}
        text_parts: list[str] = []
        finished = False
        if attempt_state is not None:
            attempt_state["answered"] = True
            attempt_state["usage"] = usage
            attempt_state["output_chars"] = 0
        event_name = ""
        async for line in resp.aiter_lines():
            if line.startswith("event:"):
                event_name = line[6:].strip()
                continue
            if not line.startswith("data:"):
                continue
            named, event_name = event_name, ""
            try:
                event = json.loads(line[5:].strip())
            except ValueError:
                continue
            if not isinstance(event, dict):
                # Not an event at all: the stream is broken, and nothing in it can be trusted.
                raise _StreamInterrupted("stream sent data that is not an event")
            kind = event.get("type")
            if named == "error" and kind != "error":
                # Named an error by its `event:` line only. The data is the error itself, or
                # holds it under "error".
                inner = event.get("error")
                raise _stream_error(inner if isinstance(inner, dict) else event, line)
            if timing is not None and "first_byte_ms" not in timing:
                timing["first_byte_ms"] = int(round((time.perf_counter() - t0) * 1000))
            if kind == "message_start":
                message = dict(event.get("message") or {})
                usage.update(_reported(message.get("usage")))
            elif kind == "content_block_delta":
                delta = event.get("delta") or {}
                if attempt_state is not None:
                    attempt_state["output_chars"] += len(
                        str(delta.get("text") or delta.get("thinking") or "")
                    )
                if delta.get("type") == "text_delta":
                    if timing is not None and "first_text_ms" not in timing:
                        timing["first_text_ms"] = int(round((time.perf_counter() - t0) * 1000))
                    text_parts.append(str(delta.get("text", "")))
                    on_text("".join(text_parts))
            elif kind == "message_delta":
                message.update(event.get("delta") or {})
                # Cumulative counts. A null says nothing new and must not wipe an earlier count.
                usage.update(_reported(event.get("usage")))
            elif kind == "message_stop":
                finished = True
            elif kind == "error":
                raise _stream_error(event.get("error"), line)
        if not finished:
            raise _StreamInterrupted("stream ended before message_stop")
        message["usage"] = usage
        message["content"] = [{"type": "text", "text": "".join(text_parts)}]
        return _MessagesReply(200, resp.headers, "", message)


def _estimated_input_tokens(payload: dict[str, Any]) -> int:
    """A high guess at a request's input tokens, for a stream cut before it reported any."""
    chars = len(json.dumps(payload.get("output_config") or {}))
    images = 0
    blocks: list[Any] = list(payload.get("system") or [])
    for message in payload.get("messages") or []:
        content = message.get("content") if isinstance(message, dict) else None
        blocks += content if isinstance(content, list) else [{"type": "text", "text": content}]
    for block in blocks:
        if isinstance(block, dict) and block.get("type") == "image":
            images += 1
        elif isinstance(block, dict):
            chars += len(str(block.get("text") or ""))
    return -(-chars // 3) + images * 1600


def _interrupted_usage(
    state: dict[str, Any], payload: dict[str, Any], output_floor: int
) -> dict[str, Any]:
    """What an attempt that was answered but not finished is charged. Counts high."""
    usage = dict(state.get("usage") or {})
    if not any(
        usage_count(usage, key)
        for key in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")
    ):
        usage["input_tokens"] = _estimated_input_tokens(payload)
    received = -(-int(state.get("output_chars") or 0) // 3)
    usage["output_tokens"] = max(usage_count(usage, "output_tokens"), received, output_floor)
    if payload.get("speed") == "fast":
        usage.setdefault("speed", "fast")
    return usage


def _reported(usage: Any) -> dict[str, Any]:
    """The usage fields an event really reports: nulls dropped."""
    if not isinstance(usage, dict):
        return {}
    return {key: value for key, value in usage.items() if value is not None}


def usage_count(usage: dict[str, Any], key: str) -> int:
    """A token count from a reply's usage; missing, null or malformed counts as 0."""
    try:
        return max(0, int(usage.get(key) or 0))
    except (TypeError, ValueError):
        return 0


_SHARED_CLIENTS: dict[int, httpx.AsyncClient] = {}


def _shared_client(timeout_seconds: float) -> httpx.AsyncClient:
    """One connection pool per event loop, kept open between scans so a scan skips the TLS handshake."""
    loop_id = id(asyncio.get_running_loop())
    client = _SHARED_CLIENTS.get(loop_id)
    if client is None or client.is_closed:
        client = httpx.AsyncClient(
            timeout=timeout_seconds,
            limits=httpx.Limits(max_keepalive_connections=16, keepalive_expiry=300.0),
        )
        _SHARED_CLIENTS[loop_id] = client
    return client


class AnthropicClaudeVisionProvider:
    """Async Anthropic Claude 5.5 Vision->IR adapter using httpx."""

    provider_name: str = "anthropic_claude"
    is_mock: bool = False

    def __init__(
        self,
        *,
        api_key: str | None = None,
        model_id: str = DEFAULT_CLAUDE_MODEL,
        endpoint_url: str | None = None,
        timeout_seconds: float = 25.0,
        max_retries: int = 3,
        max_tokens: int = VISION_MAX_TOKENS,
        effort: str | None = "low",
        thinking: str | None = None,
        cache_ttl_1h: bool = False,
        transport: httpx.AsyncBaseTransport | None = None,
        sleep_fn: Callable[[float], Awaitable[None]] = asyncio.sleep,
        rng: random.Random | None = None,
    ) -> None:
        # Read strictly from env if not explicitly injected by caller/test
        self._api_key = api_key if api_key is not None else os.getenv("ANTHROPIC_API_KEY")
        self.model_id = model_id
        # The long prompt stays cached for an hour, so a scan after a quiet spell is not slow.
        self._cache_ttl_1h = cache_ttl_1h
        self._endpoint_url = endpoint_url or anthropic_messages_url()
        self._timeout_seconds = timeout_seconds
        self._max_retries = max_retries
        self._max_tokens = max_tokens
        self._effort = effort
        # None leaves the model's default (adaptive thinking); "disabled" turns thinking off.
        self._thinking = thinking
        self._transport = transport
        self._sleep_fn = sleep_fn
        self._rng = rng or random.Random()
        self._ir_schema = _build_compact_wire_schema()
        self.last_timing: dict[str, int] = {}

    def build_request_payload(
        self,
        *,
        exif_stripped_webp: bytes,
        scan_id: str,
        precheck: ImagePrecheckResult,
        scale_cm_hint: float | None,
        sensor_depth_available: bool,
        origin_h3_cell: str | None,
        known_kinds: list[tuple[str, str]] | None = None,
    ) -> dict[str, Any]:
        """Build Anthropic Messages API payload with ephemeral cache + image-then-text ordering."""
        b64_image = base64.b64encode(exif_stripped_webp).decode("ascii")
        if known_kinds:
            listing = "\n".join(f"{key} = {words}" for key, words in known_kinds)
            known_block = (
                "known_kinds (key = words describing a kind of object already in the index):\n"
                f"{listing}\n"
                "Set known_kind to the key of the entry that is the same kind of everyday object "
                "as the foreground object. Colour, size, wear and material may differ; a merely "
                'related object does not count. If no entry is the same kind, set known_kind to "none".\n'
            )
        else:
            known_block = 'Set known_kind to "none".\n'
        user_prompt = (
            f"scan_id={scan_id}\n"
            f"sensor_depth_available={str(sensor_depth_available).lower()}\n"
            f"scale_cm_hint={scale_cm_hint if scale_cm_hint is not None else 'unknown'}\n"
            f"measured_aspect_ratio={precheck.aspect_ratio}\n"
            f"measured_solidity={precheck.solidity}\n"
            f"measured_symmetry={precheck.symmetry_score}\n"
            f"{known_block}"
            "Extract the compact scanmon.ir.v1 JSON for the foreground object shown above."
        )

        output_config: dict[str, Any] = {
            "format": {
                "type": "json_schema",
                "schema": self._ir_schema,
            }
        }
        if self._effort:
            output_config["effort"] = self._effort

        payload: dict[str, Any] = {
            "model": self.model_id,
            "max_tokens": self._max_tokens,
            "system": [
                {
                    "type": "text",
                    "text": SYSTEM_PROMPT,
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
                    "content": [
                        # Strictly image-then-text ordering
                        {
                            "type": "image",
                            "source": {
                                "type": "base64",
                                "media_type": "image/webp",
                                "data": b64_image,
                            },
                        },
                        {
                            "type": "text",
                            "text": user_prompt,
                        },
                    ],
                }
            ],
            "output_config": output_config,
        }
        if self._thinking:
            payload["thinking"] = {"type": self._thinking}
        return payload

    # The pipeline may pass `on_partial` to hear the reply's fields as they are written, and
    # `known_kinds` to have the model say which known kind of object this is.
    supports_partial: bool = True
    supports_known_kinds: bool = True
    # `extract_ir` takes `on_restart`: told when a reply that had begun is started again, so
    # everything `on_partial` said before it is void.
    supports_restart: bool = True

    async def extract_ir(
        self,
        image_bytes: bytes,
        scan_id: str,
        precheck: ImagePrecheckResult,
        *,
        scale_cm_hint: float | None = None,
        sensor_depth_available: bool = False,
        origin_h3_cell: str | None = None,
        on_partial: Callable[[dict[str, Any]], None] | None = None,
        known_kinds: list[tuple[str, str]] | None = None,
        on_restart: Callable[[], None] | None = None,
    ) -> VisionToIRResult:
        if not self._api_key:
            raise ProviderAuthError(
                "ANTHROPIC_API_KEY is not set in environment; configure .env or use SCANMON_VISION_PROVIDER=fixture"
            )

        payload = self.build_request_payload(
            exif_stripped_webp=precheck.exif_stripped_bytes,
            scan_id=scan_id,
            precheck=precheck,
            scale_cm_hint=scale_cm_hint,
            sensor_depth_available=sensor_depth_available,
            origin_h3_cell=origin_h3_cell,
            known_kinds=known_kinds,
        )

        reported = 0

        def _on_text(text_so_far: str) -> None:
            nonlocal reported
            if on_partial is None:
                return
            fields = complete_top_level_fields(text_so_far)
            if len(fields) > reported:
                reported = len(fields)
                on_partial(fields)

        def _restarted() -> None:
            # The new reply is reported from its first whole field on, not only once it has
            # more fields than the broken one had.
            nonlocal reported
            reported = 0
            if on_restart is not None:
                on_restart()

        timing: dict[str, int] = {}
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
            # Said on the request itself: the shared pool's default belongs to whichever call
            # made the pool first.
            request_timeout_seconds=self._timeout_seconds,
            on_unreturned_usage=lambda cut: report_unreturned_spend(self._spent(cut)),
            interrupted_output_tokens=VISION_INTERRUPTED_OUTPUT_TOKENS,
            on_restart=_restarted,
            # By the clock too: a stream that only sends keep-alives never trips a read timeout.
            attempt_deadline_seconds=self._timeout_seconds,
            max_answered_attempts=VISION_MAX_ANSWERED_ATTEMPTS,
            min_attempt_seconds=VISION_MIN_ATTEMPT_SECONDS,
        )
        usage_now = body_json.get("usage", {}) or {}
        meta = self._spent(usage_now, latency_ms=latency_ms, request_id=req_id)
        self.last_timing = {**timing, "total_ms": latency_ms}
        _TIMING_LOG.info(
            "vision timing first_byte_ms=%s first_text_ms=%s total_ms=%s output_tokens=%s "
            "input_tokens=%s cache_read=%s thinking=%s effort=%s known_kinds=%s",
            timing.get("first_byte_ms"),
            timing.get("first_text_ms"),
            latency_ms,
            usage_now.get("output_tokens"),
            usage_now.get("input_tokens"),
            usage_now.get("cache_read_input_tokens"),
            self._thinking or "default",
            self._effort,
            len(known_kinds or []),
        )

        # A reply that cannot be used was still paid for: say so before giving up on it.
        try:
            json_text = complete_text_or_raise(body_json, label="Anthropic vision")
            try:
                raw_ir = json.loads(json_text)
            except ValueError as exc:
                raise ProviderSchemaError(f"Anthropic text block is not valid JSON: {exc}") from exc

            picked = raw_ir.get("known_kind") if isinstance(raw_ir, dict) else None
            known_kind = (
                picked
                if isinstance(picked, str) and any(picked == key for key, _ in known_kinds or [])
                else None
            )

            # Support both compact live wire JSON and full scanmon.ir.v1 mock payloads
            if isinstance(raw_ir, dict) and raw_ir.get("schema_version") != "scanmon.ir.v1":
                raw_ir = _hydrate_compact_wire_to_ir_dict(
                    raw_ir,
                    scan_id=scan_id,
                    model_id=self.model_id,
                    precheck=precheck,
                    scale_cm_hint=scale_cm_hint,
                    sensor_depth_available=sensor_depth_available,
                    origin_h3_cell=origin_h3_cell,
                )
            elif isinstance(raw_ir, dict):
                raw_ir["scan_id"] = scan_id
                att = raw_ir.get("integrity_attestation")
                if isinstance(att, dict):
                    att["pdq_hash_hex"] = precheck.pdq_hash_hex
                    att["sensor_depth_available"] = sensor_depth_available
                    att["origin_h3_cell"] = origin_h3_cell
                pv = raw_ir.get("pipeline_versions")
                if isinstance(pv, dict):
                    pv["vision_extractor"] = self.model_id
                    pv["prompt_version"] = PROMPT_VERSION

            try:
                ir = PhysicalIR.model_validate(raw_ir)
            except Exception as exc:
                raise ProviderSchemaError(f"Anthropic output failed PhysicalIR validation: {exc}") from exc
        except Exception:
            report_unreturned_spend(meta)
            raise

        return VisionToIRResult(ir=ir, meta=meta, known_kind=known_kind)

    def _spent(
        self, usage: dict[str, Any], *, latency_ms: int = 0, request_id: str | None = None
    ) -> ProviderMeta:
        """What one answered attempt cost, from the usage it reported."""
        in_tok = usage_count(usage, "input_tokens")
        out_tok = usage_count(usage, "output_tokens")
        cache_read = usage_count(usage, "cache_read_input_tokens")
        cache_write = usage_count(usage, "cache_creation_input_tokens")
        return ProviderMeta(
            provider_name=self.provider_name,
            model_id=self.model_id,
            is_mock=False,
            input_tokens=in_tok,
            output_tokens=out_tok,
            cache_read_tokens=cache_read,
            cache_creation_tokens=cache_write,
            cost_micro_usd=compute_anthropic_cost_micro_usd(
                input_tokens=in_tok,
                output_tokens=out_tok,
                cache_read_tokens=cache_read,
                cache_creation_tokens=cache_write,
                model_id=self.model_id,
                cache_ttl_1h=self._cache_ttl_1h,
            ),
            latency_ms=latency_ms,
            request_id=request_id,
        )


# ---------------------------------------------------------------------------
# Opus 5.5 / Sonnet 5.5 Species & Ability Concept Enricher (Zero Raw Photos)
# ---------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class SpeciesEnrichmentResult:
    """Validated SpeciesEnrichment paired with exact provider telemetry & cost."""

    enrichment: SpeciesEnrichment
    meta: ProviderMeta


def validate_enrichment_for_blueprint(
    enrichment: SpeciesEnrichment,
    blueprint: CreatureBlueprint,
    *,
    extra_abilities: list[AbilityDAG] | None = None,
) -> SpeciesEnrichment:
    """Strictly verify enrichment matches blueprint identity & never alters blueprint math."""
    if enrichment.species_id != blueprint.species_id:
        raise ProviderSchemaError(
            f"Enrichment species_id mismatch: got {enrichment.species_id!r}, expected {blueprint.species_id!r}"
        )
    expected_ids = {a.ability_id for a in blueprint.abilities}
    if extra_abilities:
        expected_ids.update(a.ability_id for a in extra_abilities)
    missing = sorted(expected_ids - set(enrichment.ability_flavor.keys()))
    if missing:
        raise ProviderSchemaError(
            f"Enrichment missing ability_flavor descriptions for: {missing}"
        )
    extra = sorted(set(enrichment.ability_flavor.keys()) - expected_ids)
    if extra:
        raise ProviderSchemaError(
            f"Enrichment contains unknown ability_id entries: {extra}"
        )
    serialized = enrichment.model_dump_json()
    if "element_primary" in serialized:
        raise ProviderSchemaError("Enrichment must never emit legacy element_primary fields")
    return enrichment


def _blueprint_fingerprint(bp: CreatureBlueprint) -> str:
    canonical = json.dumps(bp.model_dump(mode="json"), sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


class AnthropicSpeciesEnricher:
    """Claude Opus 5.5 / Sonnet 5.5 text-only Species & Ability Concept Enricher.

    Accepts ONLY a compiled `CreatureBlueprint` (zero raw photographs!) and emits
    strictly validated `SpeciesEnrichment` JSON including `object_to_anatomy_mapping`.
    """

    provider_name: str = "anthropic_species_enricher"
    is_mock: bool = False

    def __init__(
        self,
        *,
        api_key: str | None = None,
        model_id: str = DEFAULT_ENRICHER_MODEL,
        endpoint_url: str | None = None,
        timeout_seconds: float = 45.0,
        max_retries: int = 3,
        max_tokens: int = ENRICHER_MAX_TOKENS,
        effort: str | None = "medium",
        transport: httpx.AsyncBaseTransport | None = None,
        sleep_fn: Callable[[float], Awaitable[None]] = asyncio.sleep,
        rng: random.Random | None = None,
    ) -> None:
        self._api_key = api_key if api_key is not None else os.getenv("ANTHROPIC_API_KEY")
        self.model_id = model_id
        self._endpoint_url = endpoint_url or anthropic_messages_url()
        self._timeout_seconds = timeout_seconds
        self._max_retries = max_retries
        self._max_tokens = max_tokens
        self._effort = effort
        self._transport = transport
        self._sleep_fn = sleep_fn
        self._rng = rng or random.Random()
        self._schema = _build_enrichment_wire_schema()

    def build_request_payload(
        self,
        blueprint: CreatureBlueprint,
        *,
        extra_abilities: list[AbilityDAG] | None = None,
    ) -> dict[str, Any]:
        """Build zero-photo Anthropic Messages API payload with ephemeral prompt cache."""
        all_abilities = list(blueprint.abilities)
        seen_ids = {a.ability_id for a in all_abilities}
        for abl in extra_abilities or []:
            if abl.ability_id not in seen_ids:
                all_abilities.append(abl)
                seen_ids.add(abl.ability_id)

        ability_summaries = [
            {
                "ability_id": a.ability_id,
                "slot": a.slot,
                "display_name": a.display_name,
                "channel_tags": list(a.channel_tags),
                "targeting_mode": a.envelope.targeting.mode,
                "range_mm": a.envelope.targeting.range_mm,
                "windup_ticks": a.envelope.timing_ticks.windup,
                "bypass_channels": list(a.envelope.bypass_channels),
                "visual_cue": a.envelope.telegraph.visual_cue,
                "audio_cue": a.envelope.telegraph.audio_cue,
                "primitives": [n.primitive for n in a.dag.nodes],
                "surface_tags": [n.surface_tag for n in a.dag.nodes if n.surface_tag],
                "trigger_conditions": [n.trigger_condition for n in a.dag.nodes if n.trigger_condition],
            }
            for a in all_abilities
        ]

        blueprint_context = {
            "species_id": blueprint.species_id,
            "display_name": blueprint.display_name,
            "taxonomy": blueprint.taxonomy.model_dump(mode="json"),
            "morphology": blueprint.morphology.model_dump(mode="json"),
            "shader_uniforms": blueprint.shader_uniforms.model_dump(mode="json"),
            "personal_identity": blueprint.personal_identity.model_dump(mode="json"),
            "passive_id": blueprint.combat_budget.passive_id,
            "stats_profile_hint": blueprint.combat_budget.stats.model_dump(mode="json"),
            "origin_swatch_card": blueprint.origin_swatch_card.model_dump(mode="json"),
            "abilities_to_describe": ability_summaries,
        }

        user_prompt = (
            "Generate the strictly valid SpeciesEnrichment JSON (including `object_to_anatomy_mapping` "
            "and exactly one `ability_flavor_entries` item for every `ability_id` in `abilities_to_describe`) "
            "for this compiled Scanmon species blueprint:\n\n"
            + json.dumps(blueprint_context, indent=2, sort_keys=True)
        )

        output_config: dict[str, Any] = {
            "format": {
                "type": "json_schema",
                "schema": self._schema,
            }
        }
        if self._effort:
            output_config["effort"] = self._effort

        return {
            "model": self.model_id,
            "max_tokens": self._max_tokens,
            "system": [
                {
                    "type": "text",
                    "text": ENRICHER_SYSTEM_PROMPT,
                    "cache_control": {"type": "ephemeral"},
                }
            ],
            "messages": [
                {
                    "role": "user",
                    "content": [{"type": "text", "text": user_prompt}],
                }
            ],
            "output_config": output_config,
        }

    async def enrich_species(
        self,
        blueprint: CreatureBlueprint,
        *,
        extra_abilities: list[AbilityDAG] | None = None,
    ) -> SpeciesEnrichmentResult:
        if not self._api_key:
            raise ProviderAuthError(
                "ANTHROPIC_API_KEY is not set in environment; configure .env before calling AnthropicSpeciesEnricher"
            )

        # Immutable snapshot check: enrichment MUST NEVER mutate blueprint math/fields
        fp_before = _blueprint_fingerprint(blueprint)
        payload = self.build_request_payload(blueprint, extra_abilities=extra_abilities)

        body_json, req_id, latency_ms = await _post_anthropic_messages(
            api_key=self._api_key,
            endpoint_url=self._endpoint_url,
            payload=payload,
            timeout_seconds=self._timeout_seconds,
            max_retries=self._max_retries,
            transport=self._transport,
            sleep_fn=self._sleep_fn,
            rng=self._rng,
        )

        json_text = complete_text_or_raise(body_json, label="Enricher")
        try:
            raw = json.loads(json_text)
        except ValueError as exc:
            raise ProviderSchemaError(f"Enricher response is not valid JSON: {exc}") from exc

        if not isinstance(raw, dict):
            raise ProviderSchemaError("Enricher response root must be a JSON object")

        # Hydrate wire array `ability_flavor_entries` -> strict dict `ability_flavor`
        if "ability_flavor" in raw and isinstance(raw["ability_flavor"], dict):
            ability_flavor = {str(k): str(v).strip() for k, v in raw["ability_flavor"].items()}
        else:
            entries = raw.get("ability_flavor_entries") or []
            ability_flavor = {
                str(item["ability_id"]).strip(): str(item["description"]).strip()
                for item in entries
                if isinstance(item, dict) and "ability_id" in item and "description" in item
            }

        enrichment_dict = {
            "schema_version": "scanmon.species_enrichment.v1",
            "species_id": blueprint.species_id,
            "tagline": str(raw.get("tagline", "")).strip(),
            "field_notes": str(raw.get("field_notes", "")).strip(),
            "silhouette_design_cues": [str(x).strip() for x in (raw.get("silhouette_design_cues") or [])],
            "counterplay_tips": [str(x).strip() for x in (raw.get("counterplay_tips") or [])],
            "ability_flavor": ability_flavor,
            "object_to_anatomy_mapping": raw.get("object_to_anatomy_mapping") or {},
            "model_id": self.model_id,
            "prompt_version": ENRICHER_PROMPT_VERSION,
        }

        try:
            enrichment = SpeciesEnrichment.model_validate(enrichment_dict)
            validate_enrichment_for_blueprint(
                enrichment, blueprint, extra_abilities=extra_abilities
            )
        except ProviderSchemaError:
            raise
        except Exception as exc:
            raise ProviderSchemaError(
                f"Enricher output failed SpeciesEnrichment validation: {exc}"
            ) from exc

        if _blueprint_fingerprint(blueprint) != fp_before:
            raise ProviderSchemaError("Enrichment invariant violated: CreatureBlueprint was mutated")

        usage = body_json.get("usage", {}) or {}
        in_tok = usage_count(usage, "input_tokens")
        out_tok = usage_count(usage, "output_tokens")
        cache_read = usage_count(usage, "cache_read_input_tokens")
        cache_write = usage_count(usage, "cache_creation_input_tokens")
        cost_micro = compute_anthropic_cost_micro_usd(
            input_tokens=in_tok,
            output_tokens=out_tok,
            cache_read_tokens=cache_read,
            cache_creation_tokens=cache_write,
            model_id=self.model_id,
        )
        meta = ProviderMeta(
            provider_name=self.provider_name,
            model_id=self.model_id,
            is_mock=False,
            input_tokens=in_tok,
            output_tokens=out_tok,
            cache_read_tokens=cache_read,
            cache_creation_tokens=cache_write,
            cost_micro_usd=cost_micro,
            latency_ms=latency_ms,
            request_id=req_id,
        )
        return SpeciesEnrichmentResult(enrichment=enrichment, meta=meta)
