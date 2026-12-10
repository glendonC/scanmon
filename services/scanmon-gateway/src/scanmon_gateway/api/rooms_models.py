"""Shared-Room Multiplayer Models, Constants & Sanitizers for Scanmon."""

from __future__ import annotations

import asyncio
import hmac
import json
import math
import re
import secrets
import threading
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any

import anyio
from fastapi import APIRouter, Body, Depends, HTTPException, Request, WebSocket, WebSocketDisconnect, status
from pydantic import BaseModel, ConfigDict, Field

# ---------------------------------------------------------------------------
# Protocol & Security Constants
# ---------------------------------------------------------------------------

MAX_PLAYERS_PER_ROOM: int = 16
MAX_INBOUND_MESSAGE_BYTES: int = 65_536  # 64 KB hard cap (plenty for creature_blueprint.v1, rejects images)
ROOM_CODE_LENGTH: int = 4
ROOM_CODE_ALPHABET: str = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # Omits O/0/I/1 for verbal clarity
ROOM_CODE_REGEX: re.Pattern[str] = re.compile(r"^[A-Z0-9]{4}$")

DEFAULT_DISTRICT: str = "manhattan_pilot"
DEFAULT_EMPTY_ROOM_EXPIRY_S: float = 300.0
SIM_TICK_RATE_HZ: float = 60.0

VALID_EMOTE_KINDS: frozenset[str] = frozenset({"pet", "wave", "challenge", "cheer"})
VALID_ABILITY_CHANNELS: frozenset[str] = frozenset(
    {"Kinetic", "Electric", "Thermal", "Fluid", "Acoustic", "Optical"}
)

# Custom application WebSocket close codes (4000-4999) + RFC 6455 1009 (Message Too Big)
WS_CLOSE_BAD_REQUEST: int = 4400
WS_CLOSE_UNAUTHORIZED: int = 4401
WS_CLOSE_REPLACED: int = 4402
WS_CLOSE_ROOM_FULL: int = 4408
WS_CLOSE_MESSAGE_TOO_BIG: int = 1009

_FORBIDDEN_IMAGE_KEYS: frozenset[str] = frozenset(
    {
        "image",
        "image_bytes",
        "raw_image",
        "photo",
        "photo_bytes",
        "jpeg",
        "jpg",
        "png",
        "webp",
        "image_base64",
        "base64_image",
        "raw_bytes",
        "data_uri",
    }
)
_MAX_BLUEPRINT_STRING_LEN: int = 512
_MAX_BLUEPRINT_WALK_DEPTH: int = 12
_MAX_BLUEPRINT_SERIALIZED_BYTES: int = 24_576
MAX_BLUEPRINT_NESTED_DEPTH: int = 4
MAX_BLUEPRINT_DICT_KEYS: int = 24
MAX_BLUEPRINT_LIST_LEN: int = 64
MAX_BLUEPRINT_KEY_LEN: int = 64
MAX_BLUEPRINT_META_BYTES: int = 4096
MAX_ROOMS_GLOBAL: int = 128
MAX_WORLD_PROP_OVERRIDES_PER_ROOM: int = 64
MAX_WORLD_PROP_TTL_TICKS: int = 7200  # 120 seconds at 60 Hz (never 1-hour!)
SHELL_SLUG_REGEX: re.Pattern[str] = re.compile(r"^[a-z0-9_]{1,64}$")

# Custom Human Trainer Sync constants ()
VALID_CONTROL_MODES: frozenset[str] = frozenset({"trainer", "synchro"})
ALLOWED_TRAINER_APPEARANCE_KEYS: frozenset[str] = frozenset(
    {
        "hair_style",
        "outfit_style",
        "colorway_id",
        "skin_tone_idx",
        "scanner_finish",
        "squad_species",
        "control_mode",
    }
)
TRAINER_STYLE_SLUG_REGEX: re.Pattern[str] = re.compile(r"^[a-z0-9][a-z0-9_\-]{0,31}$")
SPECIES_ID_REGEX: re.Pattern[str] = re.compile(r"^species_[a-z0-9_]{1,48}$")
MAX_SQUAD_SPECIES: int = 3
MAX_SKIN_TONE_IDX: int = 7

DEFAULT_TRAINER_APPEARANCE: dict[str, Any] = {
    "hair_style": "classic_short",
    "outfit_style": "street_jacket",
    "colorway_id": "soho_navy",
    "skin_tone_idx": 2,
    "scanner_finish": "leica_matte_black",
    "squad_species": [],
    "control_mode": "trainer",
}

# Shared-Room Co-Op World Boss Raid (12-13 m Object-DNA Kaiju Bosses + 2 Breakable Weakpoints)
BOSS_BASE_HP: int = 1200
BOSS_HP_PER_EXTRA_PEER: int = 450
BOSS_MAX_HP_CAP: int = 4800
BOSS_MAX_POISE: int = 400
BOSS_STAGGER_DURATION_S: float = 4.5
BOSS_COOP_CHAIN_WINDOW_S: float = 3.0
BOSS_MAX_CONTRIBUTORS: int = 32
BOSS_REWARD_XP: int = 150
BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT: int = 250
BOSS_DAMAGE_MIN: int = 1
BOSS_DAMAGE_MAX: int = 140
BOSS_POISE_DAMAGE_MAX: int = 80

# Live Room Server-Authoritative 1v1 Battle Court PvP (Demo Wow Moment)
PVP_CHALLENGE_TTL_S: float = 25.0
PVP_HP_MIN: int = 90
PVP_HP_MAX: int = 150
PVP_HP_MAX_AUTHENTIC: int = 240
PVP_DEFAULT_HP: int = 120
PVP_POISE_MIN: int = 65
PVP_POISE_MAX: int = 100
PVP_POISE_MAX_AUTHENTIC: int = 155
PVP_DEFAULT_POISE: int = 80
PVP_STAGGER_DURATION_S: float = 3.2
PVP_PRIME_DURATION_S: float = 6.5
PVP_DAMAGE_MIN: int = 1
PVP_DAMAGE_MAX: int = 38
PVP_POISE_DAMAGE_MAX: int = 34
PVP_DEFAULT_COURT_CENTER: tuple[float, float, float] = (0.0, 0.0, 12.0)
PVP_DEFAULT_COURT_RADIUS_M: float = 9.5
PVP_MAX_PENDING_CHALLENGES: int = 32
PVP_MAX_LEADERBOARD_ENTRIES: int = 64

