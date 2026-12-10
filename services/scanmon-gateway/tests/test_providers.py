"""AI Provider tests: Anthropic Claude Haiku 5.5 HTTP transport & Offline Fixture Pillow features."""

from __future__ import annotations

import io
import json
import random

import httpx
import pytest
from PIL import Image

from scanmon_gateway.domain.compiler import compile_creature_blueprint
from scanmon_gateway.providers.anthropic_claude import (
    ANTHROPIC_MESSAGES_URL,
    AnthropicClaudeVisionProvider,
    AnthropicSpeciesEnricher,
    complete_top_level_fields,
    compute_anthropic_cost_micro_usd,
    get_claude_model_pricing,
)
from scanmon_gateway.providers.base import (
    DecompressionBombError,
    ImagePrecheckError,
    PayloadTooLargeError,
    ProviderAuthError,
    ProviderSchemaError,
    ProviderTransientError,
    SpendLimitReachedError,
    run_image_precheck,
)
from scanmon_gateway.providers.deterministic_fixture import (
    PROVIDER_LABEL,
    DeterministicFixtureVisionProvider,
)
from tests.conftest import make_decompression_bomb_png, make_species_ir, make_test_webp


@pytest.mark.asyncio
async def test_anthropic_claude_request_structure_and_micro_usd_cost(ir_schema_validator):
    captured_requests: list[httpx.Request] = []
    sample_ir = make_species_ir("kilnmug").model_dump(mode="json")

    def handler(request: httpx.Request) -> httpx.Response:
        captured_requests.append(request)
        return httpx.Response(
            200,
            json={
                "id": "msg_test_001",
                "type": "message",
                "role": "assistant",
                "content": [{"type": "text", "text": json.dumps(sample_ir)}],
                "usage": {
                    "input_tokens": 900,
                    "output_tokens": 450,
                    "cache_read_input_tokens": 1200,
                    "cache_creation_input_tokens": 0,
                },
            },
        )

    transport = httpx.MockTransport(handler)
    provider = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        transport=transport,
    )

    img = make_test_webp(fg_rgb=(185, 92, 62))
    precheck = run_image_precheck(img)
    result = await provider.extract_ir(
        precheck.exif_stripped_bytes,
        "scn_claude_test_001",
        precheck,
        scale_cm_hint=12.0,
        sensor_depth_available=True,
    )

    assert len(captured_requests) == 1
    req = captured_requests[0]
    assert str(req.url) == ANTHROPIC_MESSAGES_URL
    assert req.headers["x-api-key"] == "sk-ant-test-key"

    body = json.loads(req.content.decode("utf-8"))
    assert body["model"] == "claude-haiku-5-5"
    # Ephemeral prompt cache enabled on system prompt
    assert body["system"][0]["cache_control"] == {"type": "ephemeral"}
    # Structured output JSON schema
    assert body["output_config"]["format"]["type"] == "json_schema"
    # Strictly image-then-text ordering!
    user_blocks = body["messages"][0]["content"]
    assert user_blocks[0]["type"] == "image"
    assert user_blocks[1]["type"] == "text"

    # Server-authoritative scan_id and PDQ hash enforced
    assert result.ir.scan_id == "scn_claude_test_001"
    assert result.ir.integrity_attestation.pdq_hash_hex == precheck.pdq_hash_hex
    ir_schema_validator.validate(result.ir.model_dump(mode="json"))

    # Exact Haiku 5.5 micro-USD cost calculation ($0.10/M in, $0.50/M out, $0.01/M cache read):
    # (900*100_000 + 450*500_000 + 1200*10_000) / 1_000_000 = 327 micro-USD
    expected_cost = compute_anthropic_cost_micro_usd(
        input_tokens=900, output_tokens=450, cache_read_tokens=1200, cache_creation_tokens=0
    )
    assert expected_cost == 327
    assert result.meta.cost_micro_usd == 327
    assert result.meta.is_mock is False
    # Verify system prompt clears Anthropic Claude 5.5 512-token ephemeral cache minimum (~600+ tokens)
    assert len(body["system"][0]["text"].split()) >= 450


