#!/usr/bin/env python3
"""A local stand-in for the Anthropic Messages API, for load tests that must cost nothing.

It answers `POST /v1/messages` in the shape the gateway's providers use:
  - a photo reading (a request that carries an image) is streamed as server-sent events at the
    pace of the real model: a wait before the first byte, then the reply in small pieces;
  - a species design (text only) is answered in one piece after a long wait;
  - it can refuse with 429 and a `retry-after` header once a per-minute limit is used up
    (requests, input tokens or output tokens, counted per model like the real limits), answer
    529 for a share of requests, and break a share of streams off half way.

It never calls anything. Replies are canned: the same photo always gets the same answer.
Whether a photo shows a known or an unseen kind of object is decided from a hash of the image
data the gateway sends, so `load_scans.py --predict stub` can tell beforehand.

Run from `services/scanmon-gateway`:

  uv run python scripts/stub_model_server.py --port 8793 --unseen-share 0.2

`GET /_stats` reports what it has served; `POST /_reset` clears the counters and the limits.
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import math
import random
import re
import time
from collections.abc import AsyncIterator, Awaitable, Callable
from dataclasses import asdict, dataclass, field
from typing import Any

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, StreamingResponse

# Everyday things the gateway's starting species index has no species for.
UNSEEN_NOUNS: tuple[str, ...] = (
    "stapler", "umbrella", "harmonica", "toothbrush", "skateboard", "binoculars", "padlock",
    "corkscrew", "whisk", "thermos", "lantern", "hourglass", "typewriter", "kettle", "hairbrush",
    "flashlight", "screwdriver", "wrench", "hammer", "pliers", "scissors", "wallet", "backpack",
    "helmet", "glove", "sandal", "scarf", "necktie", "zipper", "candle", "matchbox", "ruler",
    "spatula", "ladle", "colander", "funnel", "tongs", "chopsticks", "thimble", "yoyo", "kite",
    "domino", "trophy", "medal", "whistle", "tambourine", "ukulele", "trumpet", "accordion",
    "kazoo", "calculator", "headphones", "microphone", "telescope", "thermometer", "magnet",
    "paintbrush", "crayon", "eraser", "envelope",
)  # fmt: skip

PHYSICAL_AXES: tuple[str, ...] = (
    "rigidity",
    "elasticity",
    "inertia_mass",
    "conductivity",
    "thermal_responsiveness",
    "optical_reflectivity",
    "acoustic_resonance",
)

# Token counts of one real call, for usage figures and for the per-minute limits.
VISION_CACHED_PROMPT_TOKENS = 3400
VISION_IMAGE_TOKENS = 784
VISION_OUTPUT_TOKENS = 610
GENESIS_CACHED_PROMPT_TOKENS = 2900
GENESIS_OUTPUT_TOKENS = 5600


# ---------------------------------------------------------------------------
# Pure parts (covered by tests/test_load_tools.py)
# ---------------------------------------------------------------------------


def image_fraction(image_b64: str, salt: str = "") -> float:
    """A fixed number in [0, 1) for the image data of a request."""
    digest = hashlib.sha256((salt + image_b64).encode("ascii", "replace")).hexdigest()
    return int(digest[:12], 16) / float(16**12)


def image_is_unseen_kind(image_b64: str, unseen_share: float) -> bool:
    """Whether this photo is answered as a kind of object the index does not have."""
    return unseen_share > 0.0 and image_fraction(image_b64) < unseen_share


def unseen_noun(image_b64: str, unseen_kinds: int) -> str:
    """Which unseen kind this photo shows; `unseen_kinds` is how many different ones exist."""
    count = max(1, min(len(UNSEEN_NOUNS), unseen_kinds))
    return UNSEEN_NOUNS[int(image_fraction(image_b64, "kind:") * count) % count]


def parse_known_kinds(prompt_text: str) -> list[tuple[str, str]]:
    """The `key = words` lines the gateway lists under `known_kinds` in its prompt."""
    out: list[tuple[str, str]] = []
    in_list = False
    for line in prompt_text.splitlines():
        if line.startswith("known_kinds"):
            in_list = True
            continue
        if not in_list:
            continue
        key, sep, words = line.partition(" = ")
        if not sep or not re.fullmatch(r"[a-z0-9_]+", key):
            break
        out.append((key, words.strip()))
    return out


def vision_wire_reply(known_kind: str, label: str) -> dict[str, Any]:
    """A photo reading in the gateway's compact reply format."""
    return {
        "safety_verdict": "safe",
        "ip_risk_level": "none",
        "screen_recapture_risk": 0.04,
        "object_category_generic": label,
        "known_kind": known_kind,
        "topology_tags": ["hollow_vessel", "looped_handle"],
        "specular_proxy": 0.58,
        "micro_roughness_proxy": 0.36,
        "translucency_class": "opaque",
        "patina_wear_cues": ["surface_scratches"],
        "pattern_kind": "speckled",
        "estimated_longest_axis_cm": 12.0,
        "material_family_dist": {
            "ceramic_mineral": 0.86,
            "metal_alloy": 0.03,
            "glass_crystalline": 0.04,
            "polymer_plastic": 0.03,
            "elastomer_rubber": 0.01,
            "organic_fibrous": 0.01,
            "composite_hybrid": 0.02,
        },
        "physical_axes": {axis: {"v": 0.62, "c": 0.8, "e": "seen"} for axis in PHYSICAL_AXES},
        "unknown_flags": [],
    }