# Plaza Ball: a shared kickabout on the city Battle Court. Positions are relative to the pitch centre,
# so the server needs no map data. Each client simulates the ball from the newest accepted kick.
BALL_REST_HEIGHT_M: float = 0.6
BALL_POS_LIMIT_M: float = 40.0
BALL_HEIGHT_LIMIT_M: float = 30.0
BALL_SPEED_LIMIT_MPS: float = 40.0
BALL_MAX_SCORERS: int = 64
BALL_TOP_SCORERS_SHOWN: int = 5
VALID_BALL_GOAL_SIDES: frozenset[str] = frozenset({"west", "east"})

_PVP_CHANNEL_TO_PRIME: dict[str, str] = {
    "Fluid": "Wet",
    "Thermal": "Heated",
    "Electric": "Charged",
    "Acoustic": "Resonant",
    "Optical": "Illuminated",
    "Kinetic": "Shaken",
}

_PVP_REACTION_TABLE: dict[tuple[str, str], tuple[str, float]] = {
    ("Wet", "Electric"): ("SUPERCONDUCT", 1.25),
    ("Charged", "Fluid"): ("SUPERCONDUCT", 1.25),
    ("Wet", "Thermal"): ("STEAM_BURST", 1.20),
    ("Heated", "Fluid"): ("STEAM_BURST", 1.20),
    ("Heated", "Acoustic"): ("RESONANCE_FLARE", 1.18),
    ("Resonant", "Thermal"): ("RESONANCE_FLARE", 1.18),
    ("Illuminated", "Electric"): ("PRISM_ARC", 1.20),
    ("Charged", "Optical"): ("PRISM_ARC", 1.20),
    ("Shaken", "Acoustic"): ("SHATTER_CHORD", 1.18),
    ("Resonant", "Kinetic"): ("SHATTER_CHORD", 1.18),
}

CITY_BOSS_PRESETS: dict[str, dict[str, Any]] = {
    "nyc_manhattan_lower": {
        "city_id": "nyc_manhattan_lower",
        "species_id": "boss_nyc_boiler_hydrant",
        "display_name": "BOILER-HYDRANT LEVIATHAN",
        "material_family": "metal_alloy",
        "height_m": 12.5,
        "position": [0.0, 0.0, 8.0],
        "weakpoints": [
            {"id": "steam_valve", "label": "Pressurized Brass Valve", "max_hp_ratio": 0.30},
            {"id": "boiler_core", "label": "Copper Boiler Core", "max_hp_ratio": 0.35},
        ],
    },
    "tokyo_shibuya": {
        "city_id": "tokyo_shibuya",
        "species_id": "boss_tokyo_jihanki_rex",
        "display_name": "JIHANKI-REX",
        "material_family": "optical_glass",
        "height_m": 12.8,
        "position": [0.0, 0.0, 6.0],
        "weakpoints": [
            {"id": "drink_bay", "label": "Chilled Drink Bay", "max_hp_ratio": 0.30},
            {"id": "coin_core", "label": "Backlit Coin Reactor", "max_hp_ratio": 0.35},
        ],
    },
    "london_soho": {
        "city_id": "london_soho",
        "species_id": "boss_london_chrono_box",
        "display_name": "CHRONO-BOX SOVEREIGN",
        "material_family": "metal_alloy",
        "height_m": 12.6,
        "position": [0.0, 0.0, 4.0],
        "weakpoints": [
            {"id": "opal_crown", "label": "Illuminated Opal Crown", "max_hp_ratio": 0.30},
            {"id": "clock_core", "label": "Westminster Gear Core", "max_hp_ratio": 0.35},
        ],
    },
    "seoul_hongdae": {
        "city_id": "seoul_hongdae",
        "species_id": "boss_seoul_ampstack_kaiju",
        "display_name": "AMPSTACK-KAIJU",
        "material_family": "wood_composite",
        "height_m": 13.0,
        "position": [0.0, 0.0, 6.0],
        "weakpoints": [
            {"id": "subwoofer", "label": "Dual Subwoofer Array", "max_hp_ratio": 0.30},
            {"id": "cassette_core", "label": "Spinning Cassette Core", "max_hp_ratio": 0.35},
        ],
    },
}
ALLOWED_BLUEPRINT_TOP_KEYS: frozenset[str] = frozenset(
    {
        "schema_version",
        "specimen_id",
        "species_id",
        "display_name",
        "taxonomy",
        "morphology",
        "shader_uniforms",
        "combat_budget",
        "abilities",
        "personal_identity",
        "origin_swatch_card",
        "enrichment",
        "discovery_meta",
    }
)


# ---------------------------------------------------------------------------
# Helpers & Sanitizers
# ---------------------------------------------------------------------------


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def _server_time_ms() -> int:
    return int(time.time() * 1000)


def _finite_float(val: Any, default: float = 0.0, lo: float = -10_000.0, hi: float = 10_000.0) -> float:
    try:
        f = float(val)
    except (TypeError, ValueError):
        return default
    if not math.isfinite(f):
        return default
    return max(lo, min(hi, f))