@pytest.mark.asyncio
async def test_anthropic_never_retries_enforced_spend_limit_reached():
    attempts = 0
    sleeps: list[float] = []

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        return httpx.Response(
            429,
            headers={"Retry-After": "1"},
            json={
                "type": "error",
                "error": {
                    "type": "enforced_spend_limit_reached",
                    "message": "Monthly workspace spend limit reached",
                },
            },
        )

    async def fake_sleep(sec: float) -> None:
        sleeps.append(sec)

    provider = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        transport=httpx.MockTransport(handler),
        sleep_fn=fake_sleep,
        max_retries=3,
    )
    precheck = run_image_precheck(make_test_webp())

    with pytest.raises(SpendLimitReachedError):
        await provider.extract_ir(precheck.exif_stripped_bytes, "scn_spend_001", precheck)

    # Strictly ZERO retries and ZERO sleeps!
    assert attempts == 1
    assert sleeps == []


@pytest.mark.asyncio
async def test_anthropic_429_respects_retry_after_and_529_uses_jittered_backoff():
    attempts = 0
    sleeps: list[float] = []
    sample_ir = make_species_ir("voltcoil").model_dump(mode="json")

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        if attempts == 1:
            return httpx.Response(
                429,
                headers={"Retry-After": "2.5"},
                json={"type": "error", "error": {"type": "rate_limit_error", "message": "Slow down"}},
            )
        if attempts == 2:
            return httpx.Response(
                529,
                json={"type": "error", "error": {"type": "overloaded_error", "message": "Overloaded"}},
            )
        return httpx.Response(
            200,
            json={
                "id": "msg_recovered",
                "content": [{"type": "text", "text": json.dumps(sample_ir)}],
                "usage": {"input_tokens": 500, "output_tokens": 300},
            },
        )

    async def fake_sleep(sec: float) -> None:
        sleeps.append(sec)

    provider = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        transport=httpx.MockTransport(handler),
        sleep_fn=fake_sleep,
        rng=random.Random(42),
        max_retries=3,
    )
    precheck = run_image_precheck(make_test_webp(fg_rgb=(80, 120, 200), stripes=6))
    res = await provider.extract_ir(precheck.exif_stripped_bytes, "scn_retry_001", precheck)

    assert attempts == 3
    assert len(sleeps) == 2
    assert sleeps[0] == pytest.approx(2.5, abs=1e-6)  # Exact Retry-After from 429
    assert 0.85 <= sleeps[1] <= 1.15  # Jittered 529 backoff for attempt=1: 0.4*2 + [0.05..0.35]
    assert res.ir.scan_id == "scn_retry_001"


@pytest.mark.asyncio
async def test_anthropic_missing_api_key_raises_auth_error(monkeypatch):
    monkeypatch.delenv("ANTHROPIC_API_KEY", raising=False)
    provider = AnthropicClaudeVisionProvider(api_key=None)
    precheck = run_image_precheck(make_test_webp())
    with pytest.raises(ProviderAuthError):
        await provider.extract_ir(precheck.exif_stripped_bytes, "scn_no_key_001", precheck)


