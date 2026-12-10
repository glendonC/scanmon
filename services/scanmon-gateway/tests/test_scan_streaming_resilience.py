"""Findings of the second audit of the scan wait work, each with the sequence that showed it."""

from __future__ import annotations

import json

import httpx
import pytest

from tests.conftest import make_test_webp
from tests.test_species_design_timing import BASE_URL, JOB_HEADERS, poll_until
from tests.test_spend_ledger import CUT, design_app
from tests.test_stream_failures import stream_then


async def scan_many(app, count: int) -> tuple[list[dict], dict]:
    """`count` scans by one player, each of another photo, one after the other."""
    jobs: list[dict] = []
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        for index in range(count):
            started = await client.post(
                "/v1/scans",
                content=make_test_webp(fg_rgb=(40 + 30 * index, 90, 200)),
                headers=JOB_HEADERS,
            )
            assert started.status_code == 202, started.text
            jobs.append(
                await poll_until(
                    client, started.json()["job_id"], lambda b: b["status"] != "running"
                )
            )
        health = (await client.get("/health")).json()
    return jobs, health


# ---------------------------------------------------------------------------
# 1. Design attempts that were paid for and failed
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_a_scan_that_paid_for_a_design_and_failed_uses_up_the_players_daily_scan(tmp_path):
    # The audit's sequence: one player, one new scan a day, every design stream cut after it
    # starts. Before: six scans accepted, twelve answered design requests, nothing spent.
    design_requests: list[dict] = []
    app = design_app(
        tmp_path, [stream_then()], design_requests, daily_novel_scan_cap=1, daily_budget_usd=5.0
    )
    jobs, health = await scan_many(app, 6)
    assert [j["status"] for j in jobs] == ["failed"] * 6
    assert len(design_requests) == 2  # the first scan's two attempts, and no more
    assert [j["error"]["status_code"] for j in jobs[1:]] == [429] * 5
    assert round(health["today_spend_usd"] * 1_000_000) == 2 * CUT


@pytest.mark.asyncio
async def test_failed_design_attempts_trip_the_spend_kill_switch(tmp_path):
    design_requests: list[dict] = []
    app = design_app(
        tmp_path, [stream_then()], design_requests, daily_novel_scan_cap=12, daily_budget_usd=0.20
    )
    jobs, health = await scan_many(app, 6)
    assert len(design_requests) == 2
    assert round(health["today_spend_usd"] * 1_000_000) == 2 * CUT
    assert health["kill_switch_tripped"] is True
    # The scans after the first are refused for the budget, before any model is called.
    assert [j["error"]["status_code"] for j in jobs[1:]] == [503] * 5
    assert all("kill-switch" in str(j["error"]["detail"]) for j in jobs[1:])


# ---------------------------------------------------------------------------
# 3. The ledger prices a call by the model that answered it
# ---------------------------------------------------------------------------

import logging  # noqa: E402

from scanmon_gateway.api.app import create_app  # noqa: E402
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer  # noqa: E402
from scanmon_gateway.providers.anthropic_claude import (  # noqa: E402
    UNKNOWN_MODEL_PRICING,
    compute_anthropic_cost_micro_usd,
    get_claude_model_pricing,
    is_priced_model,
)
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer  # noqa: E402
from tests.test_species_design_timing import (  # noqa: E402
    GuitarVision,
    design_stream_events,
    make_settings,
)
from tests.test_stream_failures import WHOLE_REPLY, scripted_transport  # noqa: E402

# Dollars per million tokens (input, output, cache read, 5 minute cache write), as printed on
# https://platform.claude.com/docs/en/about-claude/pricing.
PUBLISHED = {
    "claude-fable-5-2": (8, 40, 0.20, 10),
    "claude-mythos-5-2": (8, 40, 0.20, 10),
    "claude-fable-5-1": (10, 50, 0.25, 12.50),
    "claude-mythos-5-1": (10, 50, 0.25, 12.50),
    "claude-fable-5": (10, 50, 1, 12.50),
    "claude-mythos-5": (10, 50, 1, 12.50),
    "claude-opus-5-5": (4, 20, 0.20, 5),
    "claude-opus-5": (5, 25, 0.50, 6.25),
    "claude-opus-4-8": (5, 25, 0.50, 6.25),
    "claude-opus-4-7": (5, 25, 0.50, 6.25),
    "claude-opus-4-6": (5, 25, 0.50, 6.25),
    "claude-opus-4-5": (5, 25, 0.50, 6.25),
    "claude-sonnet-5-5": (2, 10, 0.10, 2.50),
    "claude-sonnet-5": (2, 10, 0.20, 2.50),
    "claude-sonnet-4-6": (3, 15, 0.30, 3.75),
    "claude-haiku-5-5": (0.10, 0.50, 0.01, 0.125),
    "claude-haiku-4-5": (1, 5, 0.10, 1.25),
}