def choose_vision_reply(
    image_b64: str, prompt_text: str, *, unseen_share: float, unseen_kinds: int
) -> dict[str, Any]:
    """The canned reading for one photo: a kind from the gateway's own list, or an unseen one.

    An unseen kind that has meanwhile entered the list (someone discovered it) is picked from
    the list, as the real model would.
    """
    listing = parse_known_kinds(prompt_text)
    if image_is_unseen_kind(image_b64, unseen_share):
        noun = unseen_noun(image_b64, unseen_kinds)
        for key, words in listing:
            if noun == key or noun in words.split():
                return vision_wire_reply(key, noun)
        return vision_wire_reply("none", noun)
    if not listing:
        return vision_wire_reply("none", "glazed stoneware coffee mug")
    key, words = listing[int(image_fraction(image_b64, "known:") * len(listing)) % len(listing)]
    return vision_wire_reply(key, " ".join(words.split()[:3]) or key.replace("_", " "))


def genesis_wire_reply(archetype_key: str) -> dict[str, Any]:
    """A species design in the gateway's compact reply format, named after the kind of object."""
    slug = re.sub(r"[^a-z0-9]+", "_", archetype_key.lower()).strip("_")[:24] or "thing"
    title = slug.replace("_", " ").title().replace(" ", "")

    def ability(slot: str, name: str, channel: str, second: str, nums: list[int]) -> dict[str, Any]:
        return {
            "slot": slot,
            "display_name": f"{title} {name}"[:40],
            "primary_channel": channel,
            "secondary_channel": second,
            "targeting_mode": "melee_arc",
            "primary_primitive": "Impulse",
            "secondary_primitive": "Impulse",
            "surface_tag": "NONE",
            "bypass_channel": "Thermal",
            "visual_audio_cues": ["shell_charge_glint", "object_chime"],
            "nums": nums,
        }

    return {
        "species_slug": f"stub_{slug}",
        "display_name": f"{title}ling"[:36],
        "taxonomic_order": f"order_{slug}",
        "rig_archetype": "biped_hopper",
        "chassis_form": "ARTICULON",
        "passive_id": f"passive_{slug}_resonance",
        "base_stats_5": [70, 70, 70, 70, 70],
        "object_to_anatomy_mapping": {
            "source_object_archetype": archetype_key[:80],
            "torso_shell": f"A rigid shell shaped like the body of a {archetype_key}.",
            "head_crest": f"A crest that repeats the top edge of a {archetype_key}.",
            "limbs_locomotion": "Short jointed legs that hop.",
            "tail_appendage": "A small counterweight tail.",
            "material_contrast": "Matte body against polished trim.",
        },
        "shell_spec": {
            "archetype_motif": "generic_sculpted_carapace",
            "crest_style": "sculpted_ridge_crest",
            "specular_zone": "polished_trim",
            "scales_whd_bevel": [1.0, 1.0, 1.0, 0.14],
            "colors_rgb_9": [0.28, 0.34, 0.42, 0.78, 0.76, 0.72, 0.84, 0.54, 0.22],
            "detail_note": f"Stand-in design for a {archetype_key}; made by the load test model stub.",
            "torso_parts": [],
            "crest_parts": [],
        },
        "abilities": [
            ability("basic", "Tap", "Kinetic", "Kinetic", [2600, 10, 12, 45, 3300, 1500]),
            ability("core_1", "Press", "Kinetic", "Acoustic", [6500, 16, 14, 150, 2100, 2400]),
            ability("core_2", "Turn", "Acoustic", "Kinetic", [4500, 12, 14, 155, 1900, 2200]),
            ability("signature", "Crash", "Kinetic", "Acoustic", [7200, 24, 18, 270, 4600, 2800]),
        ],
        "lore_tagline_and_notes": [
            f"Born from a {archetype_key}.",
            "A stand-in species written by the load test model stub, not by a model.",
        ],
        "counterplay_tips": [
            "Step back during its long signature wind up.",
            "Strike after its recovery, when it cannot dodge.",
        ],
    }