@pytest.mark.asyncio
async def test_deterministic_fixture_provider_label_and_real_pillow_features(ir_schema_validator):
    provider = DeterministicFixtureVisionProvider()
    assert provider.provider_name == "EXPLICITLY_MOCKED_OFFLINE_FIXTURE"
    assert PROVIDER_LABEL == "EXPLICITLY_MOCKED_OFFLINE_FIXTURE"
    assert provider.is_mock is True

    # Test distinct real Pillow images -> distinct valid PhysicalIR classifications
    samples = [
        ("terracotta_mug", make_test_webp(fg_rgb=(186, 86, 52), accent_rgb=(120, 50, 32))),
        ("steel_coil", make_test_webp(fg_rgb=(70, 118, 196), accent_rgb=(220, 232, 248), stripes=7)),
        ("pastel_plush", make_test_webp(fg_rgb=(162, 198, 174))),
        ("dark_stone", make_test_webp(fg_rgb=(74, 76, 78))),
    ]
    categories = set()
    for name, img_bytes in samples:
        pre = run_image_precheck(img_bytes)
        res = await provider.extract_ir(pre.exif_stripped_bytes, f"scn_fix_{name}", pre)
        ir_schema_validator.validate(res.ir.model_dump(mode="json"))
        assert res.meta.cost_micro_usd == 0
        assert res.meta.is_mock is True
        categories.add(res.ir.observed.object_category_generic)

    assert len(categories) >= 3


def test_image_precheck_strips_exif_blocks_bombs_and_enforces_size():
    # 1. EXIF stripping from JPEG
    jpeg_with_exif = make_test_webp(fmt="JPEG")
    with Image.open(io.BytesIO(jpeg_with_exif)) as orig:
        assert len(orig.getexif()) > 0

    pre = run_image_precheck(jpeg_with_exif)
    with Image.open(io.BytesIO(pre.exif_stripped_bytes)) as clean:
        assert len(clean.getexif()) == 0
        assert b"FakeCameraMake_PII" not in pre.exif_stripped_bytes
        assert b"GPS_Secret_Model" not in pre.exif_stripped_bytes

    # 2. Decompression bomb (>1,000,000 px) rejected
    bomb = make_decompression_bomb_png()
    with pytest.raises(DecompressionBombError):
        run_image_precheck(bomb)

    # 3. Raw byte cap (>256 KiB) rejected
    with pytest.raises(PayloadTooLargeError):
        run_image_precheck(b"\x00" * 262_145)

    # 4. Non-784x784 rejected in strict mode
    wrong_size = make_test_webp(size=(512, 512), bbox=(60, 60, 420, 420))
    with pytest.raises(ImagePrecheckError):
        run_image_precheck(wrong_size, require_exact_784=True)


def test_model_aware_anthropic_pricing_table():
    # Haiku 5.5: $0.10 in / $0.50 out / $0.01 cache read / $0.125 5m write per million, for
    # a prompt of up to 100,000 tokens (a longer prompt pays five times as much, so the rates
    # are checked on 100,000 tokens: a tenth of the price of a million).
    assert compute_anthropic_cost_micro_usd(
        input_tokens=100_000, output_tokens=0, model_id="claude-haiku-5-5"
    ) == 10_000
    assert compute_anthropic_cost_micro_usd(
        input_tokens=0, output_tokens=1_000_000, model_id="claude-haiku-5-5"
    ) == 500_000
    assert compute_anthropic_cost_micro_usd(
        input_tokens=0, output_tokens=0, cache_read_tokens=100_000, model_id="claude-haiku-5-5"
    ) == 1_000
    assert compute_anthropic_cost_micro_usd(
        input_tokens=0, output_tokens=0, cache_creation_tokens=100_000, model_id="claude-haiku-5-5"
    ) == 12_500

    # Sonnet 5.5: $2.00 in / $10.00 out / $0.10 cache read (0.05x) / $2.50 5m write
    assert compute_anthropic_cost_micro_usd(
        input_tokens=1_000_000, output_tokens=1_000_000, cache_read_tokens=1_000_000,
        cache_creation_tokens=1_000_000, model_id="claude-sonnet-5-5"
    ) == 14_600_000

    # Opus 5.5: $4.00 in / $20.00 out / $0.20 cache read (0.05x) / $5.00 5m write
    assert compute_anthropic_cost_micro_usd(
        input_tokens=1_000_000, output_tokens=1_000_000, cache_read_tokens=1_000_000,
        cache_creation_tokens=1_000_000, model_id="claude-opus-5-5"
    ) == 29_200_000

    # Fable 5.2: $8.00 in / $40.00 out / $0.20 cache read / $10.00 5m write
    assert compute_anthropic_cost_micro_usd(
        input_tokens=1_000_000, output_tokens=1_000_000, cache_read_tokens=1_000_000,
        cache_creation_tokens=1_000_000, model_id="claude-fable-5-2"
    ) == 58_200_000

    # Versioned suffix resolves cleanly
    assert get_claude_model_pricing("claude-opus-5-5-20261001").output_micro_usd_per_mtok == 20_000_000


