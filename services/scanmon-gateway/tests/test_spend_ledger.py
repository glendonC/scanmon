"""Every model call that was answered is charged to the day's spend, however it ended: a
stream that was cut, a whole reply that could not be used, a scan that was stopped."""

from __future__ import annotations

import json

import httpx
import pytest

from scanmon_gateway.api import app as app_module
from scanmon_gateway.api.app import create_app
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.anthropic_claude import (
    VISION_INTERRUPTED_OUTPUT_TOKENS,
    AnthropicClaudeVisionProvider,
    compute_anthropic_cost_micro_usd,
)
from scanmon_gateway.providers.base import (
    ProviderSchemaError,
    ProviderTransientError,
    spend_sink,
)
from scanmon_gateway.providers.opus_genesis import (
    GENESIS_INTERRUPTED_OUTPUT_TOKENS,
    OpusGenesisSynthesizer,
)
from tests.conftest import make_test_webp
from tests.test_providers import STREAM_WIRE, _stream_events
from tests.test_species_design_timing import (
    BASE_URL,
    JOB_HEADERS,
    GuitarVision,
    design_stream_events,
    make_settings,
    poll_until,
)
from tests.test_stream_failures import (
    WHOLE_REPLY,
    design_once,
    designer,
    scripted_transport,
    stalling_transport,
    stream_then,
    with_closing_usage,
)

OPUS = "claude-opus-5-5"
HAIKU = "claude-haiku-5-5"


def design_price(output_tokens: int, *, fast: bool = False) -> int:
    """What a design attempt with the test stream's input (640 new, 2800 cached) costs."""
    cost = compute_anthropic_cost_micro_usd(
        input_tokens=640,
        output_tokens=output_tokens,
        cache_read_tokens=2800,
        cache_creation_tokens=0,
        model_id=OPUS,
    )
    return cost * 2 if fast else cost


# A whole reply reports 5100 output tokens. A cut one is charged as a whole design's output.
WHOLE = design_price(5100)
CUT = design_price(GENESIS_INTERRUPTED_OUTPUT_TOKENS)


def design_app(tmp_path, replies: list, seen: list[dict] | None = None, **settings):
    return create_app(
        settings=make_settings(tmp_path, **settings),
        provider=GuitarVision(),  # costs nothing, so the day's spend is the design's alone
        genesis_provider=designer(seen if seen is not None else [], replies),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )


async def scan_and_spend(app, *, headers: dict | None = None) -> tuple[dict, int]:
    """Run one scan job to its end. Returns the job and the day's spend in micro dollars."""
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post(
            "/v1/scans", content=make_test_webp(), headers=headers or JOB_HEADERS
        )
        assert started.status_code == 202, started.text
        job = await poll_until(client, started.json()["job_id"], lambda b: b["status"] != "running")
        health = (await client.get("/health")).json()
    return job, round(health["today_spend_usd"] * 1_000_000)


def test_a_cut_attempt_is_priced_as_a_whole_design():
    # About the measured $0.12 a design: the budget errs toward stopping early.
    assert GENESIS_INTERRUPTED_OUTPUT_TOKENS >= 5100
    assert 90_000 <= CUT <= 200_000


@pytest.mark.asyncio
async def test_cut_design_attempts_are_charged_though_the_scan_fails(tmp_path):
    seen: list[dict] = []
    job, spend = await scan_and_spend(design_app(tmp_path, [stream_then(), stream_then()], seen))
    assert job["status"] == "failed"
    assert len(seen) == 2
    assert spend == 2 * CUT  # before: 0


@pytest.mark.asyncio
async def test_a_cut_attempt_and_the_reply_that_followed_are_both_charged(tmp_path):
    seen: list[dict] = []
    replies = [stream_then(), design_stream_events(WHOLE_REPLY)]
    job, spend = await scan_and_spend(design_app(tmp_path, replies, seen))
    assert job["status"] == "done", job["error"]
    assert len(seen) == 2
    assert spend == CUT + WHOLE  # before: WHOLE only