def stream_events(
    text: str, *, message_id: str, usage: dict[str, int], chunk_chars: int = 24
) -> list[dict[str, Any]]:
    """The server-sent events of one streamed text reply, in order."""
    start_usage = {k: v for k, v in usage.items() if k != "output_tokens"}
    start_usage["output_tokens"] = 1
    events: list[dict[str, Any]] = [
        {
            "type": "message_start",
            "message": {
                "id": message_id,
                "type": "message",
                "role": "assistant",
                "content": [],
                "usage": start_usage,
            },
        },
        {"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}},
    ]
    step = max(1, chunk_chars)
    for i in range(0, len(text), step):
        events.append(
            {
                "type": "content_block_delta",
                "index": 0,
                "delta": {"type": "text_delta", "text": text[i : i + step]},
            }
        )
    events += [
        {"type": "content_block_stop", "index": 0},
        {
            "type": "message_delta",
            "delta": {"stop_reason": "end_turn", "stop_sequence": None},
            "usage": {"output_tokens": usage.get("output_tokens", 0)},
        },
        {"type": "message_stop"},
    ]
    return events


def encode_sse(event: dict[str, Any]) -> bytes:
    return f"event: {event['type']}\ndata: {json.dumps(event)}\n\n".encode("utf-8")


class TokenBucket:
    """A per-minute limit that refills steadily, the way the real limits do.

    `take` returns 0.0 when the amount fits, else the seconds until it would.
    A limit of zero means no limit.
    """

    def __init__(self, per_minute: float, now: float = 0.0) -> None:
        self.per_minute = float(per_minute)
        self._level = float(per_minute)
        self._at = now

    def _refill(self, now: float) -> None:
        if now > self._at:
            self._level = min(self.per_minute, self._level + (now - self._at) * self.per_minute / 60.0)
            self._at = now

    def wait_for(self, amount: float, now: float) -> float:
        if self.per_minute <= 0.0:
            return 0.0
        self._refill(now)
        need = min(float(amount), self.per_minute)
        if self._level >= need:
            return 0.0
        return (need - self._level) * 60.0 / self.per_minute

    def take(self, amount: float, now: float) -> None:
        if self.per_minute > 0.0:
            self._refill(now)
            self._level -= min(float(amount), self.per_minute)


@dataclass(frozen=True, slots=True)
class ModelLimits:
    """Per-minute limits for one model; zero means no limit."""

    rpm: float = 0.0
    itpm: float = 0.0
    otpm: float = 0.0


class LimitBook:
    """The three buckets of one model. A request must fit all three or it is refused whole."""

    def __init__(self, limits: ModelLimits, now: float = 0.0) -> None:
        self.limits = limits
        self._buckets = {
            "requests": TokenBucket(limits.rpm, now),
            "input_tokens": TokenBucket(limits.itpm, now),
            "output_tokens": TokenBucket(limits.otpm, now),
        }

    def admit(self, input_tokens: int, output_tokens: int, now: float) -> tuple[float, str]:
        """(0.0, "") when admitted, else (seconds to wait, which limit refused it)."""
        amounts = {"requests": 1, "input_tokens": input_tokens, "output_tokens": output_tokens}
        worst, name = 0.0, ""
        for key, bucket in self._buckets.items():
            wait = bucket.wait_for(amounts[key], now)
            if wait > worst:
                worst, name = wait, key
        if worst > 0.0:
            return worst, name
        for key, bucket in self._buckets.items():
            bucket.take(amounts[key], now)
        return 0.0, ""


def model_family(model_id: str) -> str:
    lowered = model_id.lower()
    for family in ("haiku", "opus", "sonnet"):
        if family in lowered:
            return family
    return "other"


@dataclass(slots=True)
class StubSettings:
    """How the stand-in behaves. Times are seconds."""

    unseen_share: float = 0.2
    unseen_kinds: int = 60
    vision_first_byte_s: float = 1.2
    vision_total_s: float = 3.8
    genesis_total_s: float = 42.0
    jitter: float = 0.15
    overloaded_share: float = 0.0
    cut_stream_share: float = 0.0
    count_cached_input: bool = False
    limits: dict[str, ModelLimits] = field(default_factory=dict)
    seed: int = 7


@dataclass(slots=True)
class StubStats:
    requests: int = 0
    vision_ok: int = 0
    genesis_ok: int = 0
    refused_429: int = 0
    refused_529: int = 0
    streams_cut: int = 0
    in_flight: int = 0
    peak_in_flight: int = 0
    input_tokens: int = 0
    output_tokens: int = 0
    refused_by_limit: dict[str, int] = field(default_factory=dict)
    genesis_kinds: dict[str, int] = field(default_factory=dict)


def request_shape(body: dict[str, Any]) -> tuple[str, str, str]:
    """(kind, image data, user text) of a Messages request: kind is "vision" or "genesis"."""
    image_b64, texts = "", []
    for message in body.get("messages") or []:
        content = message.get("content")
        if isinstance(content, str):
            texts.append(content)
            continue
        for block in content or []:
            if not isinstance(block, dict):
                continue
            if block.get("type") == "image":
                image_b64 = str((block.get("source") or {}).get("data") or "")
            elif block.get("type") == "text":
                texts.append(str(block.get("text") or ""))
    return ("vision" if image_b64 else "genesis"), image_b64, "\n".join(texts)


def archetype_key_from_prompt(user_text: str) -> str:
    found = re.search(r'"object_archetype_key":\s*"([^"]+)"', user_text)
    return found.group(1) if found else "thing"


# ---------------------------------------------------------------------------
# The server
# ---------------------------------------------------------------------------


def create_stub_app(
    settings: StubSettings | None = None,
    *,
    clock: Callable[[], float] = time.monotonic,
    sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
) -> FastAPI:
    """The stand-in as an ASGI app. `clock` and `sleep` can be replaced in tests."""
    cfg = settings or StubSettings()
    rng = random.Random(cfg.seed)
    app = FastAPI(title="SCANMON model stand-in", docs_url=None, redoc_url=None)
    state: dict[str, Any] = {"stats": StubStats(), "books": {}, "serial": 0}
    app.state.stub = state
    app.state.settings = cfg

    def book_for(family: str) -> LimitBook | None:
        limits = cfg.limits.get(family)
        if limits is None:
            return None
        if family not in state["books"]:
            state["books"][family] = LimitBook(limits, clock())
        return state["books"][family]

    def jittered(seconds: float) -> float:
        return max(0.0, seconds * (1.0 + cfg.jitter * (2.0 * rng.random() - 1.0)))

    def error(status: int, kind: str, message: str, headers: dict[str, str] | None = None) -> Any:
        return JSONResponse(
            status_code=status,
            content={"type": "error", "error": {"type": kind, "message": message}},
            headers=headers,
        )

    @app.get("/_stats")
    async def stats() -> dict[str, Any]:
        return asdict(state["stats"])

    @app.post("/_reset")
    async def reset() -> dict[str, Any]:
        state["stats"] = StubStats()
        state["books"] = {}
        return {"reset": True}

    @app.post("/v1/messages")
    async def messages(request: Request) -> Any:
        stats: StubStats = state["stats"]
        stats.requests += 1
        try:
            body = await request.json()
        except ValueError:
            return error(400, "invalid_request_error", "body is not JSON")
        if not request.headers.get("x-api-key"):
            return error(401, "authentication_error", "x-api-key header is required")
        model_id = str(body.get("model") or "")
        kind, image_b64, user_text = request_shape(body)

        if kind == "vision":
            cached, fresh_in, out_tokens = (
                VISION_CACHED_PROMPT_TOKENS,
                VISION_IMAGE_TOKENS + len(user_text) // 4,
                VISION_OUTPUT_TOKENS,
            )
        else:
            cached, fresh_in, out_tokens = (
                GENESIS_CACHED_PROMPT_TOKENS,
                len(user_text) // 4,
                GENESIS_OUTPUT_TOKENS,
            )
        counted_in = fresh_in + (cached if cfg.count_cached_input else 0)

        book = book_for(model_family(model_id))
        if book is not None:
            wait, limit_name = book.admit(counted_in, out_tokens, clock())
            if wait > 0.0:
                stats.refused_429 += 1
                stats.refused_by_limit[limit_name] = stats.refused_by_limit.get(limit_name, 0) + 1
                return error(
                    429,
                    "rate_limit_error",
                    f"This request would exceed the rate limit for {limit_name} per minute.",
                    {"retry-after": str(max(1, math.ceil(wait)))},
                )
        if cfg.overloaded_share > 0.0 and rng.random() < cfg.overloaded_share:
            stats.refused_529 += 1
            return error(529, "overloaded_error", "Overloaded")

        state["serial"] += 1
        message_id = f"msg_stub_{state['serial']:06d}"
        usage = {
            "input_tokens": fresh_in,
            "cache_read_input_tokens": cached,
            "cache_creation_input_tokens": 0,
            "output_tokens": out_tokens,
        }
        stats.input_tokens += fresh_in
        stats.output_tokens += out_tokens
        stats.in_flight += 1
        stats.peak_in_flight = max(stats.peak_in_flight, stats.in_flight)

        if kind == "genesis":
            key = archetype_key_from_prompt(user_text)
            stats.genesis_kinds[key] = stats.genesis_kinds.get(key, 0) + 1
            try:
                await sleep(jittered(cfg.genesis_total_s))
            finally:
                stats.in_flight -= 1
            stats.genesis_ok += 1
            return JSONResponse(
                {
                    "id": message_id,
                    "type": "message",
                    "role": "assistant",
                    "model": model_id,
                    "content": [{"type": "text", "text": json.dumps(genesis_wire_reply(key))}],
                    "stop_reason": "end_turn",
                    "stop_sequence": None,
                    "usage": usage,
                }
            )

        reply = choose_vision_reply(
            image_b64, user_text, unseen_share=cfg.unseen_share, unseen_kinds=cfg.unseen_kinds
        )
        text = json.dumps(reply)
        if not body.get("stream"):
            try:
                await sleep(jittered(cfg.vision_total_s))
            finally:
                stats.in_flight -= 1
            stats.vision_ok += 1
            return JSONResponse(
                {
                    "id": message_id,
                    "type": "message",
                    "role": "assistant",
                    "model": model_id,
                    "content": [{"type": "text", "text": text}],
                    "stop_reason": "end_turn",
                    "stop_sequence": None,
                    "usage": usage,
                }
            )

        events = stream_events(text, message_id=message_id, usage=usage)
        first_byte = jittered(cfg.vision_first_byte_s)
        writing = max(0.0, jittered(cfg.vision_total_s) - first_byte)
        cut_at = len(events) // 2 if rng.random() < cfg.cut_stream_share else None

        async def body_iter() -> AsyncIterator[bytes]:
            try:
                await sleep(first_byte)
                pause = writing / max(1, len(events) - 1)
                for index, event in enumerate(events):
                    if cut_at is not None and index >= cut_at:
                        stats.streams_cut += 1
                        return
                    yield encode_sse(event)
                    if index < len(events) - 1:
                        await sleep(pause)
                stats.vision_ok += 1
            finally:
                stats.in_flight -= 1

        return StreamingResponse(body_iter(), media_type="text/event-stream")

    return app


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="Local stand-in for the Anthropic Messages API.")
    p.add_argument("--port", type=int, default=8793)
    p.add_argument("--unseen-share", type=float, default=0.2, help="share of photos of an unseen kind")
    p.add_argument("--unseen-kinds", type=int, default=60, help="how many different unseen kinds exist")
    p.add_argument("--vision-first-byte", type=float, default=1.2, help="seconds before a reading starts")
    p.add_argument("--vision-seconds", type=float, default=3.8, help="seconds for a whole photo reading")
    p.add_argument("--genesis-seconds", type=float, default=42.0, help="seconds for a species design")
    p.add_argument("--jitter", type=float, default=0.15, help="each time varies by this share either way")
    p.add_argument("--overloaded-share", type=float, default=0.0, help="share of requests answered 529")
    p.add_argument("--cut-stream-share", type=float, default=0.0, help="share of streams broken off")
    p.add_argument("--count-cached-input", action="store_true", help="count cached prompt tokens against the input limit")
    for family in ("haiku", "opus"):
        p.add_argument(f"--{family}-rpm", type=float, default=0.0, help="requests a minute (0: no limit)")
        p.add_argument(f"--{family}-itpm", type=float, default=0.0, help="input tokens a minute")
        p.add_argument(f"--{family}-otpm", type=float, default=0.0, help="output tokens a minute")
    p.add_argument("--seed", type=int, default=7)
    return p


def settings_from_args(args: argparse.Namespace) -> StubSettings:
    limits = {}
    for family in ("haiku", "opus"):
        rpm, itpm, otpm = (getattr(args, f"{family}_{name}") for name in ("rpm", "itpm", "otpm"))
        if rpm or itpm or otpm:
            limits[family] = ModelLimits(rpm=rpm, itpm=itpm, otpm=otpm)
    return StubSettings(
        unseen_share=args.unseen_share,
        unseen_kinds=args.unseen_kinds,
        vision_first_byte_s=args.vision_first_byte,
        vision_total_s=args.vision_seconds,
        genesis_total_s=args.genesis_seconds,
        jitter=args.jitter,
        overloaded_share=args.overloaded_share,
        cut_stream_share=args.cut_stream_share,
        count_cached_input=args.count_cached_input,
        limits=limits,
        seed=args.seed,
    )


def main(argv: list[str] | None = None) -> int:
    import uvicorn

    args = build_parser().parse_args(argv)
    app = create_stub_app(settings_from_args(args))
    # This machine only: the stand-in has no reason to be reachable from anywhere else.
    uvicorn.run(app, host="127.0.0.1", port=args.port, log_level="warning")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