@pytest.mark.asyncio
async def test_anthropic_compact_wire_hydration_and_effort_fallback(ir_schema_validator):
    captured_bodies: list[dict] = []
    compact_wire = {
        "safety_verdict": "safe",
        "ip_risk_level": "none",
        "screen_recapture_risk": 0.03,
        "object_category_generic": "glazed stoneware coffee mug",
        "topology_tags": ["hollow_vessel", "looped_handle"],
        "specular_proxy": 0.62,
        "micro_roughness_proxy": 0.34,
        "translucency_class": "opaque",
        "patina_wear_cues": ["kiln_speckle"],
        "pattern_kind": "speckled",
        "estimated_longest_axis_cm": 11.5,
        "material_family_dist": {
            "ceramic_mineral": 0.90,
            "metal_alloy": 0.02,
            "glass_crystalline": 0.04,
            "polymer_plastic": 0.01,
            "elastomer_rubber": 0.01,
            "organic_fibrous": 0.01,
            "composite_hybrid": 0.01,
        },
        "physical_axes": {
            "rigidity": {"value": 0.86, "confidence": 0.90, "evidence_basis": "observed_visual"},
            "elasticity": {"value": 0.08, "confidence": 0.85, "evidence_basis": "inferred_from_object_class"},
            "inertia_mass": {"value": 0.62, "confidence": 0.72, "evidence_basis": "sensor_fused"},
            "conductivity": {"value": 0.08, "confidence": 0.88, "evidence_basis": "inferred_from_object_class"},
            "thermal_responsiveness": {"value": 0.68, "confidence": 0.80, "evidence_basis": "inferred_from_object_class"},
            "optical_reflectivity": {"value": 0.48, "confidence": 0.88, "evidence_basis": "observed_visual"},
            "acoustic_resonance": {"value": 0.58, "confidence": 0.78, "evidence_basis": "observed_visual"},
        },
        "unknown_flags": ["wall thickness unverified"],
    }

    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        captured_bodies.append(body)
        # First call rejects output_config.effort with HTTP 400 -> adapter must retry cleanly without effort!
        if len(captured_bodies) == 1 and "effort" in body.get("output_config", {}):
            return httpx.Response(
                400,
                json={"type": "error", "error": {"type": "invalid_request_error", "message": "output_config.effort unsupported"}},
            )
        return httpx.Response(
            200,
            json={
                "id": "msg_compact_001",
                "content": [{"type": "text", "text": json.dumps(compact_wire)}],
                "usage": {
                    "input_tokens": 900,
                    "output_tokens": 350,
                    "cache_read_input_tokens": 1100,
                    "cache_creation_input_tokens": 0,
                },
            },
        )

    provider = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        model_id="claude-sonnet-5-5",
        effort="low",
        max_tokens=1024,
        transport=httpx.MockTransport(handler),
    )
    precheck = run_image_precheck(make_test_webp(fg_rgb=(188, 92, 60)))
    res = await provider.extract_ir(
        precheck.exif_stripped_bytes, "scn_compact_001", precheck, scale_cm_hint=11.5, sensor_depth_available=True
    )

    assert len(captured_bodies) == 2
    assert captured_bodies[0]["output_config"]["effort"] == "low"
    assert "effort" not in captured_bodies[1]["output_config"]
    assert captured_bodies[1]["max_tokens"] == 1024
    assert captured_bodies[1]["system"][0]["cache_control"] == {"type": "ephemeral"}

    # Compact wire hydrated cleanly into full schema-valid scanmon.ir.v1
    ir_schema_validator.validate(res.ir.model_dump(mode="json"))
    assert res.ir.unknown_flags == ["WALL_THICKNESS_UNVERIFIED"]
    assert res.ir.inferred.material_family_dist.dominant_family() == "ceramic_mineral"
    # Model-aware Sonnet 5.5 cost: (900*2_000_000 + 350*10_000_000 + 1100*100_000)/1_000_000 = 5410 micro-USD
    assert res.meta.cost_micro_usd == 5410