def as_dollars(pricing) -> tuple[float, float, float, float]:
    return (
        pricing.input_micro_usd_per_mtok / 1_000_000,
        pricing.output_micro_usd_per_mtok / 1_000_000,
        pricing.cache_read_micro_usd_per_mtok / 1_000_000,
        pricing.cache_write_micro_usd_per_mtok / 1_000_000,
    )


@pytest.mark.parametrize("model_id", sorted(PUBLISHED))
def test_every_model_the_server_can_be_set_to_has_its_published_price(model_id):
    assert is_priced_model(model_id)
    assert as_dollars(get_claude_model_pricing(model_id)) == PUBLISHED[model_id]
    # A dated snapshot of a model costs what the model costs.
    assert as_dollars(get_claude_model_pricing(f"{model_id}-20261001")) == PUBLISHED[model_id]


@pytest.mark.parametrize(
    "model_id",
    ["claude-opus-6", "claude-opus-5-5-preview", "claude-opus", "opus", "gpt-5", "", "claude-nova-1"],
)
def test_a_model_with_no_known_price_is_never_priced_low(model_id):
    assert not is_priced_model(model_id)
    unknown = get_claude_model_pricing(model_id)
    assert unknown == UNKNOWN_MODEL_PRICING
    # No lower than the dearest model on the published page, in every column.
    for known in PUBLISHED.values():
        assert all(u >= k for u, k in zip(as_dollars(unknown), known, strict=True))
    assert as_dollars(unknown) == (15, 75, 1.50, 18.75)