def _sanitize_vec3(raw: Any, default: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> list[float]:
    if isinstance(raw, (list, tuple)) and len(raw) >= 3:
        return [
            round(_finite_float(raw[0], default[0]), 4),
            round(_finite_float(raw[1], default[1]), 4),
            round(_finite_float(raw[2], default[2]), 4),
        ]
    return [default[0], default[1], default[2]]


def _sanitize_vec2(raw: Any, default: tuple[float, float] = (0.0, 0.0)) -> list[float]:
    if isinstance(raw, (list, tuple)) and len(raw) >= 2:
        return [
            round(_finite_float(raw[0], default[0], -200.0, 200.0), 4),
            round(_finite_float(raw[1], default[1], -200.0, 200.0), 4),
        ]
    return [default[0], default[1]]


def _sanitize_short_str(raw: Any, default: str, max_len: int = 64) -> str:
    if not isinstance(raw, str):
        return default
    cleaned = raw.strip()
    if not cleaned:
        return default
    return cleaned[:max_len]


def resolve_boss_preset(city_id: str | None) -> dict[str, Any]:
    """Resolve the authoritative Co-Op World Boss preset for a city/district identifier."""
    raw = (city_id or "").strip().lower()
    if raw == "tokyo_shibuya" or raw.startswith("tokyo"):
        return dict(CITY_BOSS_PRESETS["tokyo_shibuya"])
    if raw == "london_soho" or raw.startswith("london"):
        return dict(CITY_BOSS_PRESETS["london_soho"])
    if raw == "seoul_hongdae" or raw.startswith("seoul"):
        return dict(CITY_BOSS_PRESETS["seoul_hongdae"])
    preset = dict(CITY_BOSS_PRESETS["nyc_manhattan_lower"])
    if raw.startswith("nyc_") and SHELL_SLUG_REGEX.match(raw):
        preset["city_id"] = raw
    return preset


def compute_boss_max_hp(peer_count: int) -> int:
    """Scale Co-Op Raid boss HP gently with live room peer count (capped at 4800)."""
    extra = max(0, int(peer_count) - 1)
    return min(BOSS_MAX_HP_CAP, BOSS_BASE_HP + extra * BOSS_HP_PER_EXTRA_PEER)


def _parse_clamped_int(raw: Any, default: int, lo: int, hi: int) -> int:
    """Safely parse & clamp an untrusted JSON numeric value without ever raising OverflowError/ValueError."""
    if isinstance(raw, bool):
        return default
    if isinstance(raw, int):
        return max(lo, min(hi, raw))
    if isinstance(raw, float):
        if not math.isfinite(raw):
            return default
        if raw <= float(lo):
            return lo
        if raw >= float(hi):
            return hi
        return max(lo, min(hi, int(round(raw))))
    if isinstance(raw, str):
        cleaned = raw.strip()
        if not cleaned or len(cleaned) > 32:
            return default
        try:
            return max(lo, min(hi, int(cleaned)))
        except ValueError:
            try:
                f = float(cleaned)
                if math.isfinite(f):
                    if f <= float(lo):
                        return lo
                    if f >= float(hi):
                        return hi
                    return max(lo, min(hi, int(round(f))))
            except ValueError:
                pass
            return default
    return default


def _default_trainer_appearance() -> dict[str, Any]:
    return {
        **DEFAULT_TRAINER_APPEARANCE,
        "squad_species": [],
    }


def _sanitize_style_slug(raw: Any, default: str) -> str:
    if not isinstance(raw, str):
        return default
    cleaned = raw.strip().lower()
    if TRAINER_STYLE_SLUG_REGEX.match(cleaned):
        return cleaned
    return default


def sanitize_trainer_appearance(
    raw: Any,
    existing: dict[str, Any] | None = None,
) -> tuple[dict[str, Any] | None, str]:
    """Strictly sanitize an inbound custom human trainer appearance payload.

    Allowlists ONLY `hair_style`, `outfit_style`, `colorway_id`, `skin_tone_idx`,
    `scanner_finish`, `squad_species` (<=3 valid `species_*` strings), and
    `control_mode` (`trainer` | `synchro`), rejecting any forbidden image/blob fields.
    """
    if not isinstance(raw, dict):
        return None, "trainer_appearance must be a JSON object"
    for k, v in raw.items():
        if not isinstance(k, str):
            return None, "trainer_appearance keys must be strings"
        if k.strip().lower() in _FORBIDDEN_IMAGE_KEYS:
            return None, f"Forbidden raw image/blob field detected: {k!r}"
        if isinstance(v, str):
            low = v.lstrip().lower()
            if low.startswith("data:image/") or low.startswith("data:application/octet-stream"):
                return None, "Raw data-URI image payloads are strictly forbidden"

    base = dict(existing) if isinstance(existing, dict) else _default_trainer_appearance()
    clean: dict[str, Any] = {
        "hair_style": _sanitize_style_slug(
            raw.get("hair_style"), str(base.get("hair_style", DEFAULT_TRAINER_APPEARANCE["hair_style"]))
        ),
        "outfit_style": _sanitize_style_slug(
            raw.get("outfit_style"), str(base.get("outfit_style", DEFAULT_TRAINER_APPEARANCE["outfit_style"]))
        ),
        "colorway_id": _sanitize_style_slug(
            raw.get("colorway_id"), str(base.get("colorway_id", DEFAULT_TRAINER_APPEARANCE["colorway_id"]))
        ),
        "skin_tone_idx": _parse_clamped_int(
            raw.get("skin_tone_idx"),
            int(base.get("skin_tone_idx", DEFAULT_TRAINER_APPEARANCE["skin_tone_idx"])),
            0,
            MAX_SKIN_TONE_IDX,
        ),
        "scanner_finish": _sanitize_style_slug(
            raw.get("scanner_finish"),
            str(base.get("scanner_finish", DEFAULT_TRAINER_APPEARANCE["scanner_finish"])),
        ),
    }

    if "squad_species" in raw:
        raw_sq = raw.get("squad_species")
        if isinstance(raw_sq, list):
            clean_sq: list[str] = []
            for item in raw_sq:
                if len(clean_sq) >= MAX_SQUAD_SPECIES:
                    break
                if isinstance(item, str):
                    slug = item.strip().lower()
                    if SPECIES_ID_REGEX.match(slug):
                        clean_sq.append(slug)
            clean["squad_species"] = clean_sq
        else:
            clean["squad_species"] = list(base.get("squad_species", []))[:MAX_SQUAD_SPECIES]
    else:
        clean["squad_species"] = list(base.get("squad_species", []))[:MAX_SQUAD_SPECIES]

    prev_mode = str(base.get("control_mode", "trainer"))
    if prev_mode not in VALID_CONTROL_MODES:
        prev_mode = "trainer"
    raw_mode = raw.get("control_mode")
    if isinstance(raw_mode, str) and raw_mode.strip().lower() in VALID_CONTROL_MODES:
        clean["control_mode"] = raw_mode.strip().lower()
    else:
        clean["control_mode"] = prev_mode

    return clean, ""


def _sanitize_squad_positions(raw: Any) -> list[list[float]] | None:
    if not isinstance(raw, list):
        return None
    out: list[list[float]] = []
    for item in raw[:MAX_SQUAD_SPECIES]:
        out.append(_sanitize_vec3(item, (0.0, 0.0, 0.0)))
    return out


def _sanitize_nested_value(
    obj: Any,
    *,
    dict_depth: int = 0,
    list_depth: int = 0,
) -> tuple[Any, str | None]:
    """Recursively sanitize & bound nested blueprint containers ().

    Enforces:
      - dict nesting depth <= MAX_BLUEPRINT_NESTED_DEPTH (4: root=0..leaf-dict=3, scalars=4)
      - dict key count <= MAX_BLUEPRINT_DICT_KEYS (24) per dict
      - string keys <= MAX_BLUEPRINT_KEY_LEN (64), non-empty, no control chars, no forbidden image keys
      - list nesting depth <= 2, list length <= MAX_BLUEPRINT_LIST_LEN (64)
      - string length <= _MAX_BLUEPRINT_STRING_LEN (512), zero data:image / octet-stream URIs
      - finite numeric values only
    """
    if isinstance(obj, dict):
        if dict_depth >= MAX_BLUEPRINT_NESTED_DEPTH:
            return None, f"Blueprint nested dict depth exceeds maximum allowed depth ({MAX_BLUEPRINT_NESTED_DEPTH})"
        if len(obj) > MAX_BLUEPRINT_DICT_KEYS:
            return None, f"Blueprint object exceeds maximum key cap ({MAX_BLUEPRINT_DICT_KEYS} keys per dict)"
        clean_dict: dict[str, Any] = {}
        for k, v in obj.items():
            if not isinstance(k, str):
                return None, "Blueprint JSON keys must be strings"
            clean_k = k.strip()
            if not clean_k or len(clean_k) > MAX_BLUEPRINT_KEY_LEN:
                return None, f"Blueprint key length invalid (1..{MAX_BLUEPRINT_KEY_LEN} chars required)"
            if any(ord(ch) < 32 for ch in clean_k):
                return None, "Blueprint JSON keys must not contain control characters"
            if clean_k.lower() in _FORBIDDEN_IMAGE_KEYS:
                return None, f"Forbidden raw image/blob field detected: {k!r}"
            clean_v, err = _sanitize_nested_value(
                v,
                dict_depth=dict_depth + 1,
                list_depth=list_depth,
            )
            if err is not None:
                return None, err
            clean_dict[clean_k] = clean_v
        return clean_dict, None

    if isinstance(obj, list):
        if list_depth >= 2:
            return None, "Blueprint nested array depth exceeds maximum allowed depth"
        if len(obj) > MAX_BLUEPRINT_LIST_LEN:
            return None, f"Blueprint array exceeds maximum element cap ({MAX_BLUEPRINT_LIST_LEN})"
        clean_list: list[Any] = []
        for item in obj:
            clean_item, err = _sanitize_nested_value(
                item,
                dict_depth=dict_depth,
                list_depth=list_depth + 1,
            )
            if err is not None:
                return None, err
            clean_list.append(clean_item)
        return clean_list, None

    if isinstance(obj, str):
        low = obj.lstrip().lower()
        if low.startswith("data:image/") or low.startswith("data:application/octet-stream"):
            return None, "Raw data-URI image payloads are strictly forbidden in shared rooms"
        if len(obj) > _MAX_BLUEPRINT_STRING_LEN:
            return None, f"Blueprint string field exceeds max length ({_MAX_BLUEPRINT_STRING_LEN} chars)"
        return obj, None

    if obj is None or isinstance(obj, (bool, int)):
        return obj, None

    if isinstance(obj, float):
        if not math.isfinite(obj):
            return None, "Blueprint numeric fields must be finite"
        return obj, None

    return None, f"Unsupported blueprint value type: {type(obj).__name__}"


def _sanitize_blueprint_payload(bp: Any) -> tuple[dict[str, Any] | None, str]:
    """Strictly sanitize an inbound `scanmon.blueprint.v1` payload ().

    Validates top-level allowlist, recursive nested depth <= 4, max 24 keys per dict,
    bounded `enrichment` / `discovery_meta` sub-payload sizes, and zero raw image blobs.
    """
    if not isinstance(bp, dict):
        return None, "blueprint must be a JSON object"
    unknown_keys = [k for k in bp.keys() if not isinstance(k, str) or k not in ALLOWED_BLUEPRINT_TOP_KEYS]
    if unknown_keys:
        return None, f"blueprint contains disallowed top-level fields: {unknown_keys[:4]!r}"

    sanitized, err = _sanitize_nested_value(bp, dict_depth=0, list_depth=0)
    if err is not None or not isinstance(sanitized, dict):
        return None, err or "blueprint sanitization failed"

    # Bound optional metadata sections (`enrichment`, `discovery_meta`) tightly so nested
    # garbage cannot smuggle multi-kilobyte junk within the overall blueprint cap.
    for meta_key in ("enrichment", "discovery_meta"):
        meta_val = sanitized.get(meta_key)
        if meta_val is not None:
            if not isinstance(meta_val, dict):
                return None, f"blueprint.{meta_key} must be an object or null"
            meta_bytes = len(json.dumps(meta_val, separators=(",", ":")).encode("utf-8"))
            if meta_bytes > MAX_BLUEPRINT_META_BYTES:
                return (
                    None,
                    f"blueprint.{meta_key} exceeds max size ({MAX_BLUEPRINT_META_BYTES} bytes)",
                )

    return sanitized, ""


def _contains_forbidden_image_blob(obj: Any, depth: int = 0) -> str | None:
    """Recursively ensure no raw image / data-URI / giant base64 blob is smuggled inside JSON."""
    if depth > _MAX_BLUEPRINT_WALK_DEPTH:
        return "Blueprint JSON nesting exceeds maximum allowed depth"
    if isinstance(obj, dict):
        for k, v in obj.items():
            if not isinstance(k, str):
                return "Blueprint JSON keys must be strings"
            if k.strip().lower() in _FORBIDDEN_IMAGE_KEYS:
                return f"Forbidden raw image/blob field detected: {k!r}"
            err = _contains_forbidden_image_blob(v, depth + 1)
            if err is not None:
                return err
    elif isinstance(obj, list):
        if len(obj) > 256:
            return "Blueprint array exceeds maximum element cap"
        for item in obj:
            err = _contains_forbidden_image_blob(item, depth + 1)
            if err is not None:
                return err
    elif isinstance(obj, str):
        low = obj.lstrip().lower()
        if low.startswith("data:image/") or low.startswith("data:application/octet-stream"):
            return "Raw data-URI image payloads are strictly forbidden in shared rooms"
        if len(obj) > _MAX_BLUEPRINT_STRING_LEN:
            return f"Blueprint string field exceeds max length ({_MAX_BLUEPRINT_STRING_LEN} chars)"
    return None


def validate_blueprint_payload(bp: Any) -> tuple[bool, str]:
    """Validate an inbound `scanmon.blueprint.v1` dictionary for safe room broadcast."""
    if not isinstance(bp, dict):
        return False, "blueprint must be a JSON object"
    if bp.get("schema_version") != "scanmon.blueprint.v1":
        return False, "blueprint.schema_version must equal 'scanmon.blueprint.v1'"
    sanitized, sanitize_err = _sanitize_blueprint_payload(bp)
    if sanitized is None:
        return False, sanitize_err
    for req_key in ("species_id", "display_name", "taxonomy", "morphology", "shader_uniforms"):
        if req_key not in sanitized:
            return False, f"blueprint missing required field '{req_key}'"
    if not isinstance(sanitized.get("species_id"), str) or not sanitized["species_id"].strip():
        return False, "blueprint.species_id must be a non-empty string"
    if not isinstance(sanitized.get("display_name"), str) or not sanitized["display_name"].strip():
        return False, "blueprint.display_name must be a non-empty string"
    if not isinstance(sanitized.get("taxonomy"), dict):
        return False, "blueprint.taxonomy must be an object"
    if not isinstance(sanitized.get("morphology"), dict):
        return False, "blueprint.morphology must be an object"
    if not isinstance(sanitized.get("shader_uniforms"), dict):
        return False, "blueprint.shader_uniforms must be an object"

    # P0-1 Defense-in-Depth: strictly validate modular_parts shell:<slug> against path traversal
    parts = sanitized["morphology"].get("modular_parts")
    if parts is not None:
        if not isinstance(parts, dict):
            return False, "blueprint.morphology.modular_parts must be an object"
        for slot_k, part_val in parts.items():
            if not isinstance(part_val, str):
                return False, f"blueprint.morphology.modular_parts.{slot_k} must be a string"
            p_clean = part_val.strip()
            if p_clean.startswith("shell:"):
                slug = p_clean[6:].strip()
                if not SHELL_SLUG_REGEX.match(slug):
                    return False, f"Invalid dynamic shell slug {slug!r} in modular_parts.{slot_k}"

    blob_err = _contains_forbidden_image_blob(sanitized)
    if blob_err is not None:
        return False, blob_err
    serialized_len = len(json.dumps(sanitized, separators=(",", ":")).encode("utf-8"))
    if serialized_len > _MAX_BLUEPRINT_SERIALIZED_BYTES:
        return False, f"blueprint exceeds max size ({_MAX_BLUEPRINT_SERIALIZED_BYTES} bytes)"
    return True, ""


def detect_pioneer_badge(bp: dict[str, Any] | None, explicit_flag: bool | None = None) -> bool:
    """Detect whether a peer's creature carries an Compounding Species Pioneer / First-Discovery badge.

    Core starters also use sculpted `shell:` object-chassis meshes, so
    Pioneer status is derived strictly from taxonomy first-discovery metadata
    rather than the presence of a `shell:` modular part.
    """
    if explicit_flag is True:
        return True
    if not isinstance(bp, dict):
        return False
    tax = bp.get("taxonomy")
    if isinstance(tax, dict):
        tier = str(tax.get("discovery_rarity_tier", "")).lower()
        zone = str(tax.get("match_zone", "")).lower()
        if bool(tax.get("is_first_discovery", False)):
            return True
        if tier == "pioneer" or zone in {"first_discovery", "first_discovery_genesis", "novel_genesis"}:
            return True
    return False


# ---------------------------------------------------------------------------
# Pydantic REST Request Schemas
# ---------------------------------------------------------------------------


class CreateRoomRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    room_code: str | None = Field(
        default=None,
        description="Optional 4-char alphanumeric room code (e.g. 'NYC1'). Generated via CSPRNG if omitted.",
    )
    district: str = Field(
        default=DEFAULT_DISTRICT,
        min_length=2,
        max_length=48,
        description="Initial Manhattan world district identifier.",
    )


# ---------------------------------------------------------------------------
# Room Runtime State Models
# ---------------------------------------------------------------------------


@dataclass
class WorldPropOverride:
    """Synchronized shared world prop state (e.g. ruptured hydrant or active conductive puddle)."""

    prop_id: str
    reaction_kind: str
    pos: list[float]
    state: str
    ttl_ticks: int
    updated_by: str
    updated_at_ms: int
    expires_at_monotonic: float

    def remaining_ttl_ticks(self, now_mono: float | None = None) -> int:
        now = time.monotonic() if now_mono is None else now_mono
        rem_s = max(0.0, self.expires_at_monotonic - now)
        return int(round(rem_s * SIM_TICK_RATE_HZ))

    def is_expired(self, now_mono: float | None = None) -> bool:
        now = time.monotonic() if now_mono is None else now_mono
        return now >= self.expires_at_monotonic

    def to_snapshot_dict(self, now_mono: float | None = None) -> dict[str, Any]:
        return {
            "prop_id": self.prop_id,
            "reaction_kind": self.reaction_kind,
            "pos": list(self.pos),
            "state": self.state,
            "ttl_ticks": self.ttl_ticks,
            "remaining_ttl_ticks": self.remaining_ttl_ticks(now_mono),
            "updated_by": self.updated_by,
            "updated_at_ms": self.updated_at_ms,
        }


@dataclass
class RoomPeer:
    """Live connected player inside a SharedRoom."""

    player_id: str
    player_name: str
    websocket: WebSocket
    pos: list[float] = field(default_factory=lambda: [8.5, 0.05, -9.0])
    yaw: float = 0.0
    vel: list[float] = field(default_factory=lambda: [0.0, 0.0])
    anim_state: str = "Idle_Breath"
    coherence: float = 75.0
    poise: float = 74.0
    district: str = DEFAULT_DISTRICT
    blueprint: dict[str, Any] | None = None
    pioneer_badge: bool = False
    trainer_appearance: dict[str, Any] = field(default_factory=_default_trainer_appearance)
    control_mode: str = "trainer"
    squad_positions: list[list[float]] = field(default_factory=list)
    joined_utc: str = field(default_factory=_utc_now_iso)
    # Token bucket for rate-safe state_update broadcasting (~30 Hz sustained, burst 12)
    _rate_tokens: float = 12.0
    _rate_last_mono: float = field(default_factory=time.monotonic)
    # Per-channel token buckets preventing broadcast amplification on all event types ()
    _event_buckets: dict[str, tuple[float, float]] = field(default_factory=dict)

    def consume_state_broadcast_token(
        self,
        *,
        refill_per_sec: float = 30.0,
        burst: float = 12.0,
    ) -> bool:
        now = time.monotonic()
        elapsed = max(0.0, now - self._rate_last_mono)
        self._rate_last_mono = now
        self._rate_tokens = min(burst, self._rate_tokens + elapsed * refill_per_sec)
        if self._rate_tokens >= 1.0:
            self._rate_tokens -= 1.0
            return True
        return False

    def consume_event_token(
        self,
        bucket: str,
        *,
        refill_per_sec: float,
        burst: float,
    ) -> bool:
        now = time.monotonic()
        tokens, last_mono = self._event_buckets.get(bucket, (burst, now))
        elapsed = max(0.0, now - last_mono)
        tokens = min(burst, tokens + elapsed * refill_per_sec)
        if tokens >= 1.0:
            self._event_buckets[bucket] = (tokens - 1.0, now)
            return True
        self._event_buckets[bucket] = (tokens, now)
        return False

    @property
    def species_id(self) -> str:
        if isinstance(self.blueprint, dict):
            return str(self.blueprint.get("species_id", ""))
        return ""

    @property
    def species_name(self) -> str:
        if isinstance(self.blueprint, dict):
            return str(self.blueprint.get("display_name", ""))
        return ""

    @property
    def dominant_material(self) -> str:
        if isinstance(self.blueprint, dict):
            tax = self.blueprint.get("taxonomy")
            if isinstance(tax, dict):
                return str(tax.get("dominant_material", ""))
        return ""

    def to_summary_dict(self) -> dict[str, Any]:
        return {
            "player_id": self.player_id,
            "player_name": self.player_name,
            "species_id": self.species_id,
            "species_name": self.species_name,
            "dominant_material": self.dominant_material,
            "pioneer_badge": self.pioneer_badge,
            "control_mode": self.control_mode,
        }

    def to_full_dict(self) -> dict[str, Any]:
        return {
            "player_id": self.player_id,
            "player_name": self.player_name,
            "pos": list(self.pos),
            "yaw": self.yaw,
            "vel": list(self.vel),
            "anim_state": self.anim_state,
            "coherence": self.coherence,
            "poise": self.poise,
            "district": self.district,
            "blueprint": self.blueprint,
            "species_id": self.species_id,
            "species_name": self.species_name,
            "pioneer_badge": self.pioneer_badge,
            "trainer_appearance": {
                **self.trainer_appearance,
                "squad_species": list(self.trainer_appearance.get("squad_species", [])),
            },
            "control_mode": self.control_mode,
            "squad_positions": [list(p) for p in self.squad_positions],
            "joined_utc": self.joined_utc,
        }


@dataclass
class SharedBossState:
    """Room-authoritative state for a Towering 12-13 m Object-DNA Kaiju Co-Op Boss Raid."""

    active: bool = False
    boss_id: str = ""
    city_id: str = "nyc_manhattan_lower"
    species_id: str = "boss_nyc_boiler_hydrant"
    display_name: str = "BOILER-HYDRANT LEVIATHAN"
    material_family: str = "metal_alloy"
    height_m: float = 12.5
    position: list[float] = field(default_factory=lambda: [0.0, 0.0, 8.0])
    hp: int = 0
    max_hp: int = BOSS_BASE_HP
    poise: int = BOSS_MAX_POISE
    max_poise: int = BOSS_MAX_POISE
    staggered_until: float = 0.0
    weakpoints: list[dict[str, Any]] = field(default_factory=list)
    contributors: dict[str, int] = field(default_factory=dict)
    last_hit_ts: float = 0.0
    last_attacker_id: str = ""
    coop_chain_count: int = 0
    defeated_count: int = 0
    reward_xp: int = BOSS_REWARD_XP
    milestone_total_damage: int = 0
    milestone_weakpoints_broken: int = 0
    milestone_raider_ids: set[str] = field(default_factory=set)

    def is_staggered(self, now_mono: float | None = None) -> bool:
        now = time.monotonic() if now_mono is None else now_mono
        return self.active and self.staggered_until > now

    def stagger_remaining_s(self, now_mono: float | None = None) -> float:
        now = time.monotonic() if now_mono is None else now_mono
        if not self.active or self.staggered_until <= now:
            return 0.0
        return round(self.staggered_until - now, 3)

    def top_contributors(self, limit: int = 8) -> list[dict[str, Any]]:
        ranked = sorted(self.contributors.items(), key=lambda kv: (-kv[1], kv[0]))[:limit]
        return [{"callsign": callsign, "damage": dmg} for callsign, dmg in ranked]

    def community_milestone_dict(self, live_peer_count: int = 0) -> dict[str, Any]:
        return {
            "total_damage": self.milestone_total_damage,
            "weakpoints_broken": self.milestone_weakpoints_broken,
            "raids_cleared": self.defeated_count,
            "allies_count": max(int(live_peer_count), len(self.milestone_raider_ids)),
        }

    def to_summary_dict(
        self,
        now_mono: float | None = None,
        *,
        live_peer_count: int = 0,
    ) -> dict[str, Any]:
        now = time.monotonic() if now_mono is None else now_mono
        staggered = self.is_staggered(now)
        stagger_rem = self.stagger_remaining_s(now)
        return {
            "active": self.active,
            "boss_id": self.boss_id,
            "city_id": self.city_id,
            "species_id": self.species_id,
            "display_name": self.display_name,
            "material_family": self.material_family,
            "height_m": self.height_m,
            "position": list(self.position),
            "hp": self.hp,
            "max_hp": self.max_hp,
            "poise": self.poise,
            "max_poise": self.max_poise,
            "staggered": staggered,
            "stagger_remaining_s": stagger_rem,
            "staggered_until": round(self.staggered_until, 3),
            "weakpoints": [dict(wp) for wp in self.weakpoints],
            "community_milestone": self.community_milestone_dict(live_peer_count),
            "contributors": dict(self.contributors),
            "top_contributors": self.top_contributors(8),
            "last_hit_ts": round(self.last_hit_ts, 3),
            "last_attacker_id": self.last_attacker_id,
            "coop_chain_count": self.coop_chain_count,
            "defeated_count": self.defeated_count,
            "reward_xp": self.reward_xp,
        }


@dataclass
class PvPChallenge:
    """Pending 1v1 Battle Court challenge between two live room peers."""

    challenge_id: str
    challenger_id: str
    challenger_name: str
    challenger_species: str
    target_id: str
    target_name: str
    city_id: str
    court_center: list[float]
    court_radius_m: float
    created_ms: int
    expires_at_mono: float
    normalized_bracket: bool = False

    def is_expired(self, now_mono: float | None = None) -> bool:
        now = time.monotonic() if now_mono is None else now_mono
        return now >= self.expires_at_mono

    def to_dict(self, now_mono: float | None = None) -> dict[str, Any]:
        now = time.monotonic() if now_mono is None else now_mono
        rem_s = max(0.0, self.expires_at_mono - now)
        return {
            "challenge_id": self.challenge_id,
            "challenger_id": self.challenger_id,
            "challenger_name": self.challenger_name,
            "challenger_species": self.challenger_species,
            "target_id": self.target_id,
            "target_name": self.target_name,
            "city_id": self.city_id,
            "court_center": list(self.court_center),
            "court_radius_m": round(self.court_radius_m, 2),
            "created_ms": self.created_ms,
            "expires_in_s": round(rem_s, 2),
            "normalized_bracket": self.normalized_bracket,
        }


@dataclass
class PvPFighterState:
    """Server-authoritative fighter stats inside an active Battle Court PvP match."""

    player_id: str
    player_name: str
    species_id: str
    species_name: str
    hp: int
    hp_max: int
    poise: int
    poise_max: int
    corner_pos: list[float]
    staggered_until_mono: float = 0.0
    primed_tag: str = ""
    primed_until_mono: float = 0.0
    hits_landed: int = 0
    damage_dealt: int = 0
    last_move: str = ""
    rarity_tier: str = "uncommon"
    evolution_stage: int = 1
    attack_power_mult: float = 1.0

    def is_staggered(self, now_mono: float) -> bool:
        return self.staggered_until_mono > now_mono

    def active_primed_tag(self, now_mono: float) -> str:
        if self.primed_tag and self.primed_until_mono > now_mono:
            return self.primed_tag
        return ""

    def to_dict(self, now_mono: float) -> dict[str, Any]:
        staggered = self.is_staggered(now_mono)
        stagger_rem = round(max(0.0, self.staggered_until_mono - now_mono), 2) if staggered else 0.0
        tag = self.active_primed_tag(now_mono)
        return {
            "player_id": self.player_id,
            "player_name": self.player_name,
            "species_id": self.species_id,
            "species_name": self.species_name,
            "hp": self.hp,
            "hp_max": self.hp_max,
            "poise": self.poise,
            "poise_max": self.poise_max,
            "staggered": staggered,
            "stagger_remaining_s": stagger_rem,
            "primed_tag": tag,
            "corner_pos": list(self.corner_pos),
            "hits_landed": self.hits_landed,
            "damage_dealt": self.damage_dealt,
            "last_move": self.last_move,
            "rarity_tier": self.rarity_tier,
            "evolution_stage": self.evolution_stage,
        }


@dataclass
class PvPMatchState:
    """Server-authoritative active 1v1 Battle Court duel inside a SharedRoom."""

    match_id: str
    city_id: str
    court_center: list[float]
    court_radius_m: float
    started_ms: int
    started_mono: float
    fighter_a: PvPFighterState
    fighter_b: PvPFighterState
    turn_seq: int = 0
    last_event: dict[str, Any] | None = None
    normalized_bracket: bool = False

    def get_pair_for_attacker(self, attacker_id: str) -> tuple[PvPFighterState, PvPFighterState] | None:
        if self.fighter_a.player_id == attacker_id:
            return self.fighter_a, self.fighter_b
        if self.fighter_b.player_id == attacker_id:
            return self.fighter_b, self.fighter_a
        return None

    def involves_player(self, player_id: str) -> bool:
        return self.fighter_a.player_id == player_id or self.fighter_b.player_id == player_id

    def to_dict(self, now_mono: float | None = None) -> dict[str, Any]:
        now = time.monotonic() if now_mono is None else now_mono
        return {
            "match_id": self.match_id,
            "city_id": self.city_id,
            "court_center": list(self.court_center),
            "court_radius_m": round(self.court_radius_m, 2),
            "started_ms": self.started_ms,
            "elapsed_s": round(max(0.0, now - self.started_mono), 2),
            "turn_seq": self.turn_seq,
            "fighter_a": self.fighter_a.to_dict(now),
            "fighter_b": self.fighter_b.to_dict(now),
            "last_event": dict(self.last_event) if isinstance(self.last_event, dict) else None,
            "normalized_bracket": self.normalized_bracket,
        }


@dataclass
class PvPLeaderboardEntry:
    """Per-room live PvP Win/Loss/KO Streak tally."""

    player_id: str
    player_name: str
    species_name: str = ""
    wins: int = 0
    losses: int = 0
    ko_streak: int = 0
    best_streak: int = 0

    def to_dict(self) -> dict[str, Any]:
        return {
            "player_id": self.player_id,
            "player_name": self.player_name,
            "species_name": self.species_name,
            "wins": self.wins,
            "losses": self.losses,
            "ko_streak": self.ko_streak,
            "best_streak": self.best_streak,
        }


@dataclass
class SharedBallState:
    """Room state for the Plaza Ball: the newest accepted kick and the goal tally."""

    seq: int = 0
    pos: list[float] = field(default_factory=lambda: [0.0, BALL_REST_HEIGHT_M, 0.0])
    vel: list[float] = field(default_factory=lambda: [0.0, 0.0, 0.0])
    kicker_id: str = ""
    kicker_name: str = ""
    kicked_at_ms: int = field(default_factory=_server_time_ms)
    total_goals: int = 0
    goals: dict[str, int] = field(default_factory=dict)
    scorer_names: dict[str, str] = field(default_factory=dict)

    def place_at_centre(self, now_ms: int | None = None) -> None:
        self.seq += 1
        self.pos = [0.0, BALL_REST_HEIGHT_M, 0.0]
        self.vel = [0.0, 0.0, 0.0]
        self.kicker_id = ""
        self.kicker_name = ""
        self.kicked_at_ms = _server_time_ms() if now_ms is None else now_ms

    def credit_goal(self, player_id: str, player_name: str) -> int:
        if player_id not in self.goals and len(self.goals) >= BALL_MAX_SCORERS:
            # Keep the table bounded: drop the lowest scorer to make room.
            lowest = min(self.goals.items(), key=lambda kv: kv[1])[0]
            self.goals.pop(lowest, None)
            self.scorer_names.pop(lowest, None)
        self.goals[player_id] = self.goals.get(player_id, 0) + 1
        self.scorer_names[player_id] = player_name
        self.total_goals += 1
        return self.goals[player_id]

    def top_scorers(self, limit: int = BALL_TOP_SCORERS_SHOWN) -> list[dict[str, Any]]:
        ranked = sorted(
            self.goals.items(),
            key=lambda kv: (-kv[1], self.scorer_names.get(kv[0], "").lower()),
        )[:limit]
        return [
            {"player_id": pid, "player_name": self.scorer_names.get(pid, "Player"), "goals": goals}
            for pid, goals in ranked
        ]

    def to_summary_dict(self, now_ms: int | None = None) -> dict[str, Any]:
        now = _server_time_ms() if now_ms is None else now_ms
        return {
            "seq": self.seq,
            "pos": list(self.pos),
            "vel": list(self.vel),
            "kicker_id": self.kicker_id,
            "kicker_name": self.kicker_name,
            "age_ms": max(0, now - self.kicked_at_ms),
            "total_goals": self.total_goals,
            "top_scorers": self.top_scorers(),
        }


@dataclass
class SharedRoom:
    """Authoritative in-memory state for a single 4-character multiplayer room."""

    room_code: str
    district: str = DEFAULT_DISTRICT
    created_utc: str = field(default_factory=_utc_now_iso)
    created_monotonic: float = field(default_factory=time.monotonic)
    peers: dict[str, RoomPeer] = field(default_factory=dict)
    world_prop_overrides: dict[str, WorldPropOverride] = field(default_factory=dict)
    boss: SharedBossState = field(default_factory=SharedBossState)
    pending_pvp_challenges: dict[str, PvPChallenge] = field(default_factory=dict)
    active_pvp_match: PvPMatchState | None = None
    pvp_leaderboard: dict[str, PvPLeaderboardEntry] = field(default_factory=dict)
    ball: SharedBallState = field(default_factory=SharedBallState)
    shared_event_count: int = 0
    empty_since_monotonic: float | None = None

    def prune_expired_pvp_challenges(self, now_mono: float | None = None) -> None:
        now = time.monotonic() if now_mono is None else now_mono
        expired = [
            cid
            for cid, ch in self.pending_pvp_challenges.items()
            if ch.is_expired(now)
            or ch.challenger_id not in self.peers
            or ch.target_id not in self.peers
        ]
        for cid in expired:
            self.pending_pvp_challenges.pop(cid, None)

    def pending_pvp_challenges_list(self, now_mono: float | None = None) -> list[dict[str, Any]]:
        now = time.monotonic() if now_mono is None else now_mono
        self.prune_expired_pvp_challenges(now)
        return [ch.to_dict(now) for ch in self.pending_pvp_challenges.values()]

    def pvp_leaderboard_list(self, limit: int = 12) -> list[dict[str, Any]]:
        ranked = sorted(
            self.pvp_leaderboard.values(),
            key=lambda e: (-e.wins, -e.ko_streak, e.losses, e.player_name.lower()),
        )[:limit]
        return [entry.to_dict() for entry in ranked]

    def prune_expired_props(self, now_mono: float | None = None) -> None:
        now = time.monotonic() if now_mono is None else now_mono
        expired_ids = [
            pid for pid, prop in self.world_prop_overrides.items() if prop.is_expired(now)
        ]
        for pid in expired_ids:
            self.world_prop_overrides.pop(pid, None)

    def active_prop_overrides_dict(self, now_mono: float | None = None) -> dict[str, dict[str, Any]]:
        now = time.monotonic() if now_mono is None else now_mono
        self.prune_expired_props(now)
        return {
            pid: prop.to_snapshot_dict(now)
            for pid, prop in self.world_prop_overrides.items()
        }

    def to_list_entry(self) -> dict[str, Any]:
        now = time.monotonic()
        return {
            "room_code": self.room_code,
            "district": self.district,
            "player_count": len(self.peers),
            "max_players": MAX_PLAYERS_PER_ROOM,
            "players": [peer.to_summary_dict() for peer in self.peers.values()],
            "boss": self.boss.to_summary_dict(now, live_peer_count=len(self.peers)),
            "active_pvp_match": self.active_pvp_match.to_dict(now) if self.active_pvp_match else None,
            "pvp_leaderboard": self.pvp_leaderboard_list(8),
            "shared_event_count": self.shared_event_count,
            "ws_path": f"/v1/rooms/{self.room_code}/ws",
            "created_utc": self.created_utc,
        }

    def to_detail_dict(self) -> dict[str, Any]:
        now = time.monotonic()
        active_bps: dict[str, dict[str, Any]] = {
            pid: peer.blueprint
            for pid, peer in self.peers.items()
            if isinstance(peer.blueprint, dict)
        }
        return {
            "schema_version": "scanmon.room_detail.v1",
            "room_code": self.room_code,
            "district": self.district,
            "player_count": len(self.peers),
            "max_players": MAX_PLAYERS_PER_ROOM,
            "shared_event_count": self.shared_event_count,
            "ws_path": f"/v1/rooms/{self.room_code}/ws",
            "created_utc": self.created_utc,
            "players": [peer.to_full_dict() for peer in self.peers.values()],
            "active_blueprints": active_bps,
            "world_prop_overrides": self.active_prop_overrides_dict(now),
            "boss": self.boss.to_summary_dict(now, live_peer_count=len(self.peers)),
            "active_pvp_match": self.active_pvp_match.to_dict(now) if self.active_pvp_match else None,
            "pending_pvp_challenges": self.pending_pvp_challenges_list(now),
            "pvp_leaderboard": self.pvp_leaderboard_list(12),
        }