@pytest.mark.asyncio
async def test_anthropic_species_enricher_zero_photo_and_non_mutation():
    bp = compile_creature_blueprint(make_species_ir("kilnmug")).blueprint
    bp_before = bp.model_dump(mode="json")
    captured_bodies: list[dict] = []

    wire_response = {
        "species_id": bp.species_id,
        "tagline": "Kiln-Fired Plaza Thermal Hopper",
        "field_notes": (
            "Kilnmug hops between sunlit Washington Square stone benches, storing ambient warmth in its glazed stoneware belly. "
            "Whenever a ruptured hydrant cools its outer rim, it vents scalding steam bursts to defend its perch."
        ),
        "silhouette_design_cues": [
            "Rounded stoneware torso with dipped glossy rim",
            "Curved C-handle tail bobbing during hops",
            "Unglazed matte terracotta foot rim grounding stance",
        ],
        "counterplay_tips": [
            "Punish Kiln Surge during its 24-tick glaze glow windup with quick Optical or Electric poke.",
            "Trigger Fluid splashes on its heated carapace to exploit Thermal Shock brittle windows.",
        ],
        "ability_flavor_entries": [
            {"ability_id": a.ability_id, "description": f"Channels {a.display_name} through its kiln-fired stoneware shell."}
            for a in bp.abilities
        ],
        "object_to_anatomy_mapping": {
            "source_object_archetype": "glazed stoneware coffee mug",
            "torso_shell": "The cylindrical stoneware mug body forms its sturdy rounded torso and thermal core.",
            "head_crest": "The flared glazed drinking lip and minor rim chip crown its expressive brow.",
            "limbs_locomotion": "Compact unglazed terracotta hopper feet bounce with brisk stoneware clacks.",
            "tail_appendage": "The curved ceramic C-handle arches behind as an expressive counterbalance tail.",
            "material_contrast": "Thick glossy dipped rim glaze contrasts cleanly against the matte raw terracotta base.",
        },
    }

    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        captured_bodies.append(body)
        return httpx.Response(
            200,
            json={
                "id": "msg_enrich_001",
                "content": [{"type": "text", "text": json.dumps(wire_response)}],
                "usage": {
                    "input_tokens": 1100,
                    "output_tokens": 420,
                    "cache_read_input_tokens": 1400,
                    "cache_creation_input_tokens": 0,
                },
            },
        )

    enricher = AnthropicSpeciesEnricher(
        api_key="sk-ant-test-key",
        model_id="claude-opus-5-5",
        transport=httpx.MockTransport(handler),
    )
    res = await enricher.enrich_species(bp)

    assert len(captured_bodies) == 1
    body = captured_bodies[0]
    assert body["model"] == "claude-opus-5-5"
    assert body["system"][0]["cache_control"] == {"type": "ephemeral"}
    # Zero photos sent to enricher!
    for block in body["messages"][0]["content"]:
        assert block["type"] == "text"

    # Blueprint strictly unmodified (combat_budget, stats, abilities intact)
    assert bp.model_dump(mode="json") == bp_before
    assert res.enrichment.species_id == "species_kilnmug"
    assert res.enrichment.object_to_anatomy_mapping.source_object_archetype == "glazed stoneware coffee mug"
    assert set(res.enrichment.ability_flavor.keys()) == {a.ability_id for a in bp.abilities}
    # Opus 5.5 cost: (1100*4_000_000 + 420*20_000_000 + 1400*200_000)/1_000_000 = 13080 micro-USD
    assert res.meta.cost_micro_usd == 13080

    # Missing ability description must raise ProviderSchemaError
    bad_wire = dict(wire_response)
    bad_wire["ability_flavor_entries"] = wire_response["ability_flavor_entries"][:3]
    bad_enricher = AnthropicSpeciesEnricher(
        api_key="sk-ant-test-key",
        transport=httpx.MockTransport(
            lambda _r: httpx.Response(200, json={"id": "msg_bad", "content": [{"type": "text", "text": json.dumps(bad_wire)}], "usage": {"input_tokens": 100, "output_tokens": 100}})
        ),
    )
    with pytest.raises(ProviderSchemaError):
        await bad_enricher.enrich_species(bp)