def test_haiku_pays_five_times_as_much_for_a_prompt_over_100_000_tokens():
    short = compute_anthropic_cost_micro_usd(
        input_tokens=1_000, output_tokens=1_000, cache_read_tokens=99_000, model_id="claude-haiku-5-5"
    )
    # 1,000 in at $0.10, 1,000 out at $0.50, 99,000 cached at $0.01, per million.
    assert short == 100 + 500 + 990
    long = compute_anthropic_cost_micro_usd(
        input_tokens=1_000, output_tokens=1_000, cache_read_tokens=99_001, model_id="claude-haiku-5-5"
    )
    # Over the threshold, counting cached tokens: $0.50, $2.50 and $0.05.
    assert long == -(-(1_000 * 500_000 + 1_000 * 2_500_000 + 99_001 * 50_000) // 1_000_000)
    # Other models have one price whatever the prompt's length.
    opus = compute_anthropic_cost_micro_usd(
        input_tokens=200_000, output_tokens=0, model_id="claude-opus-5-5"
    )
    assert opus == 800_000


def design_app_with_model(tmp_path, model_id: str):
    return create_app(
        settings=make_settings(tmp_path),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            model_id=model_id,
            transport=scripted_transport([], [design_stream_events(WHOLE_REPLY)]),
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )


def test_a_model_with_no_known_price_is_named_once_when_the_server_starts(tmp_path, caplog):
    with caplog.at_level(logging.WARNING):
        design_app_with_model(tmp_path / "a", "claude-opus-5-5")
    assert [r for r in caplog.records if "price" in r.getMessage()] == []
    caplog.clear()
    with caplog.at_level(logging.WARNING):
        design_app_with_model(tmp_path / "b", "claude-opus-9-experimental")
    warned = [r.getMessage() for r in caplog.records if "price" in r.getMessage()]
    assert len(warned) == 1
    assert "claude-opus-9-experimental" in warned[0]


@pytest.mark.asyncio
async def test_a_design_by_a_model_with_no_known_price_is_charged_at_the_dearest_rate(tmp_path):
    jobs, health = await scan_many(design_app_with_model(tmp_path, "claude-opus-9-experimental"), 1)
    assert jobs[0]["status"] == "done", jobs[0]["error"]
    # 640 in at $15, 5100 out at $75, 2800 cached at $1.50, per million. Before: Haiku's price.
    expected = -(-(640 * 15_000_000 + 5100 * 75_000_000 + 2800 * 1_500_000) // 1_000_000)
    assert round(health["today_spend_usd"] * 1_000_000) == expected


# ---------------------------------------------------------------------------
# 5. Error events in odd shapes
# ---------------------------------------------------------------------------

from scanmon_gateway.providers.base import (  # noqa: E402
    ProviderSchemaError,
    ProviderTransientError,
    SpendLimitReachedError,
)
from tests.test_species_design_timing import sse  # noqa: E402
from tests.test_stream_failures import design_once  # noqa: E402


def raw_stream_transport(seen: list[int], bodies: list[bytes]):
    """Answers request N with bodies[N] (the last one again after that), as an event stream."""

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(len(seen))
        body = bodies[min(len(seen), len(bodies)) - 1]
        return httpx.Response(200, content=body, headers={"content-type": "text/event-stream"})

    return httpx.MockTransport(handler)


def raw_designer(seen: list[int], bodies: list[bytes]) -> OpusGenesisSynthesizer:
    async def no_sleep(_seconds: float) -> None:
        return None

    return OpusGenesisSynthesizer(
        api_key="sk-ant-test-key", transport=raw_stream_transport(seen, bodies), sleep_fn=no_sleep
    )


HEAD = sse(design_stream_events(WHOLE_REPLY, finish=False)[:6])
WHOLE = sse(design_stream_events(WHOLE_REPLY))


@pytest.mark.asyncio
async def test_an_error_named_only_by_its_event_line_is_still_read_as_an_error():
    # The data has no "type": "error" of its own; the `event:` line says what it is.
    spend_cap = (
        b"event: error\n"
        b'data: {"error": {"type": "rate_limit_error", "message": "x", '
        b'"details": {"error_code": "enforced_spend_limit_reached"}}}\n\n'
    )
    seen: list[int] = []
    with pytest.raises(SpendLimitReachedError):
        await design_once(raw_designer(seen, [HEAD + spend_cap]))
    assert len(seen) == 1  # before: read as a cut stream and sent again

    seen = []
    refused = b'event: error\ndata: {"error": {"type": "invalid_request_error", "message": "x"}}\n\n'
    with pytest.raises(ProviderSchemaError):
        await design_once(raw_designer(seen, [HEAD + refused]))
    assert len(seen) == 1

    seen = []
    flat = b'event: error\ndata: {"type": "overloaded_error", "message": "Overloaded"}\n\n'
    result = await design_once(raw_designer(seen, [HEAD + flat, WHOLE]))
    assert len(seen) == 2 and result.proposal.display_name == "Strumhollow"


@pytest.mark.asyncio
@pytest.mark.parametrize("data", [b"null", b"[1, 2]", b'"text"', b"7"])
async def test_stream_data_that_is_not_an_object_is_a_broken_stream_not_a_crash(data):
    seen: list[int] = []
    odd = HEAD + b"data: " + data + b"\n\n"
    # Before: AttributeError. Now the stream counts as broken and the request is sent again.
    result = await design_once(raw_designer(seen, [odd, WHOLE]))
    assert len(seen) == 2
    assert result.proposal.display_name == "Strumhollow"

    seen = []
    with pytest.raises(ProviderTransientError):
        await design_once(raw_designer(seen, [odd]))
    assert len(seen) == 2


# ---------------------------------------------------------------------------
# 6. No billed attempt is started that cannot finish; the photo read has its own limits
# ---------------------------------------------------------------------------

import time  # noqa: E402

from scanmon_gateway.config import GatewaySettings  # noqa: E402
from scanmon_gateway.providers.anthropic_claude import AnthropicClaudeVisionProvider  # noqa: E402
from scanmon_gateway.providers.base import run_image_precheck, scan_deadline  # noqa: E402
from tests.test_providers import STREAM_WIRE, _stream_events  # noqa: E402
from tests.test_stream_failures import (  # noqa: E402
    PingingForever,
    stalling_transport,
)


async def _no_sleep(_seconds: float) -> None:
    return None


@pytest.mark.asyncio
async def test_a_design_is_not_started_when_too_little_of_the_scans_time_is_left():
    seen: list[dict] = []
    synth = OpusGenesisSynthesizer(
        api_key="sk-ant-test-key",
        transport=scripted_transport(seen, [design_stream_events(WHOLE_REPLY)]),
        min_attempt_seconds=45.0,
    )
    token = scan_deadline.set(time.monotonic() + 10.0)
    try:
        with pytest.raises(ProviderTransientError, match="time"):
            await design_once(synth)
    finally:
        scan_deadline.reset(token)
    assert seen == []  # nothing was sent, so nothing was paid for

    # With enough time left, or with no scan limit at all, the call goes out.
    token = scan_deadline.set(time.monotonic() + 100.0)
    try:
        await design_once(synth)
    finally:
        scan_deadline.reset(token)
    await design_once(synth)
    assert len(seen) == 2


@pytest.mark.asyncio
async def test_a_second_paid_attempt_is_not_started_when_it_could_not_finish():
    seen: list[dict] = []
    synth = OpusGenesisSynthesizer(
        api_key="sk-ant-test-key",
        transport=stalling_transport(seen),
        sleep_fn=_no_sleep,
        attempt_deadline_seconds=0.15,
        min_attempt_seconds=0.2,
    )
    # 0.3 s of the scan is left: the first attempt runs to its 0.15 s limit, and what is left
    # after it is less than the 0.2 s a design is given at least.
    token = scan_deadline.set(time.monotonic() + 0.3)
    try:
        with pytest.raises(ProviderTransientError, match="time"):
            await design_once(synth)
    finally:
        scan_deadline.reset(token)
    assert len(seen) == 1  # before: a second attempt was started and paid for


@pytest.mark.asyncio
async def test_a_scan_does_not_pay_for_a_second_design_attempt_it_has_no_time_for(tmp_path):
    design_requests: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path, scan_job_timeout_s=0.5),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            transport=stalling_transport(design_requests),
            sleep_fn=_no_sleep,
            attempt_deadline_seconds=0.3,
            min_attempt_seconds=0.3,
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    jobs, _health = await scan_many(app, 1)
    assert jobs[0]["status"] == "failed"
    assert len(design_requests) == 1


def test_the_least_time_a_design_attempt_needs_is_a_setting(monkeypatch):
    monkeypatch.delenv("SCANMON_GENESIS_MIN_ATTEMPT_S", raising=False)
    # One design was measured at 42 s.
    assert GatewaySettings.from_env().genesis_min_attempt_s == 45.0
    monkeypatch.setenv("SCANMON_GENESIS_MIN_ATTEMPT_S", "20")
    assert GatewaySettings.from_env().genesis_min_attempt_s == 20.0


def vision_with(transport, **kwargs) -> AnthropicClaudeVisionProvider:
    return AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=transport, sleep_fn=_no_sleep, **kwargs
    )