@pytest.mark.asyncio
@pytest.mark.parametrize(
    "reply",
    [
        with_closing_usage({"output_tokens": 5100}, stop_reason="max_tokens"),
        with_closing_usage({"output_tokens": 5100}, stop_reason="refusal"),
        design_stream_events('{"species_slug": "strumhollow", '),
        design_stream_events(json.dumps({"species_slug": "strumhollow"})),
    ],
    ids=["max_tokens", "refusal", "not_json", "not_a_design"],
)
async def test_a_whole_reply_that_cannot_be_used_is_still_charged(tmp_path, reply):
    seen: list[dict] = []
    job, spend = await scan_and_spend(design_app(tmp_path, [reply], seen))
    # Whether the scan fails or falls back to a plain creature is not this test's business.
    assert job["status"] in {"failed", "done"}
    assert len(seen) == 1
    assert spend == WHOLE  # before: 0


@pytest.mark.asyncio
async def test_an_attempt_cut_by_the_scan_limit_is_charged(tmp_path):
    seen: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path, scan_job_timeout_s=0.3),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            transport=stalling_transport(seen),
            # Let the attempt start though the scan has only 0.3 s: this test is about an
            # attempt that the scan limit cuts while it runs.
            min_attempt_seconds=0.0,
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    job, spend = await scan_and_spend(app)
    assert job["status"] == "failed" and job["error"]["status_code"] == 504
    assert len(seen) == 1
    assert spend == CUT


@pytest.mark.asyncio
async def test_a_design_the_routing_rejects_is_still_charged(tmp_path, monkeypatch):
    async def rejecting_route(*, ir, genesis_provider, **_kwargs):
        await genesis_provider.synthesize_species(
            ir=ir,
            object_archetype_key="acoustic_guitar",
            shrunk_axes={},
            existing_species_names=[],
        )
        raise ValueError("Ability kit budget failed to converge")

    monkeypatch.setattr(app_module, "route_and_compile_species", rejecting_route)
    job, spend = await scan_and_spend(design_app(tmp_path, [design_stream_events(WHOLE_REPLY)]))
    # The scan falls back to a plain creature; the design it paid for is on the ledger.
    assert job["status"] == "done", job["error"]
    assert spend == WHOLE  # before: 0


@pytest.mark.asyncio
async def test_a_good_design_is_charged_once(tmp_path):
    job, spend = await scan_and_spend(design_app(tmp_path, [design_stream_events(WHOLE_REPLY)]))
    assert job["status"] == "done", job["error"]
    assert spend == WHOLE


# ---------------------------------------------------------------------------
# What a cut attempt is charged, seen at the provider
# ---------------------------------------------------------------------------


async def unreturned_spend(call) -> tuple[list, BaseException | None]:
    """Run a provider call with a sink set. Returns what it reported, and its error if any."""
    metas: list = []
    token = spend_sink.set(metas.append)
    try:
        await call()
    except Exception as exc:  # noqa: BLE001 - the test looks at whatever came out
        return metas, exc
    finally:
        spend_sink.reset(token)
    return metas, None


@pytest.mark.asyncio
async def test_a_count_the_api_reported_before_the_cut_wins_when_it_is_larger():
    cut_late = design_stream_events(WHOLE_REPLY)[:-1]  # everything but message_stop
    next(e for e in cut_late if e["type"] == "message_delta")["usage"] = {"output_tokens": 9000}
    synth = designer([], [cut_late, cut_late])
    metas, error = await unreturned_spend(lambda: design_once(synth))
    assert isinstance(error, ProviderTransientError)
    assert [m.output_tokens for m in metas] == [9000, 9000]
    assert [m.cost_micro_usd for m in metas] == [design_price(9000)] * 2
    assert {(m.input_tokens, m.cache_read_tokens) for m in metas} == {(640, 2800)}