def test_reply_cut_off_at_max_tokens_is_reported_as_cut_off_not_as_bad_json():
    from scanmon_gateway.providers.base import ProviderSchemaError, complete_text_or_raise

    truncated = {
        "stop_reason": "max_tokens",
        "content": [{"type": "text", "text": '{"object_category_generic": "turnta'}],
        "usage": {"output_tokens": 1024},
    }
    with pytest.raises(ProviderSchemaError, match="cut off at the max_tokens limit"):
        complete_text_or_raise(truncated, label="Anthropic vision")


def test_declined_reply_is_reported_with_its_category():
    from scanmon_gateway.providers.base import ProviderSchemaError, complete_text_or_raise

    declined = {
        "stop_reason": "refusal",
        "stop_details": {"type": "refusal", "category": "cyber"},
        "content": [],
    }
    with pytest.raises(ProviderSchemaError, match="declined by the model .category=cyber."):
        complete_text_or_raise(declined, label="Opus Genesis")


def test_whole_reply_joins_only_its_text_blocks():
    from scanmon_gateway.providers.base import complete_text_or_raise

    whole = {
        "stop_reason": "end_turn",
        "content": [
            {"type": "thinking", "thinking": ""},
            {"type": "text", "text": '{"a": '},
            {"type": "text", "text": "1}"},
        ],
    }
    assert complete_text_or_raise(whole, label="Enricher") == '{"a": 1}'


def test_model_calls_leave_room_for_thinking_plus_the_reply():
    from scanmon_gateway.providers.anthropic_claude import (
        ENRICHER_MAX_TOKENS,
        VISION_MAX_TOKENS,
        AnthropicClaudeVisionProvider,
    )
    from scanmon_gateway.providers.opus_genesis import OPUS_GENESIS_MAX_TOKENS

    assert VISION_MAX_TOKENS >= 4096
    assert ENRICHER_MAX_TOKENS >= 4096
    assert OPUS_GENESIS_MAX_TOKENS >= 8192
    assert AnthropicClaudeVisionProvider(api_key="test")._max_tokens == VISION_MAX_TOKENS



def _sse(events: list[dict]) -> bytes:
    return "".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events).encode()


STREAM_WIRE = {
    "safety_verdict": "safe",
    "ip_risk_level": "none",
    "screen_recapture_risk": 0.03,
    "object_category_generic": "glazed stoneware coffee mug",
    "known_kind": "coffee_mug",
    "topology_tags": ["hollow_vessel", "looped_handle"],
    "specular_proxy": 0.62,
    "micro_roughness_proxy": 0.34,
    "translucency_class": "opaque",
    "patina_wear_cues": ["kiln_speckle"],
    "pattern_kind": "speckled",
    "estimated_longest_axis_cm": 11.5,
    "material_family_dist": {
        "ceramic_mineral": 0.9, "metal_alloy": 0.02, "glass_crystalline": 0.04, "polymer_plastic": 0.01,
        "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.01,
    },
    "physical_axes": {
        axis: {"v": 0.64, "c": 0.8, "e": "seen"}
        for axis in ("rigidity", "elasticity", "inertia_mass", "conductivity",
                     "thermal_responsiveness", "optical_reflectivity", "acoustic_resonance")
    },
    "unknown_flags": [],
}  # fmt: skip


