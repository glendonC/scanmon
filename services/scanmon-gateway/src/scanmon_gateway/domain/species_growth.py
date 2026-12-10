"""Compounding Species Scalable Compounding Species Growth Engine ("Discover Once, Synthesize Once, Play Forever").

Implements:
  1. Dual-Space Global Species Registry Matching:
       - Space A (Semantic + Structural Object Archetype): material/color-stripped canonical
         `object_archetype_key` + weighted token/synonym/character-trigram embedding vector
         + structural topology vector (prevents wooden guitar vs. wooden skateboard collision
         while unifying ceramic/terracotta/steel travel mugs onto `coffee_mug`).
       - Space B (7-Axis Physical Regime + Ashby Material Family): Empirical Bayes shrunk axes
         + dominant material comparison.
  2. Exact 3-Branch Routing Contract (`route_and_compile_species`):
       - Branch 1: `CORE_SPECIES_MATCH` (Same Archetype + Same Material) -> $0 cache hit
       - Branch 2: `MATERIAL_FORM_VARIANT` (Same Archetype + Different Material) -> $0 deterministic
                   variant (e.g. `Steel-Kilnmug` / `species_kilnmug_metal_alloy`)
       - Branch 3: `FIRST_DISCOVERY_GENESIS` (Unseen Archetype) -> 1x Claude Opus 5.5 Genesis
                   + deterministic 1000-pt/4-Law validation + headless Blender 5.2 Rigid
                   Object-DNA Shell synthesis + 6-Gate QA + permanent SQLite publication.
  3. Deterministic Tier A 1000-pt Budget & 4-Law Counterplay Repair Engine guaranteeing
     every LLM-synthesized or material-variant species passes `ability_validator.py` with
     `stats_pts == 350`, `passive_pts == 150`, `475 <= abilities_pts <= 500`, `975 <= total_pts <= 1000`,
     zero cyclic DAGs, and 4/4 Counterplay Laws APPROVED.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import math
import re
import subprocess
import tempfile
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Literal

from pydantic import Field, model_validator

from scanmon_gateway.config import REPO_ROOT
from scanmon_gateway.domain.ability_validator import (
    DEFENSIVE_NEGATION_PRIMITIVES,
    HEAVY_DISPLACEMENT_MM,
    HEAVY_MAGNITUDE_MILLI,
    HEAVY_TOTAL_MAGNITUDE_MILLI,
    MAX_SINGLE_CC_TICKS,
    MIN_HEAVY_TELEGRAPH_TICKS,
    MIN_HEAVY_WINDUP_TICKS,
    MIN_IMMUNITY_DOWNTIME_GAP_TICKS,
    MIN_PUNISH_RECOVERY_TICKS,
    POST_CC_IMMUNITY_TICKS,
    PUNISH_WINDOW_PRIMITIVES,
    VALID_TRIGGER_CONDITIONS,
    audit_and_attach,
    compute_ability_cost_pts,
    validate_ability_dag,
)
from scanmon_gateway.domain.compiler import (
    CANONICAL_SPECIES,
    TAXONOMIC_ORDERS,
    _compile_personal_identity,
    _derive_cosmetic_rarity_tier,
    _estimate_coarse_order,
    _sanitize_origin_label,
    apply_zero_sum_micro_drift,
    compile_default_audio_timbre,
    compile_default_vfx_recipe,
    compile_shader_uniforms,
    resolve_m1_playable_rig,
    shrink_physical_axes,
)
from scanmon_gateway.domain.models import (
    ALL_PHYSICAL_CHANNELS,
    AXIS_NAMES,
    AbilityBudgetAudit,
    AbilityDAG,
    AbilityEnvelope,
    AbilityGraph,
    AbilityNode,
    AbilitySlot,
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
    M1PlayableRig,
    MatchZone,
    MaterialFamily,
    ModularParts,
    ObjectToAnatomyMapping,
    OriginSwatchCard,
    PhysicalChannel,
    PhysicalIR,
    RarityTier,
    RigArchetype,
    ShellHashes,
    StrictModel,
    SurfaceTag,
    TopologyTag,
)
from scanmon_gateway.domain.taxonomy import (
    apply_evolution_stage_to_blueprint,
    classify_intrinsic_object_rarity,
    scale_base_stats_for_tier,
)
from scanmon_gateway.providers.base import ProviderMeta
from scanmon_gateway.providers.opus_genesis import (
    GenesisAbilityDraft,
    OpusGenesisProposal,
    OpusGenesisProvider,
    ParametricShellSpec,
    SpeciesLore,
)
from scanmon_gateway.storage.growth_repo import (
    GlobalDiscoveryRecord,
    GrowthRepository,
    SpeciesTemplateRecord,
    make_dual_key,
)
from scanmon_gateway.storage.uuidv7 import generate_uuidv7, utc_now_iso

SPACE_A_MATCH_THRESHOLD = 0.72
BLENDER_BINARY = Path("/opt/homebrew/bin/blender")
SHELL_SYNTH_SCRIPT = REPO_ROOT / "tools" / "creature-lab" / "scripts" / "synthesize_object_shell.py"
DEFAULT_SHELLS_OUT_DIR = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "shells"

RouteBranch = Literal[
    "CORE_SPECIES_MATCH",
    "MATERIAL_FORM_VARIANT",
    "FIRST_DISCOVERY_GENESIS",
]

OriginBranch = Literal[
    "CANONICAL_SEED",
    "MATERIAL_FORM_VARIANT",
    "FIRST_DISCOVERY_GENESIS",
]


# ---------------------------------------------------------------------------
# Strict Pydantic Models Matching schemas/species_template.v1.json
# ---------------------------------------------------------------------------


class ShellAssetsMetadata(StrictModel):
    torso_shell_id: str | None = None
    torso_shell_sha256: str | None = Field(default=None, pattern=r"^[0-9a-f]{64}$")
    torso_shell_relpath: str | None = None
    crest_shell_id: str | None = None
    crest_shell_sha256: str | None = Field(default=None, pattern=r"^[0-9a-f]{64}$")
    crest_shell_relpath: str | None = None
    qa_passed: bool = False


class SpeciesProvenance(StrictModel):
    origin_branch: OriginBranch
    is_canonical: bool
    parent_species_id: str | None = None
    first_discoverer_player_id: str = Field(min_length=2, max_length=80)
    discovered_utc: str = Field(min_length=10, max_length=40)
    discovery_count: int = Field(ge=0)
    genesis_model_id: str | None = None
    genesis_cost_micro_usd: int = Field(ge=0)


class SpeciesTemplateV1(StrictModel):
    """Full persistent species template validating 1:1 against schemas/species_template.v1.json."""

    schema_version: Literal["scanmon.species_template.v1"] = "scanmon.species_template.v1"
    species_id: str = Field(pattern=r"^species_[a-z0-9_]{2,64}$")
    display_name: str = Field(min_length=2, max_length=48)
    object_archetype_key: str = Field(pattern=r"^[a-z0-9_]{2,48}$")
    semantic_tokens: list[str] = Field(min_length=1, max_length=24)
    topology_signature: list[TopologyTag] = Field(min_length=1, max_length=6)
    dominant_material: MaterialFamily
    rig_archetype: RigArchetype
    chassis_form: ChassisForm
    taxonomic_order: str = Field(pattern=r"^order_[a-z0-9_]{2,56}$")
    centroid_axes: dict[str, float]
    base_stats: CombatStats
    passive_id: str = Field(pattern=r"^passive_[a-z0-9_]{3,60}$")
    rarity_tier: RarityTier = "uncommon"
    rarity_passive_id: str | None = None
    evolution_stage_names: list[str] | None = None
    base_height_m: float = Field(ge=0.4, le=2.4)
    modular_parts: ModularParts
    abilities_primary: list[AbilityDAG] = Field(min_length=4, max_length=4)
    core_2_sidegrade: AbilityDAG
    contour_kind: str = Field(min_length=2, max_length=64)
    object_to_anatomy_mapping: ObjectToAnatomyMapping
    parametric_shell_spec: ParametricShellSpec | None = None
    lore: SpeciesLore
    counterplay_tips: list[str] = Field(min_length=2, max_length=2)
    shell_assets: ShellAssetsMetadata
    audio_timbre: AudioTimbre | None = None
    provenance: SpeciesProvenance

    @model_validator(mode="after")
    def validate_invariants(self) -> "SpeciesTemplateV1":
        if set(self.centroid_axes.keys()) != set(AXIS_NAMES):
            raise ValueError(f"centroid_axes must contain exact 7 physical axes, got {sorted(self.centroid_axes)}")
        for k, v in self.centroid_axes.items():
            if not (0.0 <= v <= 1.0):
                raise ValueError(f"centroid_axes[{k}] out of [0, 1]: {v}")
        slots = [a.slot for a in self.abilities_primary]
        if slots != ["basic", "core_1", "core_2", "signature"]:
            raise ValueError(f"abilities_primary must be ordered [basic, core_1, core_2, signature], got {slots}")
        ability_sum = sum(a.budget_audit.computed_cost_pts for a in self.abilities_primary)
        if not (475 <= ability_sum <= 500):
            raise ValueError(f"abilities_primary total cost {ability_sum} not in [475, 500]")
        for a in [*self.abilities_primary, self.core_2_sidegrade]:
            if a.budget_audit.status != "APPROVED":
                raise ValueError(f"Ability {a.ability_id} is not APPROVED: {a.budget_audit.violations}")
        if self.core_2_sidegrade.slot != "core_2":
            raise ValueError(f"core_2_sidegrade must have slot='core_2', got {self.core_2_sidegrade.slot}")
        if self.core_2_sidegrade.budget_audit.computed_cost_pts != self.abilities_primary[2].budget_audit.computed_cost_pts:
            raise ValueError("core_2_sidegrade must match core_2 computed_cost_pts (0% P2W delta)")
        return self


# ---------------------------------------------------------------------------
# Space A: Semantic & Structural Object Archetype Normalization + Vectorization
# ---------------------------------------------------------------------------

# Pure material, color, finish, and generic modifiers stripped before deriving object archetype
_MATERIAL_COLOR_STOPWORDS: frozenset[str] = frozenset(
    {
        # Materials & substrates
        "ceramic", "terracotta", "stoneware", "porcelain", "earthenware", "clay", "pottery",
        "stainless", "steel", "metal", "metallic", "aluminum", "aluminium", "brass", "copper",
        "bronze", "iron", "cast", "chrome", "titanium", "silver", "gold", "golden", "pewter",
        "tin", "nickel", "alloy", "glass", "crystal", "crystalline", "quartz", "acrylic",
        "plastic", "polymer", "polycarbonate", "nylon", "abs", "resin", "vinyl", "rubber",
        "silicone", "foam", "latex", "wood", "wooden", "maple", "oak", "walnut", "pine",
        "birch", "bamboo", "cork", "spruce", "mahogany", "plywood", "laminated", "cotton",
        "wool", "fabric", "cloth", "textile", "linen", "velvet", "felt", "fleece", "leather",
        "suede", "canvas", "mesh", "knit", "knitted", "woven", "quilted", "padded", "stuffed",
        "stone", "granite", "marble", "concrete", "cement", "slate", "basalt", "limestone",
        "composite", "carbon", "fiber", "fiberglass", "synthetic",
        # Colors & finishes
        "red", "crimson", "scarlet", "maroon", "burgundy", "rust", "blue", "cobalt", "navy",
        "azure", "cyan", "teal", "turquoise", "indigo", "green", "emerald", "forest", "olive",
        "sage", "mint", "yellow", "amber", "ochre", "mustard", "orange", "coral", "peach",
        "brown", "tan", "beige", "taupe", "cream", "ivory", "white", "black", "charcoal",
        "ebony", "gray", "grey", "purple", "violet", "lavender", "pink", "magenta", "rose",
        "multicolor", "colorful", "two", "tone", "dark", "light", "bright", "deep", "pale",
        "warm", "cool", "pastel", "neon", "matte", "glossy", "shiny", "satin", "brushed",
        "polished", "glazed", "unglazed", "painted", "lacquered", "anodized", "frosted",
        "clear", "transparent", "translucent", "opaque", "speckled", "striped", "ribbed",
        "textured", "pebbled", "patina", "oxidized", "weathered", "worn", "scuffed",
        # Generic size / era / filler descriptors
        "vintage", "retro", "classic", "antique", "old", "modern", "new", "sleek", "simple",
        "basic", "standard", "everyday", "generic", "ordinary", "single", "small", "mini",
        "compact", "medium", "large", "tall", "short", "wide", "narrow", "thick", "thin",
        "heavy", "lightweight", "portable", "handheld", "tabletop", "desktop", "indoor",
        "outdoor", "insulated", "thermal", "vacuum", "double", "walled", "wall", "sealed",
        "with", "and", "or", "of", "for", "a", "an", "the", "on", "in", "by", "from", "to",
        "style", "styled", "type", "shaped", "round", "cylindrical", "rectangular", "square",
        "curved", "flat", "hollow", "solid", "smooth", "rough", "soft", "hard", "rigid",
        "flexible", "elastic", "heavyweight", "manual", "analog", "mechanical", "electric",
        "powered", "rechargeable", "cordless", "wireless", "wired", "adjustable", "articulated",
        "hinged", "folding", "collapsible", "reusable", "disposable", "industrial", "artisan",
        "handcrafted", "handmade", "decorative", "ornamental", "utilitarian", "functional",
        "athletic", "sport", "sports", "casual", "formal", "personal", "office", "home",
        "kitchen", "commuter", "camping", "study", "reading", "library", "architect", "banker",
        "bankers", "task", "work", "craft", "studio", "professional", "pro",
        # Sub-part fillers that appear as "with handle / lid / strap / sole"
        "handle", "lid", "cap", "rim", "base", "body", "top", "bottom", "side", "front",
        "back", "strap", "band", "cord", "cable", "plug", "switch", "button", "dial", "knob",
        "lens", "shade", "hood", "neck", "arm", "stand", "frame", "sole", "laces", "toe",
        "heel", "collar", "tongue", "cuff", "ring", "hook", "loop", "clip", "clasp", "zipper",
        "object", "item", "device", "tool", "piece", "unit", "accessory", "gear", "container",
    }
)

# Canonical Object Archetype synonym clusters:
# Each entry maps canonical `object_archetype_key` -> (trigger keywords / phrases, expanded semantic tokens)
CANONICAL_ARCHETYPE_CLUSTERS: dict[str, tuple[tuple[str, ...], tuple[str, ...]]] = {
    "coffee_mug": (
        (
            "coffee mug", "travel mug", "tea mug", "mug", "mugs", "teacup", "tea cup",
            "coffee cup", "cup", "cups", "tumbler", "stein", "tankard", "drinking vessel",
            "beverage vessel", "beverage mug", "espresso cup",
        ),
        ("coffee", "mug", "cup", "teacup", "tumbler", "vessel", "drinkware", "beverage", "stein"),
    ),
    "tension_spring": (
        (
            "tension spring", "coil spring", "compression spring", "helical spring",
            "spring", "springs", "helical coil", "coil", "coils", "slinky", "shock spring",
        ),
        ("tension", "spring", "coil", "helix", "helical", "spiral", "wire", "recoil"),
    ),
    "glass_prism": (
        (
            "glass prism", "optical prism", "crystal prism", "prism", "prisms",
            "faceted crystal", "crystal pyramid", "glass polyhedron", "faceted paperweight",
        ),
        ("prism", "crystal", "facet", "faceted", "polyhedron", "optical", "refract", "pyramid"),
    ),
    "hand_bell": (
        (
            "hand bell", "handbell", "desk bell", "service bell", "chime bell",
            "dinner bell", "cowbell", "bell", "bells", "chime", "gong",
        ),
        ("bell", "handbell", "chime", "clapper", "dome", "gong", "ring", "resonator"),
    ),
    "plush_cushion": (
        (
            "plush cushion", "throw pillow", "cushion", "cushions", "pillow", "pillows",
            "bolster", "plush", "plushie", "beanbag", "seat pad", "pouf",
        ),
        ("plush", "cushion", "pillow", "bolster", "soft", "tuft", "pad", "quilt"),
    ),
    "stone_block": (
        (
            "stone block", "cinder block", "concrete block", "granite block", "cobblestone",
            "paver", "paving stone", "brick", "bricks", "stone slab", "monolith", "block", "slab",
        ),
        ("stone", "block", "brick", "cobblestone", "slab", "paver", "monolith", "masonry"),
    ),
    "film_camera": (
        (
            "film camera", "35mm camera", "rangefinder camera", "slr camera", "dslr camera",
            "camera", "cameras", "rangefinder", "slr", "dslr", "polaroid", "camcorder",
            "instant camera", "twin lens reflex",
        ),
        ("camera", "film", "rangefinder", "shutter", "aperture", "viewfinder", "slr", "35mm", "optic"),
    ),
    "running_sneaker": (
        (
            "running sneaker", "running shoe", "athletic shoe", "tennis shoe", "sneaker",
            "sneakers", "trainer", "trainers", "jogging shoe", "shoe", "shoes", "cleat",
            "boot", "boots", "loafer", "footwear",
        ),
        ("sneaker", "shoe", "runner", "running", "trainer", "footwear", "midsole", "tread", "outsole"),
    ),
    "desk_lamp": (
        (
            "desk lamp", "table lamp", "banker lamp", "bankers lamp", "architect lamp",
            "reading lamp", "task lamp", "gooseneck lamp", "lamp", "lamps", "lantern", "sconce",
        ),
        ("lamp", "desk", "banker", "architect", "luminaire", "fixture", "illumination", "lantern"),
    ),
    "acoustic_guitar": (
        (
            "acoustic guitar", "classical guitar", "electric guitar", "guitar", "guitars",
            "ukulele", "banjo", "mandolin", "lute",
        ),
        ("guitar", "acoustic", "stringed", "soundbox", "fretboard", "chord", "instrument", "strum"),
    ),
    "skateboard": (
        (
            "skateboard", "skateboards", "longboard", "cruiser board", "skate deck", "penny board",
        ),
        ("skateboard", "deck", "longboard", "kicktail", "trucks", "wheels", "board", "cruiser"),
    ),
    "headphones": (
        (
            "headphones", "headphone", "headset", "earphones", "over-ear headphones", "earbuds",
        ),
        ("headphones", "earcup", "headband", "audio", "headset", "earphone", "acoustic"),
    ),
    "hardcover_book": (
        (
            "hardcover book", "book", "books", "notebook", "journal", "tome", "novel",
            "textbook", "diary", "volume", "encyclopedia",
        ),
        ("book", "hardcover", "tome", "pages", "spine", "journal", "notebook", "volume"),
    ),
    "umbrella": (
        ("umbrella", "umbrellas", "parasol", "sunshade"),
        ("umbrella", "canopy", "parasol", "ribs", "ferrule", "rain"),
    ),
    "water_bottle": (
        ("water bottle", "thermos", "flask", "canteen", "bottle", "bottles", "carafe"),
        ("bottle", "flask", "thermos", "canteen", "hydration", "carafe"),
    ),
    "teapot_kettle": (
        ("teapot", "tea pot", "kettle", "tea kettle", "pitcher", "watering can"),
        ("teapot", "kettle", "spout", "pitcher", "brew", "pour"),
    ),
    "wristwatch": (
        ("wristwatch", "watch", "watches", "chronograph", "timepiece", "pocket watch"),
        ("watch", "wristwatch", "timepiece", "chronograph", "bezel", "horology"),
    ),
    "alarm_clock": (
        ("alarm clock", "desk clock", "clock", "clocks", "timer", "metronome"),
        ("clock", "alarm", "timepiece", "pendulum", "chime", "chronometer"),
    ),
}

# Build reverse lookup index sorted by descending phrase length so multi-word matches win cleanly
_PHRASE_TO_ARCHETYPE: list[tuple[str, str]] = sorted(
    (
        (phrase.lower(), key)
        for key, (phrases, _tokens) in CANONICAL_ARCHETYPE_CLUSTERS.items()
        for phrase in phrases
    ),
    key=lambda item: (-len(item[0]), item[0]),
)


def _singularize_token(word: str) -> str:
    if len(word) <= 3:
        return word
    if word.endswith("ies") and len(word) > 4:
        return word[:-3] + "y"
    if word.endswith("es") and word[-3] in {"s", "x", "z", "h"}:
        return word[:-2]
    if word.endswith("s") and not word.endswith("ss") and not word.endswith("us"):
        return word[:-1]
    return word


# A label often ends in a description ("ball with white curved seam lines"): the kind of object
# is named before these words, so the key is taken from what comes before them.
_LABEL_QUALIFIER_SPLIT = re.compile(r"\b(?:with|featuring|having|containing|showing|that|which)\b")
# Words about shape, size and style say nothing about what kind of object it is.
_SHAPE_SIZE_WORDS: frozenset[str] = frozenset(
    {
        "spherical", "round", "rounded", "cylindrical", "rectangular", "square", "oval", "flat",
        "curved", "small", "large", "tall", "short", "long", "thin", "thick", "mini", "big",
        "style", "styled", "shaped", "sized", "type", "like", "generic", "simple", "plain",
        "standard", "classic", "modern", "vintage", "old", "new",
    }
)  # fmt: skip


def _head_noun_tokens(raw_category: str) -> list[str]:
    """The functional words of the part of a label that names the object itself."""
    head = raw_category.lower().split(",")[0]
    head = _LABEL_QUALIFIER_SPLIT.split(head, maxsplit=1)[0]
    head = re.sub(r"[\s\-]+", " ", re.sub(r"[^a-z0-9\s\-]", " ", head)).strip()
    out: list[str] = []
    for tok in head.split():
        sing = _singularize_token(tok)
        if len(tok) < 2 or tok in _MATERIAL_COLOR_STOPWORDS or sing in _MATERIAL_COLOR_STOPWORDS:
            continue
        if tok in _SHAPE_SIZE_WORDS or sing in _SHAPE_SIZE_WORDS:
            continue
        if sing not in out:
            out.append(sing)
    return out


def normalize_object_archetype(raw_category: str) -> tuple[str, list[str]]:
    """Normalize `observed.object_category_generic` into `(object_archetype_key, semantic_tokens)`.

    Strips materials, colors, finishes, and generic modifiers so variations of the same
    object unify cleanly while distinct objects of the same material (e.g. wooden acoustic
    guitar vs. wooden maple skateboard) stay completely orthogonal.
    """
    lowered = re.sub(r"[^a-z0-9\s\-]", " ", raw_category.lower())
    lowered_space = re.sub(r"[\s\-]+", " ", lowered).strip()
    raw_tokens = [t for t in lowered_space.split() if len(t) >= 2]

    # 1. Exact phrase/keyword match against canonical archetype clusters (longest phrase first)
    matched_key: str | None = None
    padded = f" {lowered_space} "
    for phrase, key in _PHRASE_TO_ARCHETYPE:
        if f" {phrase} " in padded:
            matched_key = key
            break

    # Extract stripped functional tokens (preserving distinguishing nouns)
    core_tokens: list[str] = []
    for tok in raw_tokens:
        if tok in _MATERIAL_COLOR_STOPWORDS:
            continue
        sing = _singularize_token(tok)
        if sing in _MATERIAL_COLOR_STOPWORDS:
            continue
        if sing not in core_tokens:
            core_tokens.append(sing)

    if matched_key is not None:
        expanded = list(CANONICAL_ARCHETYPE_CLUSTERS[matched_key][1])
        merged_tokens = list(dict.fromkeys(expanded + core_tokens))[:20]
        return matched_key, merged_tokens

    # 2. Open-world fallback for arbitrary unseen objects (e.g. "brass telescope", "cast iron skillet")
    if not core_tokens:
        fallback = [_singularize_token(t) for t in raw_tokens if len(t) >= 2][-2:] or ["curio"]
        core_tokens = list(dict.fromkeys(fallback))

    # Head noun is rightmost functional token in English noun phrases ("french press", "sewing machine"),
    # read from the part of the label that names the object, not from a trailing description.
    head_tokens = _head_noun_tokens(raw_category) or core_tokens
    key_parts = head_tokens[-2:] if len(head_tokens) >= 2 else head_tokens
    archetype_key = "_".join(key_parts)[:48].strip("_")
    archetype_key = re.sub(r"[^a-z0-9_]", "_", archetype_key)
    if len(archetype_key) < 2:
        archetype_key = "curio_object"

    return archetype_key, list(dict.fromkeys([archetype_key] + core_tokens))[:20]


def _char_trigrams(token: str) -> list[str]:
    padded = f"^{token}$"
    if len(padded) < 3:
        return []
    return [padded[i : i + 3] for i in range(len(padded) - 2)]


def build_semantic_vector(
    object_archetype_key: str,
    semantic_tokens: list[str],
) -> dict[str, float]:
    """Build deterministic L2-normalized sparse embedding over archetype root, tokens & char trigrams."""
    weights: dict[str, float] = {}

    def add(feat: str, w: float) -> None:
        weights[feat] = weights.get(feat, 0.0) + w

    add(f"arch:{object_archetype_key}", 3.5)
    for part in object_archetype_key.split("_"):
        if len(part) >= 2:
            add(f"head:{part}", 2.2)

    for idx, tok in enumerate(semantic_tokens[:18]):
        clean = re.sub(r"[^a-z0-9_]", "", tok.lower())
        if len(clean) < 2:
            continue
        tok_w = 2.0 if idx < 3 else 1.2
        add(f"tok:{clean}", tok_w)
        for tri in _char_trigrams(clean):
            add(f"tri:{tri}", 0.35)

    norm = math.sqrt(sum(v * v for v in weights.values()))
    if norm <= 1e-9:
        return {"arch:unknown": 1.0}
    return {k: round(v / norm, 6) for k, v in sorted(weights.items())}


def build_topology_vector(
    topology_tags: list[str] | list[tuple[str, float]],
) -> dict[str, float]:
    """Build deterministic L2-normalized sparse vector over observed structural topology tags."""
    raw: dict[str, float] = {}
    for item in topology_tags:
        if isinstance(item, tuple):
            tag, conf = item
            raw[str(tag)] = max(raw.get(str(tag), 0.0), float(conf))
        else:
            raw[str(item)] = max(raw.get(str(item), 0.0), 1.0)
    norm = math.sqrt(sum(v * v for v in raw.values()))
    if norm <= 1e-9:
        return {}
    return {k: round(v / norm, 6) for k, v in sorted(raw.items())}


def sparse_cosine_similarity(vec_a: dict[str, float], vec_b: dict[str, float]) -> float:
    """Exact cosine similarity between two L2-normalized sparse feature dictionaries."""
    if not vec_a or not vec_b:
        return 0.0
    if len(vec_a) > len(vec_b):
        vec_a, vec_b = vec_b, vec_a
    dot = sum(val * vec_b[k] for k, val in vec_a.items() if k in vec_b)
    return round(max(0.0, min(1.0, dot)), 6)


def compute_space_a_similarity(
    *,
    query_key: str,
    query_sem_vec: dict[str, float],
    query_topo_vec: dict[str, float],
    candidate_key: str,
    candidate_sem_vec: dict[str, float],
    candidate_topo_vec: dict[str, float],
) -> tuple[float, float, float]:
    """Compute Space A similarity `(combined_sim, semantic_sim, topology_sim)`.

    Exact canonical archetype keys short-circuit to `1.0`.
    When `semantic_sim < 0.45`, topology overlap cannot inflate unrelated objects across the
    match threshold (preventing e.g. wooden guitar and wooden skateboard from colliding).
    """
    sem_sim = sparse_cosine_similarity(query_sem_vec, candidate_sem_vec)
    topo_sim = sparse_cosine_similarity(query_topo_vec, candidate_topo_vec)
    if query_key == candidate_key:
        return 1.0, max(sem_sim, 0.99), topo_sim
    if sem_sim < 0.45:
        combined = round(0.85 * sem_sim, 6)
    else:
        combined = round(0.82 * sem_sim + 0.18 * topo_sim, 6)
    return combined, sem_sim, topo_sim


def compute_space_b_axis_distance(
    axes_a: dict[str, float],
    axes_b: dict[str, float],
) -> float:
    """RMS distance across the 7 orthogonal physical axes in [0.0, 1.0]."""
    sq = sum((axes_a.get(ax, 0.5) - axes_b.get(ax, 0.5)) ** 2 for ax in AXIS_NAMES)
    return round(math.sqrt(sq / len(AXIS_NAMES)), 4)


# ---------------------------------------------------------------------------
# Canonical Launch Species Seed Bundles (Auto-Seeded into GrowthRepository)
# ---------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class SeedBundle:
    template: SpeciesTemplateV1
    semantic_vector: dict[str, float]


_CANONICAL_SEED_META: dict[str, dict[str, Any]] = {
    "species_kilnmug": {
        "object_archetype_key": "coffee_mug",
        "mapping": {
            "source_object_archetype": "ceramic coffee mug",
            "torso_shell": "Glazed stoneware cylinder carapace retaining kiln warmth inside its thick hollow walls.",
            "head_crest": "Flared ceramic lip rim crown echoing the mug's heat-tempered drinking brim.",
            "limbs_locomotion": "Sturdy terracotta hopping legs that clink softly against stone pavement.",
            "tail_appendage": "Curved C-loop ceramic ear handle acting as a jaunty spring counterbalance.",
            "material_contrast": "Warm kiln-speckled satin glaze contrasting with raw unglazed bisque foot rings.",
        },
        "lore": (
            "Brims with kiln-fired warmth and hops with cheerful ceramic clinks.",
            "Kilnmug stores thermal energy inside its thick glazed vessel torso, venting scald clouds whenever chilled water hits its hot rim.",
        ),
        "tips": [
            "Trigger Thermal Shock with cold Fluid bursts while Kilnmug's glaze is superheated.",
            "Respect its 24-tick Kiln Surge windup by stepping outside the glowing heat ring.",
        ],
    },
    "species_voltcoil": {
        "object_archetype_key": "tension_spring",
        "mapping": {
            "source_object_archetype": "coiled metal tension spring",
            "torso_shell": "Tightly wound tempered steel helix carapace storing elastic and inductive charge.",
            "head_crest": "Twin wound copper antenna prongs crackling softly before every arc lance.",
            "limbs_locomotion": "Spring-loaded quadruped limbs built for sudden coiled pounces.",
            "tail_appendage": "Live copper spark-prong tip that grounds static currents.",
            "material_contrast": "Brushed conductive spring steel coils paired with iridescent copper wind rings.",
        },
        "lore": (
            "Coils tight, hums sharp, and leaps like a live circuit breaker.",
            "Voltcoil converts mechanical spring compression into crackling inductive arcs, amplifying discharges across wet pavement.",
        ),
        "tips": [
            "Avoid standing in Wet puddles when Voltcoil charges Arc Lance or Galvanic Discharge.",
            "Exploit its Fluid bypass opening during Spring Bound dashes to break its momentum.",
        ],
    },
    "species_lumenfacet": {
        "object_archetype_key": "glass_prism",
        "mapping": {
            "source_object_archetype": "faceted glass optical prism",
            "torso_shell": "Beveled crystal polyhedron housing that splits ambient light into focused caustic beams.",
            "head_crest": "Three-point prismatic diadem aligned to refract high-energy optical pulses.",
            "limbs_locomotion": "Levitation-stabilized hovering construct with rhythmic refraction drift.",
            "tail_appendage": "Suspended optical lens pendulum tracking target focus.",
            "material_contrast": "Mirror-polished high-clarity crystal facets edged with chromatic iridescent chamfers.",
        },
        "lore": (
            "Hovers in crisp geometry, turning stray sunlight into razor caustics.",
            "Lumenfacet refracts incoming rays through its faceted crystal torso, laying reflective zones that intensify thermal glare.",
        ),
        "tips": [
            "Shatter its brittle crystal poise using Acoustic or heavy Kinetic strikes.",
            "Interrupt Refract Glide along its Acoustic bypass vulnerability.",
        ],
    },
    "species_chimebell": {
        "object_archetype_key": "hand_bell",
        "mapping": {
            "source_object_archetype": "resonant brass hand bell",
            "torso_shell": "Flared cast-brass acoustic dome carapace projecting deep harmonic overtones.",
            "head_crest": "Turned brass finial handle spire vibrating visibly with every chime.",
            "limbs_locomotion": "Rhythmic hopping bipedal legs keeping exact percussive tempo.",
            "tail_appendage": "Swinging internal brass clapper charm striking rhythmic cadence beats.",
            "material_contrast": "Burnished golden brass bell walls accented by antique verdigris lip bands.",
        },
        "lore": (
            "Rings clear across three city blocks before its echo even lands.",
            "Chimebell channels high-Q bronze resonance through its hollow dome, rattling brittle targets and surging over metallic streets.",
        ),
        "tips": [
            "Step clear during Cathedral Toll's 26-tick golden halo windup to avoid its sonic stun.",
            "Pressure Chimebell with Thermal channels during Cadence Hop's bypass window.",
        ],
    },
    "species_plushdamper": {
        "object_archetype_key": "plush_cushion",
        "mapping": {
            "source_object_archetype": "quilted fabric plush cushion",
            "torso_shell": "Tufted wool-and-cotton bolster shell that absorbs kinetic shockwaves effortlessly.",
            "head_crest": "Cozy cross-stitched fabric tuft bobbing with serene bounce.",
            "limbs_locomotion": "Cushioned quadruped paws engineered for low-impact tumbling rolls.",
            "tail_appendage": "Round knitted pom-pom bob fluffing outward after every rebound.",
            "material_contrast": "Soft matte woven wool fabric contrasted with glossy dark button stitches.",
        },
        "lore": (
            "Absorbs city chaos with a muffled thump and bounces straight back smiling.",
            "Plushdamper muffles acoustic and kinetic shock inside its quilted fibrous torso, sculpting low-friction cushion zones.",
        ),
        "tips": [
            "Apply Thermal pressure to counter Plushdamper's heavy kinetic damping.",
            "Watch for Tumble Roll's Thermal bypass window to punish reckless charges.",
        ],
    },
    "species_stonebulwark": {
        "object_archetype_key": "stone_block",
        "mapping": {
            "source_object_archetype": "hewn granite stone block",
            "torso_shell": "Chiseled monolithic masonry slab carapace providing massive inertial poise.",
            "head_crest": "Split-face keystone ridge crest withstanding heavy frontal impact.",
            "limbs_locomotion": "Heavy quadruped pillar legs that plant deep into concrete foundations.",
            "tail_appendage": "Carved cobblestone counterweight club anchoring seismic slams.",
            "material_contrast": "Coarse weathered mineral grain accented by mossy fissures and clean-chiseled bevels.",
        },
        "lore": (
            "Unmoved by traffic or tempest—every footstep feels like bedrock.",
            "Stonebulwark leverages sheer mineral inertia to anchor terrain, unleashing seismic shockwaves that shatter brittle defenses.",
        ),
        "tips": [
            "Kite its slow 48 speed rating and punish Seismic Anchor's 20-tick recovery window.",
            "Use Acoustic resonance to fracture its rigid mineral poise during Curb Charge.",
        ],
    },
}


def build_canonical_seed_bundles(*, discovered_utc: str | None = None) -> list[SeedBundle]:
    """Convert all 6 canonical launch species into strict SpeciesTemplateV1 seed bundles."""
    ts = discovered_utc or utc_now_iso()
    bundles: list[SeedBundle] = []
    for sid in sorted(CANONICAL_SPECIES.keys()):
        base = CANONICAL_SPECIES[sid]
        meta = _CANONICAL_SEED_META[sid]
        arch_key = str(meta["object_archetype_key"])
        sem_tokens = list(CANONICAL_ARCHETYPE_CLUSTERS[arch_key][1])
        st = base.base_stats
        tpl = SpeciesTemplateV1(
            species_id=base.species_id,
            display_name=base.display_name,
            object_archetype_key=arch_key,
            semantic_tokens=sem_tokens,
            topology_signature=sorted(base.preferred_topologies),
            dominant_material=base.dominant_material,
            rig_archetype=base.rig_archetype,
            chassis_form=base.chassis_form,
            taxonomic_order=base.taxonomic_order,
            centroid_axes=dict(base.centroid_axes),
            base_stats=CombatStats(
                coherence_max=st[0],
                poise_max=st[1],
                speed_rating=st[2],
                recovery_rating=st[3],
                capacity_rating=st[4],
            ),
            passive_id=base.passive_id,
            base_height_m=base.base_height_m,
            modular_parts=base.modular_parts.model_copy(),
            abilities_primary=list(base.abilities_primary),
            core_2_sidegrade=base.core_2_sidegrade.model_copy(),
            contour_kind=base.contour_kind,
            object_to_anatomy_mapping=ObjectToAnatomyMapping(**meta["mapping"]),
            parametric_shell_spec=None,
            lore=SpeciesLore(tagline=meta["lore"][0], field_notes=meta["lore"][1]),
            counterplay_tips=list(meta["tips"]),
            shell_assets=ShellAssetsMetadata(qa_passed=True),
            audio_timbre=compile_default_audio_timbre(
                species_id=base.species_id,
                dominant_material=base.dominant_material,
                axes=dict(base.centroid_axes),
                chassis_form=base.chassis_form,
            ),
            provenance=SpeciesProvenance(
                origin_branch="CANONICAL_SEED",
                is_canonical=True,
                parent_species_id=None,
                first_discoverer_player_id="system_canonical",
                discovered_utc=ts,
                discovery_count=1,
                genesis_model_id=None,
                genesis_cost_micro_usd=0,
            ),
        )
        sem_vec = build_semantic_vector(arch_key, sem_tokens)
        bundles.append(SeedBundle(template=tpl, semantic_vector=sem_vec))
    return bundles


# ---------------------------------------------------------------------------
# Deterministic Tier A 1000-pt Budget & 4-Law Counterplay Repair Engine
# ---------------------------------------------------------------------------


def normalize_stats_to_350(raw_stats: tuple[int, int, int, int, int]) -> CombatStats:
    """Deterministically clamp each stat to [35, 120] and rebalance strictly to sum == 350."""
    vals = [max(35, min(120, int(v))) for v in raw_stats]
    total = sum(vals)
    if total != 350:
        # Proportional scale first to preserve relative stat profile
        scaled = [max(35, min(120, int(round(v * 350.0 / max(1, total))))) for v in vals]
        vals = scaled

    # Exact deterministic remainder adjustment
    diff = 350 - sum(vals)
    idx = 0
    guard = 0
    while diff != 0 and guard < 1000:
        slot = idx % 5
        if diff > 0 and vals[slot] < 120:
            vals[slot] += 1
            diff -= 1
        elif diff < 0 and vals[slot] > 35:
            vals[slot] -= 1
            diff += 1
        idx += 1
        guard += 1

    return CombatStats(
        coherence_max=vals[0],
        poise_max=vals[1],
        speed_rating=vals[2],
        recovery_rating=vals[3],
        capacity_rating=vals[4],
    )


def _pick_counter_channel(used_channels: list[PhysicalChannel]) -> PhysicalChannel:
    for ch in ("Acoustic", "Thermal", "Fluid", "Electric", "Optical", "Kinetic"):
        if ch not in used_channels:
            return ch
    return "Kinetic"


def repair_single_ability(ability: AbilityDAG) -> AbilityDAG:
    """Deterministically enforce DAG acyclicity + ALL 4 Counterplay Laws on a single AbilityDAG."""
    # 1. Clean acyclic node structure (1..6 nodes, n1..nK, closed-enum triggers)
    nodes_raw = list(ability.dag.nodes)[:6]
    if not nodes_raw:
        nodes_raw = [
            AbilityNode(
                id="n1",
                parent_id=None,
                primitive="Impulse",
                channel=ability.channel_tags[0],
                magnitude_milli=3000,
                displacement_mm=1200,
                duration_ticks=8,
            )
        ]

    repaired_nodes: list[AbilityNode] = []
    seen_ids: set[str] = set()
    hard_cc_used = False
    for idx, n in enumerate(nodes_raw):
        nid = f"n{idx + 1}"
        pid = n.parent_id
        if idx == 0 or pid not in seen_ids:
            pid = None if idx == 0 else "n1"
        seen_ids.add(nid)

        trig = n.trigger_condition if n.trigger_condition in VALID_TRIGGER_CONDITIONS else None
        applies_cc = bool(n.applies_hard_cc)
        dur = max(0, min(600, int(n.duration_ticks)))

        # Law 4: max 1 hard CC node per ability, duration <= 90t
        if applies_cc:
            if hard_cc_used:
                applies_cc = False
            else:
                hard_cc_used = True
                dur = min(dur, MAX_SINGLE_CC_TICKS)

        repaired_nodes.append(
            AbilityNode(
                id=nid,
                parent_id=pid,
                primitive=n.primitive,
                channel=n.channel,
                magnitude_milli=max(0, min(10000, int(n.magnitude_milli))),
                displacement_mm=max(0, min(12000, int(n.displacement_mm))),
                duration_ticks=dur,
                applies_hard_cc=applies_cc,
                surface_tag=n.surface_tag,
                trigger_condition=trig,
            )
        )

    root_nodes = [n.id for n in repaired_nodes if n.parent_id is None]
    if not root_nodes:
        repaired_nodes[0] = repaired_nodes[0].model_copy(update={"parent_id": None})
        root_nodes = [repaired_nodes[0].id]

    timing = ability.envelope.timing_ticks.model_copy()
    telegraph = ability.envelope.telegraph.model_copy()
    bypass = list(dict.fromkeys(ability.envelope.bypass_channels))

    # 2. Law 1 - Reactability
    total_mag = sum(n.magnitude_milli for n in repaired_nodes)
    is_heavy = (
        total_mag >= HEAVY_TOTAL_MAGNITUDE_MILLI
        or any(n.magnitude_milli >= HEAVY_MAGNITUDE_MILLI for n in repaired_nodes)
        or any(n.applies_hard_cc for n in repaired_nodes)
        or any(n.displacement_mm > HEAVY_DISPLACEMENT_MM for n in repaired_nodes)
    )
    if is_heavy:
        if timing.windup < MIN_HEAVY_WINDUP_TICKS:
            timing = timing.model_copy(update={"windup": MIN_HEAVY_WINDUP_TICKS})
        if telegraph.min_telegraph_ticks < MIN_HEAVY_TELEGRAPH_TICKS:
            telegraph = telegraph.model_copy(update={"min_telegraph_ticks": MIN_HEAVY_TELEGRAPH_TICKS})

    # Sanity: telegraph <= windup
    if telegraph.min_telegraph_ticks > timing.windup:
        telegraph = telegraph.model_copy(update={"min_telegraph_ticks": timing.windup})

    # 3. Law 2 - Punish Window
    has_punish = any(n.primitive in PUNISH_WINDOW_PRIMITIVES for n in repaired_nodes)
    if has_punish and timing.recovery < MIN_PUNISH_RECOVERY_TICKS and not bypass:
        timing = timing.model_copy(update={"recovery": MIN_PUNISH_RECOVERY_TICKS})

    # 4. Law 3 - No Unconditional Immunity
    for idx, n in enumerate(repaired_nodes):
        if n.primitive in DEFENSIVE_NEGATION_PRIMITIVES:
            if not bypass:
                bypass.append(_pick_counter_channel(list(ability.channel_tags)))
            min_cd = n.duration_ticks + MIN_IMMUNITY_DOWNTIME_GAP_TICKS
            if min_cd > 900:
                new_dur = max(10, timing.cooldown - MIN_IMMUNITY_DOWNTIME_GAP_TICKS)
                repaired_nodes[idx] = n.model_copy(update={"duration_ticks": new_dur})
            elif timing.cooldown < min_cd:
                timing = timing.model_copy(update={"cooldown": min(900, min_cd)})
        if n.primitive == "DashMod":
            req_cd = max(timing.active + 10, n.duration_ticks + 10, 30)
            if timing.cooldown <= max(timing.active, n.duration_ticks):
                timing = timing.model_copy(update={"cooldown": min(900, req_cd)})
            if n.duration_ticks >= timing.cooldown:
                repaired_nodes[idx] = n.model_copy(update={"duration_ticks": max(4, timing.cooldown - 10)})

    # 5. Law 4 - Anti-Stunlock Cooldown
    for n in repaired_nodes:
        if n.applies_hard_cc:
            min_cd = n.duration_ticks + POST_CC_IMMUNITY_TICKS
            if timing.cooldown < min_cd:
                timing = timing.model_copy(update={"cooldown": min(900, min_cd)})

    rebuilt = ability.model_copy(
        update={
            "envelope": ability.envelope.model_copy(
                update={
                    "timing_ticks": timing,
                    "telegraph": telegraph,
                    "bypass_channels": bypass,
                }
            ),
            "dag": AbilityGraph(root_nodes=root_nodes, nodes=repaired_nodes),
        }
    )
    if rebuilt.vfx_recipe is None:
        rebuilt = rebuilt.model_copy(update={"vfx_recipe": compile_default_vfx_recipe(rebuilt)})
    return audit_and_attach(rebuilt)


def _nudge_ability_cost(ability: AbilityDAG, delta_sign: int) -> AbilityDAG | None:
    """Deterministically nudge one ability up (+1) or down (-1) in integer cost while preserving 4 Laws."""
    nodes = list(ability.dag.nodes)
    # Try nudging primary node magnitude_milli by +-100 (exact +-1 pt in compute_ability_cost_pts!)
    for idx in range(len(nodes)):
        n = nodes[idx]
        step = 100 * delta_sign
        new_mag = n.magnitude_milli + step
        if 800 <= new_mag <= 6200:
            candidate_nodes = list(nodes)
            candidate_nodes[idx] = n.model_copy(update={"magnitude_milli": new_mag})
            cand = repair_single_ability(
                ability.model_copy(
                    update={"dag": ability.dag.model_copy(update={"nodes": candidate_nodes})}
                )
            )
            if cand.budget_audit.status == "APPROVED":
                old_c = ability.budget_audit.computed_cost_pts
                new_c = cand.budget_audit.computed_cost_pts
                if (delta_sign > 0 and new_c > old_c) or (delta_sign < 0 and new_c < old_c):
                    return cand

    # Fallback: adjust range_mm or cooldown cleanly
    tgt = ability.envelope.targeting
    new_range = tgt.range_mm + (1000 * delta_sign)
    if 1000 <= new_range <= 16000:
        cand = repair_single_ability(
            ability.model_copy(
                update={
                    "envelope": ability.envelope.model_copy(
                        update={"targeting": tgt.model_copy(update={"range_mm": new_range})}
                    )
                }
            )
        )
        if cand.budget_audit.status == "APPROVED":
            old_c = ability.budget_audit.computed_cost_pts
            new_c = cand.budget_audit.computed_cost_pts
            if (delta_sign > 0 and new_c > old_c) or (delta_sign < 0 and new_c < old_c):
                return cand

    return None


def _build_zero_delta_sidegrade(core_2: AbilityDAG, *, species_slug: str) -> AbilityDAG:
    """Construct a legal 0-pt-delta horizontal sidegrade for `core_2`."""
    alt_id = re.sub(r"[^a-z0-9_]", "_", f"abl_{species_slug}_alt_shift")[:60].rstrip("_")
    if alt_id == core_2.ability_id:
        alt_id = (alt_id[:55] + "_var")[:60]

    # Shift secondary channel or bypass channel while preserving identical computed_cost_pts
    used = list(core_2.channel_tags)
    alt_bypass = list(core_2.envelope.bypass_channels)
    if alt_bypass:
        next_ch = _pick_counter_channel(alt_bypass + used)
        alt_bypass = [next_ch] + alt_bypass[1:]

    alt_nodes = list(core_2.dag.nodes)
    if len(alt_nodes) >= 2:
        sec = alt_nodes[1]
        new_sec_ch = _pick_counter_channel([sec.channel, used[0]])
        alt_nodes[1] = sec.model_copy(update={"channel": new_sec_ch})
        alt_tags = list(dict.fromkeys([used[0], new_sec_ch]))[:2]
    else:
        alt_tags = used

    sidegrade = repair_single_ability(
        core_2.model_copy(
            update={
                "ability_id": alt_id,
                "display_name": (core_2.display_name[:32] + " Shift")[:40],
                "channel_tags": alt_tags,
                "envelope": core_2.envelope.model_copy(
                    update={
                        "bypass_channels": alt_bypass,
                        "telegraph": core_2.envelope.telegraph.model_copy(
                            update={"visual_cue": (core_2.envelope.telegraph.visual_cue[:48] + "_alt")}
                        ),
                    }
                ),
                "dag": core_2.dag.model_copy(update={"nodes": alt_nodes}),
            }
        )
    )
    # Guarantee exact 0-pt cost parity
    if sidegrade.budget_audit.computed_cost_pts != core_2.budget_audit.computed_cost_pts:
        sidegrade = audit_and_attach(
            core_2.model_copy(
                update={
                    "ability_id": alt_id,
                    "display_name": (core_2.display_name[:32] + " Shift")[:40],
                    "envelope": core_2.envelope.model_copy(
                        update={"bypass_channels": alt_bypass}
                    ),
                }
            )
        )
    return sidegrade


def normalize_and_validate_ability_kit(
    abilities: list[AbilityDAG],
    *,
    species_slug: str,
    target_min: int = 475,
    target_max: int = 500,
) -> tuple[list[AbilityDAG], AbilityDAG]:
    """Repair 4 abilities against 4 Laws & converge summed cost strictly into [475, 500]."""
    slot_order: list[AbilitySlot] = ["basic", "core_1", "core_2", "signature"]
    by_slot: dict[str, AbilityDAG] = {}
    for idx, abl in enumerate(abilities[:4]):
        slot = abl.slot if abl.slot in slot_order and abl.slot not in by_slot else slot_order[idx]
        # Ensure unique legal ability_id matching ^abl_[a-z0-9_]{3,60}$
        raw_id = abl.ability_id
        if not raw_id.startswith("abl_"):
            raw_id = "abl_" + raw_id
        clean_id = re.sub(r"[^a-z0-9_]", "_", raw_id.lower())[:56].rstrip("_")
        if len(clean_id) < 7:
            clean_id = f"abl_{species_slug}_{slot}"[:56]
        if any(existing.ability_id == clean_id for existing in by_slot.values()):
            clean_id = f"{clean_id[:48]}_{slot}"[:56]
        by_slot[slot] = repair_single_ability(abl.model_copy(update={"ability_id": clean_id, "slot": slot}))

    ordered = [by_slot[s] for s in slot_order]

    # Converge sum into [target_min, target_max] (aiming cleanly inside [480, 496])
    guard = 0
    while guard < 400:
        total = sum(a.budget_audit.computed_cost_pts for a in ordered)
        if target_min <= total <= target_max:
            break
        delta_sign = 1 if total < target_min else -1
        slot_idx = (guard % 4)
        # Prefer nudging signature / core slots first when trimming large overshoots
        pick_order = [3, 1, 2, 0] if delta_sign < 0 else [1, 2, 3, 0]
        idx = pick_order[slot_idx]
        nudged = _nudge_ability_cost(ordered[idx], delta_sign)
        if nudged is not None:
            ordered[idx] = nudged
        guard += 1

    # Final hard verification
    for idx, abl in enumerate(ordered):
        audited = audit_and_attach(abl)
        if audited.budget_audit.status != "APPROVED":
            raise ValueError(
                f"Repaired ability {audited.ability_id} failed 4-Law audit: {audited.budget_audit.violations}"
            )
        ordered[idx] = audited

    final_sum = sum(a.budget_audit.computed_cost_pts for a in ordered)
    if not (target_min <= final_sum <= target_max):
        raise ValueError(
            f"Ability kit budget failed to converge into [{target_min}, {target_max}]: got {final_sum}"
        )

    sidegrade = _build_zero_delta_sidegrade(ordered[2], species_slug=species_slug)
    return ordered, sidegrade


def draft_to_ability_dag(draft: GenesisAbilityDraft, *, species_slug: str) -> AbilityDAG:
    """Convert an Opus Genesis ability draft into an audited AbilityDAG."""
    raw_slug = draft.ability_slug.lower()
    if not raw_slug.startswith("abl_"):
        raw_slug = f"abl_{species_slug}_{raw_slug}"
    clean_id = re.sub(r"[^a-z0-9_]", "_", raw_slug)[:58].rstrip("_")
    nodes = [
        AbilityNode(
            id=n.id,
            parent_id=n.parent_id,
            primitive=n.primitive,
            channel=n.channel,
            magnitude_milli=n.magnitude_milli,
            displacement_mm=n.displacement_mm,
            duration_ticks=n.duration_ticks,
            applies_hard_cc=n.applies_hard_cc,
            surface_tag=n.surface_tag,
            trigger_condition=n.trigger_condition,
        )
        for n in draft.nodes
    ]
    root_nodes = [n.id for n in nodes if n.parent_id is None] or [nodes[0].id]
    raw = AbilityDAG(
        ability_id=clean_id,
        slot=draft.slot,
        display_name=draft.display_name,
        channel_tags=list(draft.channel_tags),
        envelope=AbilityEnvelope(
            targeting=AbilityTargeting(
                mode=draft.targeting_mode,
                range_mm=draft.range_mm,
                radius_mm=draft.radius_mm,
                arc_deg=draft.arc_deg,
            ),
            timing_ticks=AbilityTimingTicks(
                windup=draft.windup,
                active=draft.active,
                recovery=draft.recovery,
                cooldown=draft.cooldown,
            ),
            telegraph=AbilityTelegraph(
                visual_cue=draft.visual_cue,
                audio_cue=draft.audio_cue,
                min_telegraph_ticks=draft.min_telegraph_ticks,
            ),
            stamina_cost=draft.stamina_cost,
            bypass_channels=list(draft.bypass_channels),
        ),
        dag=AbilityGraph(root_nodes=root_nodes, nodes=nodes),
        budget_audit=AbilityBudgetAudit(
            computed_cost_pts=1,
            validator_version="pending",
            status="APPROVED",
            violations=[],
        ),
    )
    return repair_single_ability(raw)


# ---------------------------------------------------------------------------
# Branch 2: Deterministic Material Form Variant Synthesizer ($0 LLM Cost!)
# ---------------------------------------------------------------------------

_MATERIAL_FORM_PROFILES: dict[MaterialFamily, dict[str, Any]] = {
    "metal_alloy": {
        "prefix": "Steel",
        "channel": "Electric",
        "secondary_channel": "Kinetic",
        "surface_tag": "Electrified",
        "trigger": "TARGET_CONDUCTIVE",
        "passive_stem": "galvanic_steel",
        "axis_overrides": {
            "rigidity": 0.88,
            "elasticity": 0.42,
            "inertia_mass": 0.68,
            "conductivity": 0.92,
            "thermal_responsiveness": 0.82,
            "optical_reflectivity": 0.78,
        },
        "stat_bias": (-4, +4, +4, -4, 0),
        "ability_names": ("Arc Rim", "Inductive Pour", "Magnetic Vault", "Volt Surge"),
        "material_desc": "Brushed conductive stainless-steel alloy casing with iridescent anodized seams.",
    },
    "glass_crystalline": {
        "prefix": "Crystal",
        "channel": "Optical",
        "secondary_channel": "Thermal",
        "surface_tag": "Reflective",
        "trigger": "TARGET_PRIMED",
        "passive_stem": "prismatic_glass",
        "axis_overrides": {
            "rigidity": 0.84,
            "elasticity": 0.08,
            "inertia_mass": 0.48,
            "conductivity": 0.10,
            "thermal_responsiveness": 0.56,
            "optical_reflectivity": 0.94,
        },
        "stat_bias": (-6, -6, +6, +2, +4),
        "ability_names": ("Glint Tap", "Refract Splash", "Mirror Hop", "Caustic Bloom"),
        "material_desc": "Clear high-clarity borosilicate crystal shell flashing spectral caustic refractions.",
    },
    "ceramic_mineral": {
        "prefix": "Kiln",
        "channel": "Thermal",
        "secondary_channel": "Kinetic",
        "surface_tag": "Superheated",
        "trigger": "THERMAL_SHOCK_DELTA",
        "passive_stem": "kiln_mineral",
        "axis_overrides": {
            "rigidity": 0.86,
            "elasticity": 0.10,
            "inertia_mass": 0.70,
            "conductivity": 0.10,
            "thermal_responsiveness": 0.74,
            "optical_reflectivity": 0.42,
        },
        "stat_bias": (+6, +4, -6, -2, -2),
        "ability_names": ("Kiln Strike", "Glaze Vent", "Bisque Bound", "Terracotta Flare"),
        "material_desc": "Kiln-fired stoneware mineral shell holding deep radiant thermal inertia.",
    },
    "polymer_plastic": {
        "prefix": "Poly",
        "channel": "Kinetic",
        "secondary_channel": "Fluid",
        "surface_tag": "LowFriction",
        "trigger": "SURFACE_WET",
        "passive_stem": "polymer_glide",
        "axis_overrides": {
            "rigidity": 0.54,
            "elasticity": 0.52,
            "inertia_mass": 0.28,
            "conductivity": 0.06,
            "thermal_responsiveness": 0.28,
            "optical_reflectivity": 0.48,
        },
        "stat_bias": (-4, -6, +8, +4, -2),
        "ability_names": ("Snap Flick", "Slick Coat", "Feather Skim", "Polymer Burst"),
        "material_desc": "Lightweight molded matte polymer shell with bright snap-fit trim rings.",
    },
    "elastomer_rubber": {
        "prefix": "Flex",
        "channel": "Kinetic",
        "secondary_channel": "Acoustic",
        "surface_tag": "LowFriction",
        "trigger": "ALWAYS",
        "passive_stem": "elastomer_rebound",
        "axis_overrides": {
            "rigidity": 0.18,
            "elasticity": 0.90,
            "inertia_mass": 0.34,
            "conductivity": 0.05,
            "thermal_responsiveness": 0.24,
            "optical_reflectivity": 0.16,
        },
        "stat_bias": (-2, -4, +10, +2, -6),
        "ability_names": ("Bounce Snap", "Tread Pad", "Elastic Vault", "Recoil Slam"),
        "material_desc": "High-rebound vulcanized elastomer shell built to store and release spring impact.",
    },
    "organic_fibrous": {
        "prefix": "Woven",
        "channel": "Kinetic",
        "secondary_channel": "Fluid",
        "surface_tag": "Wet",
        "trigger": "SURFACE_WET",
        "passive_stem": "fibrous_baffle",
        "axis_overrides": {
            "rigidity": 0.28,
            "elasticity": 0.54,
            "inertia_mass": 0.32,
            "conductivity": 0.06,
            "thermal_responsiveness": 0.26,
            "optical_reflectivity": 0.14,
        },
        "stat_bias": (+4, 0, -2, +6, -8),
        "ability_names": ("Grain Tap", "Weave Dampen", "Loft Vault", "Fiber Surge"),
        "material_desc": "Tactile natural-grain fibrous shell damping shocks with cozy woven warmth.",
    },
    "composite_hybrid": {
        "prefix": "Alloy",
        "channel": "Electric",
        "secondary_channel": "Optical",
        "surface_tag": "Electrified",
        "trigger": "TARGET_PRIMED",
        "passive_stem": "hybrid_matrix",
        "axis_overrides": {
            "rigidity": 0.72,
            "elasticity": 0.46,
            "inertia_mass": 0.50,
            "conductivity": 0.58,
            "thermal_responsiveness": 0.54,
            "optical_reflectivity": 0.58,
        },
        "stat_bias": (0, 0, +4, 0, -4),
        "ability_names": ("Matrix Tap", "Hybrid Field", "Vector Vault", "Composite Nova"),
        "material_desc": "Multi-layer composite shell fusing rigid structural ribs with conductive trim.",
    },
}


def synthesize_material_form_variant(
    *,
    parent_template: SpeciesTemplateV1,
    new_material: MaterialFamily,
    shrunk_axes: dict[str, float],
    player_id: str,
    discovered_utc: str | None = None,
) -> SpeciesTemplateV1:
    """Deterministically synthesize a Material Form Variant (Branch 2, $0 LLM cost).

    Example: `species_kilnmug` (`ceramic_mineral`) + `metal_alloy` -> **`Steel-Kilnmug`**
    (`species_kilnmug_metal_alloy`) with conductive axes, electric/magnetic sidegrade abilities
    audited strictly to 975..1000 pts, and inherited Mug silhouette & anatomy.
    """
    prof = _MATERIAL_FORM_PROFILES[new_material]
    ts = discovered_utc or utc_now_iso()

    # Always anchor variant ID & name to root lineage (avoid nested Steel-Crystal-Kilnmug)
    root_id = parent_template.provenance.parent_species_id or parent_template.species_id
    root_name = parent_template.display_name.split("-", 1)[-1] if "-" in parent_template.display_name else parent_template.display_name
    prefix = prof["prefix"]
    if prefix.lower() == "kiln" and root_name.lower().startswith("kiln"):
        prefix = "Stone"

    variant_species_id = f"{root_id}_{new_material}"[:64]
    variant_display_name = f"{prefix}-{root_name}"[:48]
    slug = variant_species_id.removeprefix("species_")

    # Ground Space B bulk-material axes directly in the new Ashby material profile + observed cues
    # (never drag e.g. metal_alloy conductivity down with a ceramic_mineral parent's 0.10 prior!),
    # while preserving geometric cavity acoustic_resonance from the parent object lineage.
    new_axes: dict[str, float] = {}
    overrides = prof["axis_overrides"]
    for ax in AXIS_NAMES:
        if ax in overrides:
            mat_prior = float(overrides[ax])
            obs_val = float(shrunk_axes.get(ax, mat_prior))
            # Avoid prior-order shrinkage (e.g. ceramic VESSEL prior) dragging down new material physics
            anchored_obs = max(obs_val, mat_prior * 0.85) if mat_prior >= 0.70 else obs_val
            blended = 0.75 * mat_prior + 0.25 * anchored_obs
        else:
            blended = 0.65 * parent_template.centroid_axes[ax] + 0.35 * shrunk_axes.get(
                ax, parent_template.centroid_axes[ax]
            )
        new_axes[ax] = round(max(0.0, min(1.0, blended)), 4)

    # Material-tuned 350-pt stats
    ps = parent_template.base_stats
    bias = prof["stat_bias"]
    variant_stats = normalize_stats_to_350(
        (
            ps.coherence_max + bias[0],
            ps.poise_max + bias[1],
            ps.speed_rating + bias[2],
            ps.recovery_rating + bias[3],
            ps.capacity_rating + bias[4],
        )
    )

    # Re-channel parent abilities cleanly into the new material's physical signature
    mat_ch: PhysicalChannel = prof["channel"]
    sec_ch: PhysicalChannel = prof["secondary_channel"]
    mat_surface: SurfaceTag = prof["surface_tag"]
    mat_trigger = prof["trigger"]
    names = prof["ability_names"]

    rechanneled: list[AbilityDAG] = []
    for idx, base_abl in enumerate(parent_template.abilities_primary):
        new_nodes = list(base_abl.dag.nodes)
        if idx == 0:
            # Basic: keep primary cadence, infuse secondary material follow-up
            new_nodes[0] = new_nodes[0].model_copy(update={"channel": mat_ch if new_material == "metal_alloy" else new_nodes[0].channel})
            if len(new_nodes) > 1:
                new_nodes[1] = new_nodes[1].model_copy(update={"channel": mat_ch, "trigger_condition": mat_trigger})
            tags = list(dict.fromkeys([new_nodes[0].channel, mat_ch]))[:2]
        elif idx == 1:
            # Core 1: environmental surface / zone signature shifted to new material
            new_nodes[0] = new_nodes[0].model_copy(
                update={
                    "channel": mat_ch,
                    "surface_tag": mat_surface if new_nodes[0].primitive in {"SurfaceAlter", "FieldZone"} else new_nodes[0].surface_tag,
                }
            )
            if len(new_nodes) > 1:
                new_nodes[1] = new_nodes[1].model_copy(update={"channel": sec_ch})
            tags = list(dict.fromkeys([mat_ch, sec_ch]))[:2]
        elif idx == 2:
            # Core 2: legal material-channel sidegrade mobility/defensive move (e.g. Magnetic Vault)
            if len(new_nodes) > 1:
                new_nodes[1] = new_nodes[1].model_copy(update={"channel": mat_ch})
            else:
                new_nodes[0] = new_nodes[0].model_copy(update={"channel": mat_ch})
            tags = list(dict.fromkeys(["Kinetic", mat_ch]))[:2]
        else:
            # Signature: centerpiece shifted to new material channel & surface tag
            new_nodes[0] = new_nodes[0].model_copy(
                update={
                    "channel": mat_ch,
                    "surface_tag": mat_surface if new_nodes[0].surface_tag is not None else None,
                }
            )
            if len(new_nodes) > 1:
                new_nodes[1] = new_nodes[1].model_copy(
                    update={"channel": sec_ch, "trigger_condition": mat_trigger}
                )
            tags = list(dict.fromkeys([mat_ch, sec_ch]))[:2]

        abl_id = re.sub(r"[^a-z0-9_]", "_", f"abl_{slug}_{base_abl.slot}")[:58].rstrip("_")
        rechanneled.append(
            repair_single_ability(
                base_abl.model_copy(
                    update={
                        "ability_id": abl_id,
                        "display_name": names[idx][:40],
                        "channel_tags": tags,
                        "dag": base_abl.dag.model_copy(update={"nodes": new_nodes}),
                    }
                )
            )
        )

    audited_abilities, sidegrade = normalize_and_validate_ability_kit(
        rechanneled,
        species_slug=slug,
    )

    passive_id = re.sub(
        r"[^a-z0-9_]",
        "_",
        f"passive_{prof['passive_stem']}_{parent_template.object_archetype_key}",
    )[:60].rstrip("_")

    parent_map = parent_template.object_to_anatomy_mapping
    variant_mapping = ObjectToAnatomyMapping(
        source_object_archetype=f"{prefix.lower()} {parent_map.source_object_archetype}"[:80],
        torso_shell=f"{prefix}-forged {parent_map.torso_shell}"[:260],
        head_crest=parent_map.head_crest,
        limbs_locomotion=parent_map.limbs_locomotion,
        tail_appendage=parent_map.tail_appendage,
        material_contrast=prof["material_desc"][:320],
    )

    return SpeciesTemplateV1(
        species_id=variant_species_id,
        display_name=variant_display_name,
        object_archetype_key=parent_template.object_archetype_key,
        semantic_tokens=list(parent_template.semantic_tokens),
        topology_signature=list(parent_template.topology_signature),
        dominant_material=new_material,
        rig_archetype=parent_template.rig_archetype,
        chassis_form=parent_template.chassis_form,
        taxonomic_order=parent_template.taxonomic_order,
        centroid_axes=new_axes,
        base_stats=variant_stats,
        passive_id=passive_id,
        base_height_m=parent_template.base_height_m,
        modular_parts=parent_template.modular_parts.model_copy(),
        abilities_primary=audited_abilities,
        core_2_sidegrade=sidegrade,
        contour_kind=parent_template.contour_kind,
        object_to_anatomy_mapping=variant_mapping,
        parametric_shell_spec=parent_template.parametric_shell_spec.model_copy()
        if parent_template.parametric_shell_spec is not None
        else None,
        lore=SpeciesLore(
            tagline=f"A {prefix.lower()}-clad {root_name} form forged in {new_material.replace('_', ' ')}.",
            field_notes=(
                f"Sharing {root_name}'s unmistakable {parent_template.object_archetype_key.replace('_', ' ')} silhouette, "
                f"{variant_display_name} trades its ancestor's substrate for {new_material.replace('_', ' ')}, "
                f"unlocking legal {mat_ch}-channel sidegrades within the same 1000-point budget."
            ),
        ),
        counterplay_tips=[
            f"Exploit {variant_display_name}'s new {mat_ch}-channel commitments with counter-material terrain.",
            parent_template.counterplay_tips[1],
        ],
        shell_assets=parent_template.shell_assets.model_copy(),
        audio_timbre=compile_default_audio_timbre(
            species_id=variant_species_id,
            dominant_material=new_material,
            axes=new_axes,
            chassis_form=parent_template.chassis_form,
        ),
        provenance=SpeciesProvenance(
            origin_branch="MATERIAL_FORM_VARIANT",
            is_canonical=False,
            parent_species_id=root_id,
            first_discoverer_player_id=player_id,
            discovered_utc=ts,
            discovery_count=1,
            genesis_model_id=None,
            genesis_cost_micro_usd=0,
        ),
    )


# ---------------------------------------------------------------------------
# Headless Blender 5.2 Rigid Object-DNA Shell Synthesizer Runner
# ---------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class ShellArtifactInfo:
    socket_slot: Literal["torso", "crest"]
    shell_id: str
    shell_sha256: str
    file_path: Path
    file_relpath: str
    tri_count: int
    byte_size: int
    qa_passed: bool


@dataclass(frozen=True, slots=True)
class ShellSynthesisOutput:
    species_slug: str
    torso: ShellArtifactInfo
    crest: ShellArtifactInfo
    preview_png: Path | None
    qa_report_path: Path | None
    qa_report: dict[str, Any]
    synthesis_ms: int


ShellSynthesizerFn = Callable[[dict[str, Any], Path], ShellSynthesisOutput]


def run_blender_shell_synthesizer(
    spec_payload: dict[str, Any],
    out_dir: Path = DEFAULT_SHELLS_OUT_DIR,
    *,
    blender_bin: Path = BLENDER_BINARY,
    timeout_seconds: float = 120.0,
) -> ShellSynthesisOutput:
    """Invoke headless Blender 5.2 `synthesize_object_shell.py` + verify 6-Gate QA output."""
    out_dir = out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    slug = str(spec_payload["species_slug"])

    with tempfile.NamedTemporaryFile(
        mode="w",
        suffix=".json",
        prefix=f"shell_spec_{slug}_",
        delete=False,
        encoding="utf-8",
    ) as tf:
        json.dump(spec_payload, tf, indent=2, sort_keys=True)
        spec_path = Path(tf.name)

    try:
        cmd = [
            str(blender_bin),
            "--background",
            "--python-exit-code",
            "1",
            "--python",
            str(SHELL_SYNTH_SCRIPT),
            "--",
            "--spec",
            str(spec_path),
            "--out",
            str(out_dir),
        ]
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout_seconds,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                f"Blender shell synthesis failed for {slug} (exit={proc.returncode}):\n"
                f"STDOUT: {proc.stdout[-800:]}\nSTDERR: {proc.stderr[-800:]}"
            )
    finally:
        spec_path.unlink(missing_ok=True)

    qa_report_path = out_dir / f"{slug}_qa_report.json"
    if not qa_report_path.is_file():
        raise RuntimeError(f"Expected shell QA report not found at {qa_report_path}")
    qa_report = json.loads(qa_report_path.read_text(encoding="utf-8"))
    if not qa_report.get("qa_passed", False):
        raise RuntimeError(f"Rigid shell QA failed for {slug}: {qa_report.get('failures')}")

    def _to_info(slot: Literal["torso", "crest"]) -> ShellArtifactInfo:
        entry = qa_report["shells"][slot]
        fpath = Path(entry["glb_path"]).resolve()
        try:
            rel = str(fpath.relative_to(REPO_ROOT))
        except ValueError:
            rel = f"shells/{fpath.name}"
        return ShellArtifactInfo(
            socket_slot=slot,
            shell_id=f"shell:{slug}_{slot}",
            shell_sha256=str(entry["sha256"]),
            file_path=fpath,
            file_relpath=rel,
            tri_count=int(entry["tri_count"]),
            byte_size=int(entry["byte_size"]),
            qa_passed=bool(entry["qa_passed"]),
        )

    preview_raw = qa_report.get("preview_png")
    preview_path = Path(preview_raw).resolve() if preview_raw else None

    return ShellSynthesisOutput(
        species_slug=slug,
        torso=_to_info("torso"),
        crest=_to_info("crest"),
        preview_png=preview_path,
        qa_report_path=qa_report_path,
        qa_report=qa_report,
        synthesis_ms=int(round(float(qa_report.get("build_time_ms", 0.0)))),
    )


def make_mock_shell_synthesizer(out_dir: Path) -> ShellSynthesizerFn:
    """Fast deterministic mock rigid-shell synthesizer for offline unit tests."""

    def _synth(spec_payload: dict[str, Any], target_dir: Path) -> ShellSynthesisOutput:
        slug = str(spec_payload["species_slug"])
        use_dir = (target_dir or out_dir).resolve()
        use_dir.mkdir(parents=True, exist_ok=True)
        torso_path = use_dir / f"{slug}_torso.glb"
        crest_path = use_dir / f"{slug}_crest.glb"
        # Write minimal valid GLB header stub for deterministic sha256 in unit tests
        torso_bytes = b"glTF\x02\x00\x00\x00" + hashlib.sha256(f"{slug}:torso".encode()).digest()
        crest_bytes = b"glTF\x02\x00\x00\x00" + hashlib.sha256(f"{slug}:crest".encode()).digest()
        torso_path.write_bytes(torso_bytes)
        crest_path.write_bytes(crest_bytes)
        torso_sha = hashlib.sha256(torso_bytes).hexdigest()
        crest_sha = hashlib.sha256(crest_bytes).hexdigest()
        return ShellSynthesisOutput(
            species_slug=slug,
            torso=ShellArtifactInfo(
                socket_slot="torso",
                shell_id=f"shell:{slug}_torso",
                shell_sha256=torso_sha,
                file_path=torso_path,
                file_relpath=f"shells/{torso_path.name}",
                tri_count=1420,
                byte_size=len(torso_bytes),
                qa_passed=True,
            ),
            crest=ShellArtifactInfo(
                socket_slot="crest",
                shell_id=f"shell:{slug}_crest",
                shell_sha256=crest_sha,
                file_path=crest_path,
                file_relpath=f"shells/{crest_path.name}",
                tri_count=680,
                byte_size=len(crest_bytes),
                qa_passed=True,
            ),
            preview_png=None,
            qa_report_path=None,
            qa_report={"qa_passed": True, "mock": True},
            synthesis_ms=2,
        )

    return _synth


# ---------------------------------------------------------------------------
# Specimen Blueprint Compiler (Works for ANY SpeciesTemplateV1!)
# ---------------------------------------------------------------------------


def compile_specimen_from_template(
    *,
    ir: PhysicalIR,
    template: SpeciesTemplateV1,
    shrunk_axes: dict[str, float],
    match_zone: MatchZone,
    specimen_id: str | None = None,
    m1_rig_compat: bool = False,
    is_first_discovery: bool = False,
    evolution_stage: int = 1,
) -> tuple[CreatureBlueprint, M1PlayableRig, bool]:
    """Compile a personalized per-player `CreatureBlueprint` from ANY registered `SpeciesTemplateV1`."""
    dominant_material = ir.inferred.material_family_dist.dominant_family()
    resolved_specimen_id = specimen_id if specimen_id is not None else generate_uuidv7()
    seed_hex = f"{ir.scan_id}:{ir.integrity_attestation.pdq_hash_hex}:{template.species_id}:{resolved_specimen_id}"

    # 0. Vision-driven intrinsic object rarity classification (strictly orthogonal to First Discovery!)
    rarity_cls = classify_intrinsic_object_rarity(
        ir,
        shrunk_axes,
        chassis_form=template.chassis_form,
    )

    # 1. Personalized CIELAB -> OKLCH-bounded static shader uniforms + zero-pixel swatches (+ Mythic shimmer)
    shader_uniforms, swatch_hexes = compile_shader_uniforms(ir, shrunk_axes, dominant_material)
    if rarity_cls.spec.mythic_iridescence and shader_uniforms.iridescence_weight < 0.78:
        shader_uniforms = shader_uniforms.model_copy(
            update={"iridescence_weight": 0.82, "rim_strength": min(0.5, max(0.36, shader_uniforms.rim_strength))}
        )

    # 2. Personalized horizontal identity (temperament, voice, origin quirk, parametric audio_timbre)
    resolved_timbre = template.audio_timbre or compile_default_audio_timbre(
        species_id=template.species_id,
        dominant_material=dominant_material,
        axes=shrunk_axes,
        chassis_form=template.chassis_form,
    )
    personal_identity = _compile_personal_identity(
        ir,
        dominant_material,
        shrunk_axes,
        seed_hex,
        audio_timbre=resolved_timbre,
        species_id=template.species_id,
        chassis_form=template.chassis_form,
    )

    # 3. Rarity-scaled stats + deterministic zero-sum micro-drift (<= +-8%)
    bs = template.base_stats
    base_tuple = (
        bs.coherence_max,
        bs.poise_max,
        bs.speed_rating,
        bs.recovery_rating,
        bs.capacity_rating,
    )
    tier_base_tuple = scale_base_stats_for_tier(base_tuple, rarity_cls.tier)
    stats = apply_zero_sum_micro_drift(
        tier_base_tuple,
        seed_hex,
        shrunk_axes,
        template.centroid_axes,
    )

    # 4. Legal deterministic 0-delta core_2 sidegrade selection
    sidegrade_bit = hashlib.sha256((seed_hex + ":sidegrade").encode("utf-8")).digest()[0] & 1
    abilities_list = list(template.abilities_primary)
    if sidegrade_bit == 1:
        abilities_list[2] = template.core_2_sidegrade

    audited_abilities = [
        audit_and_attach(
            a if a.vfx_recipe is not None else a.model_copy(update={"vfx_recipe": compile_default_vfx_recipe(a)})
        )
        for a in abilities_list
    ]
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
        passive_id=template.passive_id,
        rarity_tier=rarity_cls.tier,
        rarity_passive_id=rarity_cls.passive.passive_id if rarity_cls.passive else None,
        rarity_passive_label=rarity_cls.passive.label if rarity_cls.passive else None,
        rarity_passive_desc=rarity_cls.passive.description if rarity_cls.passive else None,
        xp_curve_mult=rarity_cls.spec.xp_curve_mult,
        evolution_stage=1,
        evolution_stat_mult=1.0,
        evolution_applied=False,
    )

    # 5. Morphology & Modular Parts (including newly synthesized rigid Object-DNA Shells!)
    sil = ir.observed.silhouette
    cm = ir.observed.scale_cues.estimated_longest_axis_cm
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
    shell_hashes: ShellHashes | None = None
    if template.shell_assets.torso_shell_sha256 or template.shell_assets.crest_shell_sha256:
        shell_hashes = ShellHashes(
            torso_sha256=template.shell_assets.torso_shell_sha256,
            crest_sha256=template.shell_assets.crest_shell_sha256,
        )
    pspec = template.parametric_shell_spec
    is_obj_chassis = bool(
        pspec is not None
        and getattr(pspec, "body_mode", "host_rig") == "object_chassis"
        and (
            str(template.modular_parts.back_shell).startswith("shell:")
            or str(template.modular_parts.head_crest).startswith("shell:")
        )
    )
    morphology = CreatureMorphology(
        height_m=height_m,
        blendshapes=blendshapes,
        modular_parts=template.modular_parts.model_copy(),
        shell_hashes=shell_hashes,
        body_mode="object_chassis" if is_obj_chassis else "host_rig",
        face_archetype=pspec.face_archetype if (is_obj_chassis and pspec is not None) else None,
        face_mount=pspec.face_mount.model_copy() if (is_obj_chassis and pspec is not None and pspec.face_mount is not None) else None,
        limb_kit=pspec.limb_kit if (is_obj_chassis and pspec is not None) else None,
        chassis_scale=pspec.chassis_scale if (is_obj_chassis and pspec is not None) else None,
    )

    # 6. Zero-pixel Origin Swatch Card
    mat_dist = ir.inferred.material_family_dist.as_dict()
    top_mats = [
        k for k, v in sorted(mat_dist.items(), key=lambda kv: (-kv[1], kv[0])) if v >= 0.15
    ][:3] or [dominant_material]
    swatch_card = OriginSwatchCard(
        generic_origin_label=_sanitize_origin_label(ir.observed.object_category_generic),
        material_tags=top_mats,
        swatch_hex_colors=swatch_hexes[:4],
        contour_kind=template.contour_kind,
    )

    axis_dist_milli = int(round(compute_space_b_axis_distance(shrunk_axes, template.centroid_axes) * 1000))
    cosmetic_rarity = _derive_cosmetic_rarity_tier(ir, axis_dist_milli)
    m1_rig = resolve_m1_playable_rig(template.rig_archetype)
    rig_value: RigArchetype = m1_rig if m1_rig_compat else template.rig_archetype

    blueprint = CreatureBlueprint(
        specimen_id=resolved_specimen_id,
        species_id=template.species_id,
        display_name=template.display_name,
        taxonomy=CreatureTaxonomy(
            rig_archetype=rig_value,
            chassis_form=template.chassis_form,
            taxonomic_order=template.taxonomic_order,
            dominant_material=dominant_material,
            match_zone=match_zone,
            discovery_rarity_tier=cosmetic_rarity,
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
    return blueprint, m1_rig, bool(sidegrade_bit)


# ---------------------------------------------------------------------------
# Exact 3-Branch Routing Contract (`route_and_compile_species`)
# ---------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class GrowthRouteResult:
    branch: RouteBranch
    cache_hit: bool
    species_template: SpeciesTemplateV1
    blueprint: CreatureBlueprint
    m1_playable_rig: M1PlayableRig
    sidegrade_selected: bool
    query_archetype_key: str
    matched_archetype_key: str
    space_a_similarity: float
    space_a_semantic_similarity: float
    space_a_topology_similarity: float
    space_b_axis_distance: float
    pioneer_player_id: str
    discovery_count: int
    total_sightings: int
    shrunk_axes: dict[str, float]
    acoustic_gated: bool
    genesis_meta: ProviderMeta | None = None
    shell_output: ShellSynthesisOutput | None = None
    pending_shell_spec: dict[str, Any] | None = None
    shell_maturation_status: Literal["ready", "maturing"] = "ready"


def _find_best_space_a_matches(
    *,
    query_key: str,
    query_sem_vec: dict[str, float],
    query_topo_vec: dict[str, float],
    gdi_records: list[GlobalDiscoveryRecord],
) -> list[tuple[float, float, float, GlobalDiscoveryRecord]]:
    scored: list[tuple[float, float, float, GlobalDiscoveryRecord]] = []
    for rec in gdi_records:
        cand_topo_vec = build_topology_vector(rec.topology_tags)
        comb, sem, topo = compute_space_a_similarity(
            query_key=query_key,
            query_sem_vec=query_sem_vec,
            query_topo_vec=query_topo_vec,
            candidate_key=rec.object_archetype_key,
            candidate_sem_vec=rec.semantic_vector,
            candidate_topo_vec=cand_topo_vec,
        )
        scored.append((comb, sem, topo, rec))
    scored.sort(key=lambda x: (-x[0], -x[1], x[3].dual_key))
    return scored


def known_kinds_for_prompt(
    gdi_records: list[GlobalDiscoveryRecord], *, limit: int = 160
) -> list[tuple[str, str]]:
    """Every kind of object in the index as (archetype key, a few describing words).

    The most sighted kinds come first, so a cap keeps the ones a new scan is most likely to be.
    """
    best: dict[str, GlobalDiscoveryRecord] = {}
    for rec in gdi_records:
        cur = best.get(rec.object_archetype_key)
        if cur is None or rec.total_sightings > cur.total_sightings:
            best[rec.object_archetype_key] = rec
    ordered = sorted(best.values(), key=lambda r: (-r.total_sightings, r.object_archetype_key))
    out: list[tuple[str, str]] = []
    for rec in ordered[: max(0, limit)]:
        words = [
            feat[4:]
            for feat, _w in sorted(rec.semantic_vector.items(), key=lambda kv: (-kv[1], kv[0]))
            if feat.startswith("tok:") and feat[4:] != rec.object_archetype_key
        ][:6]
        out.append((rec.object_archetype_key, " ".join(words)))
    return out


async def route_and_compile_species(
    *,
    ir: PhysicalIR,
    player_id: str,
    repo: GrowthRepository,
    genesis_provider: OpusGenesisProvider | None = None,
    shell_synthesizer: ShellSynthesizerFn | None = None,
    shells_out_dir: Path = DEFAULT_SHELLS_OUT_DIR,
    specimen_id: str | None = None,
    m1_rig_compat: bool = False,
    defer_shell_synthesis: bool = False,
    on_stage: Callable[[str], None] | None = None,
    known_kind: str | None = None,
) -> GrowthRouteResult:
    """Execute the Compounding Species Dual-Space 3-Branch Routing & Compilation pipeline.

    `on_stage` is told when the slow steps of a first discovery begin ("designing_species",
    "building_body"), so a waiting client can show what the server is really doing.

    `known_kind` is the archetype key the vision model picked from the index as the same kind of
    object. It is used only when the index really holds that key; the object is then that kind
    whatever words its label happens to use.
    """
    if ir.integrity_attestation.safety_verdict != "safe":
        raise ValueError(
            f"Cannot route unsafe IR: safety_verdict={ir.integrity_attestation.safety_verdict}"
        )
    if ir.integrity_attestation.ip_risk_level == "protected_character":
        raise ValueError("Cannot route protected_character IP scan")

    # 1. Pass 1-2: Empirical Bayes Shrinkage + acoustic cavity gate
    coarse_order = _estimate_coarse_order(ir)
    shrunk_axes, acoustic_gated = shrink_physical_axes(ir, coarse_order.axis_priors)
    dominant_material = ir.inferred.material_family_dist.dominant_family()

    # 2. Space A representation of the scanned object
    gdi_records = repo.list_global_discovery_index()
    query_key, query_tokens = normalize_object_archetype(ir.observed.object_category_generic)
    if (
        known_kind
        and known_kind != query_key
        and any(rec.object_archetype_key == known_kind for rec in gdi_records)
    ):
        query_tokens = list(dict.fromkeys([known_kind] + query_tokens))[:20]
        query_key = known_kind
    query_sem_vec = build_semantic_vector(query_key, query_tokens)
    query_topo_pairs = [(t.tag, t.confidence) for t in ir.observed.structural_topology]
    query_topo_vec = build_topology_vector(query_topo_pairs)

    # 3. Search Dual-Space Global Discovery Index
    ranked = _find_best_space_a_matches(
        query_key=query_key,
        query_sem_vec=query_sem_vec,
        query_topo_vec=query_topo_vec,
        gdi_records=gdi_records,
    )
    space_a_hits = [item for item in ranked if item[0] >= SPACE_A_MATCH_THRESHOLD]

    # ------------------------------------------------------------------
    # BRANCH 1: CORE_SPECIES_MATCH (Same Object Archetype AND Same Material)
    # ------------------------------------------------------------------
    exact_material_hit = next(
        (item for item in space_a_hits if item[3].dominant_material == dominant_material),
        None,
    )
    if exact_material_hit is not None:
        comb_sim, sem_sim, topo_sim, gdi_rec = exact_material_hit
        tpl_row = repo.get_species_template(gdi_rec.species_id)
        assert tpl_row is not None, f"Dangling GDI species_id {gdi_rec.species_id}"
        new_disc_count, new_sightings = repo.increment_species_sighting(
            species_id=gdi_rec.species_id,
            dual_key=gdi_rec.dual_key,
        )
        tpl_dict = dict(tpl_row.template_dict)
        tpl_dict["provenance"] = dict(tpl_dict["provenance"])
        tpl_dict["provenance"]["discovery_count"] = new_disc_count
        template = SpeciesTemplateV1.model_validate(tpl_dict)

        blueprint, m1_rig, sidegrade_sel = compile_specimen_from_template(
            ir=ir,
            template=template,
            shrunk_axes=shrunk_axes,
            match_zone="core_match",
            specimen_id=specimen_id,
            m1_rig_compat=m1_rig_compat,
        )
        axis_dist = compute_space_b_axis_distance(shrunk_axes, template.centroid_axes)
        return GrowthRouteResult(
            branch="CORE_SPECIES_MATCH",
            cache_hit=True,
            species_template=template,
            blueprint=blueprint,
            m1_playable_rig=m1_rig,
            sidegrade_selected=sidegrade_sel,
            query_archetype_key=query_key,
            matched_archetype_key=template.object_archetype_key,
            space_a_similarity=comb_sim,
            space_a_semantic_similarity=sem_sim,
            space_a_topology_similarity=topo_sim,
            space_b_axis_distance=axis_dist,
            pioneer_player_id=template.provenance.first_discoverer_player_id,
            discovery_count=new_disc_count,
            total_sightings=new_sightings,
            shrunk_axes=shrunk_axes,
            acoustic_gated=acoustic_gated,
            genesis_meta=None,
            shell_output=None,
        )

    # ------------------------------------------------------------------
    # BRANCH 2: MATERIAL_FORM_VARIANT (Same Object Archetype, Different Material)
    # ------------------------------------------------------------------
    if space_a_hits:
        # Prefer canonical parent species of the matched archetype if available
        best_comb, best_sem, best_topo, best_gdi = space_a_hits[0]
        canonical_parent_row: SpeciesTemplateRecord | None = None
        for _c, _s, _t, cand_gdi in space_a_hits:
            row = repo.get_species_template(cand_gdi.species_id)
            if row is not None and row.is_canonical:
                canonical_parent_row = row
                break
        parent_row = canonical_parent_row or repo.get_species_template(best_gdi.species_id)
        assert parent_row is not None
        parent_tpl = SpeciesTemplateV1.model_validate(parent_row.template_dict)

        variant_tpl = synthesize_material_form_variant(
            parent_template=parent_tpl,
            new_material=dominant_material,
            shrunk_axes=shrunk_axes,
            player_id=player_id,
        )
        variant_sem_vec = build_semantic_vector(
            variant_tpl.object_archetype_key,
            variant_tpl.semantic_tokens,
        )
        repo.save_species_and_index(
            template_dict=variant_tpl.model_dump(mode="json"),
            semantic_vector=variant_sem_vec,
            encounter_kind="MATERIAL_FORM_VARIANT",
        )
        blueprint, m1_rig, sidegrade_sel = compile_specimen_from_template(
            ir=ir,
            template=variant_tpl,
            shrunk_axes=shrunk_axes,
            match_zone="divergent_morph",
            specimen_id=specimen_id,
            m1_rig_compat=m1_rig_compat,
        )
        axis_dist = compute_space_b_axis_distance(shrunk_axes, variant_tpl.centroid_axes)
        return GrowthRouteResult(
            branch="MATERIAL_FORM_VARIANT",
            cache_hit=False,
            species_template=variant_tpl,
            blueprint=blueprint,
            m1_playable_rig=m1_rig,
            sidegrade_selected=sidegrade_sel,
            query_archetype_key=query_key,
            matched_archetype_key=parent_tpl.object_archetype_key,
            space_a_similarity=best_comb,
            space_a_semantic_similarity=best_sem,
            space_a_topology_similarity=best_topo,
            space_b_axis_distance=axis_dist,
            pioneer_player_id=player_id,
            discovery_count=1,
            total_sightings=1,
            shrunk_axes=shrunk_axes,
            acoustic_gated=acoustic_gated,
            genesis_meta=None,
            shell_output=None,
        )

    # ------------------------------------------------------------------
    # BRANCH 3: FIRST_DISCOVERY_GENESIS (Genuinely Unseen Object Archetype)
    # ------------------------------------------------------------------
    if genesis_provider is None:
        raise ValueError(
            f"Unseen object archetype {query_key!r} requires an OpusGenesisProvider for FIRST_DISCOVERY_GENESIS"
        )

    existing_records = repo.list_all_species_templates()
    existing_ids = {r.species_id for r in existing_records}
    existing_names = [str(r.template_dict.get("display_name", r.species_id)) for r in existing_records]

    # 3a. Call Claude Opus 5.5 ONCE to design the brand-new species
    if on_stage is not None:
        on_stage("designing_species")
    genesis_result = await genesis_provider.synthesize_species(
        ir=ir,
        object_archetype_key=query_key,
        shrunk_axes=shrunk_axes,
        existing_species_names=existing_names,
    )
    prop: OpusGenesisProposal = genesis_result.proposal

    # Guarantee globally unique species_slug & species_id
    slug = prop.species_slug
    candidate_sid = f"species_{slug}"
    suffix = 2
    while candidate_sid in existing_ids:
        slug = f"{prop.species_slug[:26]}_{suffix}"
        candidate_sid = f"species_{slug}"
        suffix += 1

    # 3b. Deterministic 1000-pt Budget & 4-Law Counterplay Repair + Audit
    bs_draft = prop.base_stats
    repaired_stats = normalize_stats_to_350(
        (
            bs_draft.coherence_max,
            bs_draft.poise_max,
            bs_draft.speed_rating,
            bs_draft.recovery_rating,
            bs_draft.capacity_rating,
        )
    )
    raw_dags = [draft_to_ability_dag(d, species_slug=slug) for d in prop.abilities]
    audited_abilities, sidegrade = normalize_and_validate_ability_kit(
        raw_dags,
        species_slug=slug,
    )

    # 3c. Synthesize rigid non-deforming Object-DNA Torso Shell & Head-Crest .glb + 6-Gate QA
    # When `defer_shell_synthesis=True`, immediately return a playable creature on its canonical
    # living rig (< 3 s) while the Async Background Genesis Worker synthesizes the custom .glb
    # shells and broadcasts `species_shell_ready` for live crystallization hot-swap!
    shell_spec_payload = {
        "species_id": candidate_sid,
        "species_slug": slug,
        "display_name": prop.display_name,
        "object_archetype_key": query_key,
        "rig_archetype": prop.rig_archetype,
        "dominant_material": dominant_material,
        "parametric_shell_spec": prop.parametric_shell_spec.model_dump(mode="json"),
    }
    shell_output: ShellSynthesisOutput | None = None
    pending_shell_spec: dict[str, Any] | None = None
    maturation_status: Literal["ready", "maturing"] = "ready"

    if on_stage is not None:
        on_stage("building_body")
    if defer_shell_synthesis:
        pending_shell_spec = shell_spec_payload
        maturation_status = "maturing"
        fallback_parts_by_rig: dict[str, tuple[str, str]] = {
            "biped_hopper": ("crest_flared_ceramic_lip", "shell_vessel_ribbed"),
            "quadruped": ("crest_copper_coil_horns", "shell_monolith_slab"),
            "floating_construct": ("crest_prism_diadem", "shell_faceted_crystal"),
        }
        fb_crest, fb_torso = fallback_parts_by_rig.get(
            resolve_m1_playable_rig(prop.rig_archetype),
            ("crest_flared_ceramic_lip", "shell_vessel_ribbed"),
        )
        modular_parts = ModularParts(
            head_crest=fb_crest,
            back_shell=fb_torso,
            tail_tip=prop.tail_tip,
            eye_style=prop.eye_style,
        )
        shell_assets_meta = ShellAssetsMetadata(
            torso_shell_id=f"shell:{slug}_torso",
            torso_shell_sha256=None,
            torso_shell_relpath=None,
            crest_shell_id=f"shell:{slug}_crest",
            crest_shell_sha256=None,
            crest_shell_relpath=None,
            qa_passed=False,
        )
        shells_to_persist: list[dict[str, Any]] | None = None
    else:
        synth_fn = shell_synthesizer or run_blender_shell_synthesizer
        shell_output = await asyncio.to_thread(synth_fn, shell_spec_payload, shells_out_dir)
        modular_parts = ModularParts(
            head_crest=f"shell:{slug}_crest",
            back_shell=f"shell:{slug}_torso",
            tail_tip=prop.tail_tip,
            eye_style=prop.eye_style,
        )
        shell_assets_meta = ShellAssetsMetadata(
            torso_shell_id=shell_output.torso.shell_id,
            torso_shell_sha256=shell_output.torso.shell_sha256,
            torso_shell_relpath=shell_output.torso.file_relpath,
            crest_shell_id=shell_output.crest.shell_id,
            crest_shell_sha256=shell_output.crest.shell_sha256,
            crest_shell_relpath=shell_output.crest.file_relpath,
            qa_passed=bool(shell_output.torso.qa_passed and shell_output.crest.qa_passed),
        )
        shells_to_persist = [
            {
                "shell_sha256": shell_output.torso.shell_sha256,
                "socket_slot": "torso",
                "file_relpath": shell_output.torso.file_relpath,
                "tri_count": shell_output.torso.tri_count,
                "qa_passed": shell_output.torso.qa_passed,
            },
            {
                "shell_sha256": shell_output.crest.shell_sha256,
                "socket_slot": "crest",
                "file_relpath": shell_output.crest.file_relpath,
                "tri_count": shell_output.crest.tri_count,
                "qa_passed": shell_output.crest.qa_passed,
            },
        ]

    # 3d. Assemble permanent SpeciesTemplateV1 with dynamic shell sockets & pioneer credit
    now_iso = utc_now_iso()
    topo_sig: list[TopologyTag] = list(
        dict.fromkeys(t.tag for t in ir.observed.structural_topology)
    )[:6]
    genesis_rarity = classify_intrinsic_object_rarity(
        ir,
        shrunk_axes,
        chassis_form=prop.chassis_form,
    )
    new_template = SpeciesTemplateV1(
        species_id=candidate_sid,
        display_name=prop.display_name,
        object_archetype_key=query_key,
        semantic_tokens=query_tokens,
        topology_signature=topo_sig,
        dominant_material=dominant_material,
        rig_archetype=prop.rig_archetype,
        chassis_form=prop.chassis_form,
        taxonomic_order=prop.taxonomic_order,
        centroid_axes=dict(shrunk_axes),
        base_stats=repaired_stats,
        passive_id=prop.passive_id,
        rarity_tier=genesis_rarity.tier,
        rarity_passive_id=genesis_rarity.passive.passive_id if genesis_rarity.passive else None,
        evolution_stage_names=[
            f"{prop.display_name} (Awakened)",
            f"{prop.display_name} (Tempered)",
            f"{prop.display_name} (Ascended)",
        ],
        base_height_m=prop.base_height_m,
        modular_parts=modular_parts,
        abilities_primary=audited_abilities,
        core_2_sidegrade=sidegrade,
        contour_kind=prop.contour_kind,
        object_to_anatomy_mapping=prop.object_to_anatomy_mapping,
        parametric_shell_spec=prop.parametric_shell_spec,
        lore=prop.lore,
        counterplay_tips=list(prop.counterplay_tips),
        shell_assets=shell_assets_meta,
        audio_timbre=compile_default_audio_timbre(
            species_id=candidate_sid,
            dominant_material=dominant_material,
            axes=dict(shrunk_axes),
            chassis_form=prop.chassis_form,
        ),
        provenance=SpeciesProvenance(
            origin_branch="FIRST_DISCOVERY_GENESIS",
            is_canonical=False,
            parent_species_id=None,
            first_discoverer_player_id=player_id,
            discovered_utc=now_iso,
            discovery_count=1,
            genesis_model_id=genesis_result.meta.model_id,
            genesis_cost_micro_usd=genesis_result.meta.cost_micro_usd,
        ),
    )

    # 3e. Publish permanently into SQLite/Postgres (species_templates + GDI + synthesized_shells)
    repo.save_species_and_index(
        template_dict=new_template.model_dump(mode="json"),
        semantic_vector=query_sem_vec,
        encounter_kind="FIRST_DISCOVERY_GENESIS",
        shells=shells_to_persist,
    )

    blueprint, m1_rig, sidegrade_sel = compile_specimen_from_template(
        ir=ir,
        template=new_template,
        shrunk_axes=shrunk_axes,
        match_zone="core_match",
        specimen_id=specimen_id,
        m1_rig_compat=m1_rig_compat,
        is_first_discovery=True,
    )

    best_prior_sim = ranked[0][0] if ranked else 0.0
    best_prior_sem = ranked[0][1] if ranked else 0.0
    best_prior_topo = ranked[0][2] if ranked else 0.0

    return GrowthRouteResult(
        branch="FIRST_DISCOVERY_GENESIS",
        cache_hit=False,
        species_template=new_template,
        blueprint=blueprint,
        m1_playable_rig=m1_rig,
        sidegrade_selected=sidegrade_sel,
        query_archetype_key=query_key,
        matched_archetype_key=query_key,
        space_a_similarity=best_prior_sim,
        space_a_semantic_similarity=best_prior_sem,
        space_a_topology_similarity=best_prior_topo,
        space_b_axis_distance=0.0,
        pioneer_player_id=player_id,
        discovery_count=1,
        total_sightings=1,
        shrunk_axes=shrunk_axes,
        acoustic_gated=acoustic_gated,
        genesis_meta=genesis_result.meta,
        shell_output=shell_output,
        pending_shell_spec=pending_shell_spec,
        shell_maturation_status=maturation_status,
    )