@pytest.mark.asyncio
async def test_a_stream_cut_before_it_reported_anything_is_charged_from_the_request_size():
    synth = designer([], [[{"type": "ping"}], [{"type": "ping"}]])
    metas, error = await unreturned_spend(lambda: design_once(synth))
    assert isinstance(error, ProviderTransientError)
    assert len(metas) == 2
    # The prompt alone is thousands of tokens; charged in full, as if nothing was cached.
    assert all(m.input_tokens > 2000 and m.cache_read_tokens == 0 for m in metas)
    assert all(m.output_tokens == GENESIS_INTERRUPTED_OUTPUT_TOKENS for m in metas)


@pytest.mark.asyncio
async def test_a_cut_attempt_in_fast_mode_is_charged_at_the_fast_price():
    synth = designer([], [stream_then(), stream_then()], speed="fast")
    metas, _error = await unreturned_spend(lambda: design_once(synth))
    assert [m.cost_micro_usd for m in metas] == [2 * CUT, 2 * CUT]


@pytest.mark.asyncio
async def test_refusals_before_any_answer_are_not_charged():
    overloaded = (529, {"type": "error", "error": {"type": "overloaded_error", "message": "x"}})
    synth = designer([], [overloaded, overloaded, design_stream_events(WHOLE_REPLY)])
    metas, error = await unreturned_spend(lambda: design_once(synth))
    assert error is None and metas == []


@pytest.mark.asyncio
async def test_no_sink_means_a_cut_attempt_changes_nothing_else():
    synth = designer([], [stream_then(), design_stream_events(WHOLE_REPLY)])
    result = await design_once(synth)
    assert result.meta.cost_micro_usd == WHOLE


# ---------------------------------------------------------------------------
# The photo read is charged the same way
# ---------------------------------------------------------------------------


def vision_price(output_tokens: int) -> int:
    return compute_anthropic_cost_micro_usd(
        input_tokens=920,
        output_tokens=output_tokens,
        cache_read_tokens=6290,
        cache_creation_tokens=0,
        model_id=HAIKU,
    )


def vision_app(tmp_path, replies: list, seen: list[dict]):
    async def no_sleep(_seconds: float) -> None:
        return None

    vision = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=scripted_transport(seen, replies), sleep_fn=no_sleep
    )
    return create_app(settings=make_settings(tmp_path), provider=vision)


@pytest.mark.asyncio
async def test_a_cut_photo_read_and_the_one_that_followed_are_both_charged(tmp_path):
    whole = _stream_events(json.dumps(STREAM_WIRE))
    seen: list[dict] = []
    job, spend = await scan_and_spend(vision_app(tmp_path, [whole[:4], whole], seen))
    assert job["status"] == "done", job["error"]
    assert len(seen) == 2
    assert spend == vision_price(VISION_INTERRUPTED_OUTPUT_TOKENS) + vision_price(740)


@pytest.mark.asyncio
async def test_a_whole_photo_read_that_cannot_be_used_is_still_charged(tmp_path):
    refused = _stream_events(json.dumps(STREAM_WIRE))
    next(e for e in refused if e["type"] == "message_delta")["delta"] = {"stop_reason": "refusal"}
    seen: list[dict] = []
    job, spend = await scan_and_spend(vision_app(tmp_path, [refused], seen))
    assert job["status"] == "failed"
    assert len(seen) == 1
    assert spend == vision_price(740)


@pytest.mark.asyncio
async def test_a_photo_read_whose_reply_is_not_a_reading_reports_its_cost():
    from scanmon_gateway.providers.base import run_image_precheck

    seen: list[dict] = []
    vision = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        transport=scripted_transport(seen, [_stream_events('{"safety_verdict": "sa')]),
    )
    precheck = run_image_precheck(make_test_webp())
    metas, error = await unreturned_spend(
        lambda: vision.extract_ir(precheck.exif_stripped_bytes, "scn_ledger_001", precheck)
    )
    assert isinstance(error, ProviderSchemaError)
    assert [m.cost_micro_usd for m in metas] == [vision_price(740)]