def _stream_events(text: str, *, finish: bool = True) -> list[dict]:
    chunks = [text[i : i + 37] for i in range(0, len(text), 37)]
    events: list[dict] = [
        {
            "type": "message_start",
            "message": {
                "id": "msg_stream_001",
                "usage": {"input_tokens": 920, "output_tokens": 1, "cache_read_input_tokens": 6290},
            },
        },
        {"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}},
    ]
    events += [
        {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": c}}
        for c in chunks
    ]
    if finish:
        events += [
            {"type": "content_block_stop", "index": 0},
            {"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {"output_tokens": 740}},
            {"type": "message_stop"},
        ]
    return events


def test_only_whole_fields_are_read_from_a_reply_that_is_still_being_written():
    text = json.dumps(STREAM_WIRE)
    assert complete_top_level_fields("") == {}
    assert complete_top_level_fields('{"safety_verdict": "sa') == {}
    # A value at the very end may still grow, so it waits for the next character.
    assert complete_top_level_fields('{"screen_recapture_risk": 0.0') == {}
    assert complete_top_level_fields('{"screen_recapture_risk": 0.03,') == {"screen_recapture_risk": 0.03}
    cut = text.index('"topology_tags"')
    early = complete_top_level_fields(text[: cut + 30])
    assert list(early) == ["safety_verdict", "ip_risk_level", "screen_recapture_risk",
                           "object_category_generic", "known_kind"]  # fmt: skip
    assert complete_top_level_fields(text + " ") == STREAM_WIRE


@pytest.mark.asyncio
async def test_streamed_vision_reply_reports_fields_as_they_arrive_and_the_known_kind():
    bodies: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        bodies.append(json.loads(request.content.decode("utf-8")))
        return httpx.Response(
            200,
            headers={"content-type": "text/event-stream"},
            content=_sse(_stream_events(json.dumps(STREAM_WIRE))),
        )

    provider = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler)
    )
    precheck = run_image_precheck(make_test_webp(fg_rgb=(188, 92, 60)))
    partials: list[list[str]] = []
    res = await provider.extract_ir(
        precheck.exif_stripped_bytes,
        "scn_stream_001",
        precheck,
        on_partial=lambda fields: partials.append(list(fields)),
        known_kinds=[("coffee_mug", "mug cup coffee"), ("ball", "tennis sport")],
    )
    assert bodies[0]["stream"] is True and "thinking" not in bodies[0]
    prompt_text = bodies[0]["messages"][0]["content"][1]["text"]
    assert "coffee_mug = mug cup coffee" in prompt_text and "ball = tennis sport" in prompt_text
    assert "known_kind" in bodies[0]["output_config"]["format"]["schema"]["required"]
    assert partials[0] == ["safety_verdict"]
    assert all(len(b) > len(a) for a, b in zip(partials, partials[1:]))
    assert "physical_axes" in partials[-1]
    assert res.known_kind == "coffee_mug"
    assert res.ir.observed.object_category_generic == "glazed stoneware coffee mug"
    # The short trait form of the live reply becomes the stored long form.
    rigidity = res.ir.inferred.physical_axes.rigidity
    assert (rigidity.value, rigidity.confidence, rigidity.evidence_basis) == (0.64, 0.8, "observed_visual")
    axis_schema = bodies[0]["output_config"]["format"]["schema"]["properties"]["physical_axes"]
    assert axis_schema["properties"]["rigidity"]["required"] == ["v", "c", "e"]
    assert (res.meta.input_tokens, res.meta.output_tokens, res.meta.cache_read_tokens) == (920, 740, 6290)
    assert res.meta.request_id == "msg_stream_001"
    assert provider.last_timing["total_ms"] >= provider.last_timing["first_text_ms"] >= 0

    # A kind that was not on the list given to the model is not trusted.
    res_other = await provider.extract_ir(
        precheck.exif_stripped_bytes, "scn_stream_002", precheck, known_kinds=[("ball", "tennis")]
    )
    assert res_other.known_kind is None
    assert 'Set known_kind to "none"' in AnthropicClaudeVisionProvider(
        api_key="k", thinking="disabled"
    ).build_request_payload(
        exif_stripped_webp=precheck.exif_stripped_bytes, scan_id="s", precheck=precheck,
        scale_cm_hint=None, sensor_depth_available=False, origin_h3_cell=None,
    )["messages"][0]["content"][1]["text"]  # fmt: skip


@pytest.mark.asyncio
async def test_a_stream_that_breaks_off_is_retried_then_reported():
    calls = {"n": 0}

    def handler(request: httpx.Request) -> httpx.Response:
        calls["n"] += 1
        whole = calls["n"] >= 2
        return httpx.Response(
            200,
            headers={"content-type": "text/event-stream"},
            content=_sse(_stream_events(json.dumps(STREAM_WIRE), finish=whole)),
        )

    async def no_sleep(_s: float) -> None:
        return None

    precheck = run_image_precheck(make_test_webp(fg_rgb=(188, 92, 60)))
    provider = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler), sleep_fn=no_sleep
    )
    res = await provider.extract_ir(precheck.exif_stripped_bytes, "scn_stream_003", precheck)
    assert calls["n"] == 2 and res.meta.output_tokens == 740

    calls["n"] = -10
    broken = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler), sleep_fn=no_sleep, max_retries=1
    )
    with pytest.raises(ProviderTransientError):
        await broken.extract_ir(precheck.exif_stripped_bytes, "scn_stream_004", precheck)