async def read_photo(vision: AnthropicClaudeVisionProvider):
    precheck = run_image_precheck(make_test_webp())
    return await vision.extract_ir(precheck.exif_stripped_bytes, "scn_reaudit_001", precheck)


@pytest.mark.asyncio
async def test_a_photo_read_whose_every_stream_is_cut_is_paid_for_twice_at_most():
    seen: list[dict] = []
    cut = _stream_events(json.dumps(STREAM_WIRE), finish=False)[:4]
    with pytest.raises(ProviderTransientError):
        await read_photo(vision_with(scripted_transport(seen, [cut])))
    assert len(seen) == 2  # before: four


@pytest.mark.asyncio
async def test_a_photo_read_that_stalls_on_keep_alives_ends_by_its_own_limit():
    seen: list[int] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(len(seen))
        head = _stream_events(json.dumps(STREAM_WIRE), finish=False)[:4]
        return httpx.Response(
            200, stream=PingingForever(head), headers={"content-type": "text/event-stream"}
        )

    started = time.monotonic()
    with pytest.raises(ProviderTransientError):
        await read_photo(vision_with(httpx.MockTransport(handler), timeout_seconds=0.15))
    # Before: no limit by the clock at all, so this never came back.
    assert time.monotonic() - started < 2.0
    assert len(seen) == 2


# ---------------------------------------------------------------------------
# 7. A job that failed stays failed, and nothing is added to it
# ---------------------------------------------------------------------------

from scanmon_gateway.api.scan_jobs import ScanJobStore  # noqa: E402


def test_a_job_failed_by_the_backstop_is_not_turned_into_a_finished_one():
    store = ScanJobStore(ttl_s=600.0, running_limit_s=30.0)
    job = store.create("p1")
    job.set_partial_seen({"partial": True, "object_label": "glazed stoneware coffee mug"})
    store.prune(now=job.created_monotonic + 31.0)
    assert job.status == "failed" and job.error["status_code"] == 504
    before = job.to_public()

    # The scan it belonged to was still running and now reports in, piece by piece.
    job.enter_stage("designing_species")
    job.mark("body_start")
    job.set_partial_seen({"partial": True, "object_label": "glazed stoneware coffee mug"})
    job.set_seen({"object_label": "glazed stoneware coffee mug"})
    job.set_species_preview({"first_discovery": True, "species_id": "species_kilnmug"})
    job.set_species_body({"species_id": "species_kilnmug"})
    job.restart_stream("vision")
    job.finish({"blueprint": {"species_id": "species_kilnmug"}})  # before: status "done"

    after = job.to_public()
    assert after["status"] == "failed"
    assert after["result"] is None and after["seen"] is None
    assert after["species_preview"] is None and after["species_body"] is None
    assert after["error"] == before["error"]
    assert after["stages"] == before["stages"] and after["timing"] == before["timing"]

    # And a second failure does not replace the first one's reason.
    job.fail(500, "Internal Server Error")
    assert job.to_public()["error"] == before["error"]