def test_one_hour_prompt_cache_is_requested_and_priced_at_twice_the_input_rate():
    precheck = run_image_precheck(make_test_webp(fg_rgb=(188, 92, 60)))
    args = dict(exif_stripped_webp=precheck.exif_stripped_bytes, scan_id="s", precheck=precheck,
                scale_cm_hint=None, sensor_depth_available=False, origin_h3_cell=None)  # fmt: skip
    short = AnthropicClaudeVisionProvider(api_key="k").build_request_payload(**args)
    assert short["system"][0]["cache_control"] == {"type": "ephemeral"}
    hour = AnthropicClaudeVisionProvider(
        api_key="k", cache_ttl_1h=True, thinking="disabled"
    ).build_request_payload(**args)
    assert hour["system"][0]["cache_control"] == {"type": "ephemeral", "ttl": "1h"}
    assert hour["thinking"] == {"type": "disabled"}

    pricing = get_claude_model_pricing("claude-haiku-5-5")
    # 100,000 tokens, a tenth of a million: a longer Haiku prompt pays five times as much.
    five_min = compute_anthropic_cost_micro_usd(
        input_tokens=0, output_tokens=0, cache_creation_tokens=100_000, model_id="claude-haiku-5-5"
    )
    one_hour = compute_anthropic_cost_micro_usd(
        input_tokens=0, output_tokens=0, cache_creation_tokens=100_000,
        model_id="claude-haiku-5-5", cache_ttl_1h=True,
    )  # fmt: skip
    assert 10 * five_min == pricing.cache_write_micro_usd_per_mtok
    assert 10 * one_hour == 2 * pricing.input_micro_usd_per_mtok > 10 * five_min
