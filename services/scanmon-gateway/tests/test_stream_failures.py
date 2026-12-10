"""What a streamed model call does when the stream goes wrong: which errors are tried again,
which are not, what is charged, and how long it may run."""

from __future__ import annotations

import asyncio
import json
import time

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.scan_jobs import ScanJobStore
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.base import (
    ProviderAuthError,
    ProviderSchemaError,
    ProviderTransientError,
    SpendLimitReachedError,
)
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from tests.conftest import make_test_webp
from tests.test_species_design_timing import (
    BASE_URL,
    DESIGN_WIRE,
    GUITAR_AXES,
    JOB_HEADERS,
    GuitarVision,
    design_stream_events,
    guitar_ir,
    make_settings,
    poll_until,
    sse,
)

WHOLE_REPLY = json.dumps(DESIGN_WIRE)


def error_event(kind: str, message: str = "x", **details) -> dict:
    """A mid-stream error in the shape the streaming docs give."""
    err: dict = {"type": kind, "message": message}
    if details:
        err["details"] = details
    return {"type": "error", "error": err}


def stream_then(*tail: dict, text: str = WHOLE_REPLY, upto: int = 6) -> list[dict]:
    """The start of a streamed design reply, cut after `upto` events, then `tail`."""
    return design_stream_events(text, finish=False)[:upto] + list(tail)


def scripted_transport(seen: list[dict], replies: list):
    """Answers request N with replies[N]: a list of stream events, or (status, json body)."""

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        reply = replies[min(len(seen), len(replies)) - 1]
        if isinstance(reply, tuple):
            return httpx.Response(reply[0], json=reply[1])
        return httpx.Response(
            200, content=sse(reply), headers={"content-type": "text/event-stream"}
        )

    return httpx.MockTransport(handler)


def designer(seen: list[dict], replies: list, slept: list[float] | None = None, **kwargs):
    async def no_sleep(seconds: float) -> None:
        if slept is not None:
            slept.append(seconds)

    return OpusGenesisSynthesizer(
        api_key="sk-ant-test-key",
        transport=scripted_transport(seen, replies),
        sleep_fn=no_sleep,
        **kwargs,
    )


async def design_once(synth: OpusGenesisSynthesizer, **kwargs):
    return await synth.synthesize_species(
        ir=guitar_ir(),
        object_archetype_key="acoustic_guitar",
        shrunk_axes=GUITAR_AXES,
        existing_species_names=[],
        **kwargs,
    )


# ---------------------------------------------------------------------------
# An `error` event after the stream has started
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
@pytest.mark.parametrize("kind", ["overloaded_error", "api_error", "timeout_error"])
async def test_a_passing_error_mid_stream_is_tried_again(kind):
    seen: list[dict] = []
    synth = designer(seen, [stream_then(error_event(kind)), design_stream_events(WHOLE_REPLY)])
    result = await design_once(synth)
    assert len(seen) == 2
    assert result.proposal.display_name == "Strumhollow"


@pytest.mark.asyncio
async def test_a_spend_limit_mid_stream_is_never_tried_again():
    seen: list[dict] = []
    spend_cap = error_event(
        "rate_limit_error",
        "You have reached your API usage limits",
        error_code="enforced_spend_limit_reached",
    )
    synth = designer(seen, [stream_then(spend_cap), design_stream_events(WHOLE_REPLY)])
    with pytest.raises(SpendLimitReachedError):
        await design_once(synth)
    assert len(seen) == 1


@pytest.mark.asyncio
@pytest.mark.parametrize(
    ("kind", "raised"),
    [
        ("invalid_request_error", ProviderSchemaError),
        ("billing_error", ProviderSchemaError),
        ("not_found_error", ProviderSchemaError),
        ("request_too_large", ProviderSchemaError),
        ("some_error_added_later", ProviderSchemaError),
        ("authentication_error", ProviderAuthError),
        ("permission_error", ProviderAuthError),
        # A rate limit is tried again only by waiting as long as it says; mid-stream it says
        # nothing, so it is not tried again.
        ("rate_limit_error", ProviderTransientError),
    ],
)
async def test_an_error_that_will_not_pass_is_never_tried_again(kind, raised):
    seen: list[dict] = []
    slept: list[float] = []
    synth = designer(
        seen, [stream_then(error_event(kind)), design_stream_events(WHOLE_REPLY)], slept
    )
    with pytest.raises(raised):
        await design_once(synth)
    assert len(seen) == 1
    assert slept == []


# ---------------------------------------------------------------------------
# A stream that never ends
# ---------------------------------------------------------------------------


class PingingForever(httpx.AsyncByteStream):
    """A reply that starts, then only sends keep-alive pings: no read ever times out."""

    def __init__(self, head: list[dict]) -> None:
        self._head = head

    async def __aiter__(self):
        yield sse(self._head)
        while True:
            await asyncio.sleep(0.01)
            yield sse([{"type": "ping"}])


def stalling_transport(seen: list[dict]):
    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        return httpx.Response(
            200,
            stream=PingingForever(design_stream_events(WHOLE_REPLY, finish=False)[:6]),
            headers={"content-type": "text/event-stream"},
        )

    return httpx.MockTransport(handler)


@pytest.mark.asyncio
async def test_a_design_attempt_that_stalls_is_stopped_by_its_own_time_limit():
    seen: list[dict] = []

    async def no_sleep(_seconds: float) -> None:
        return None

    synth = OpusGenesisSynthesizer(
        api_key="sk-ant-test-key",
        transport=stalling_transport(seen),
        sleep_fn=no_sleep,
        attempt_deadline_seconds=0.15,
    )
    started = time.perf_counter()
    with pytest.raises(ProviderTransientError):
        # Without a limit of its own this call never returns; the outer wait is the test's net.
        await asyncio.wait_for(design_once(synth), timeout=5.0)
    assert time.perf_counter() - started < 3.0
    assert 1 <= len(seen) <= 4


@pytest.mark.asyncio
async def test_a_scan_job_that_runs_past_its_limit_fails_cleanly_and_frees_the_player(tmp_path):
    seen: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path, scan_job_timeout_s=0.3, daily_novel_scan_cap=2),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            transport=stalling_transport(seen),
            min_attempt_seconds=0.0,  # the scan limit, not the floor, is under test
            attempt_deadline_seconds=60.0,
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        done = await poll_until(client, job_id, lambda b: b["status"] != "running", limit=300)
        assert done["status"] == "failed"
        assert done["error"]["status_code"] == 504
        assert "too long" in done["error"]["detail"]
        assert done["result"] is None
        # The player's place is free again. The stopped scan paid for a design attempt, so
        # it counts as one of the day's two scans; a place that was never given back would
        # count as the second and refuse this photo.
        again = await client.post(
            "/v1/scans", content=make_test_webp(fg_rgb=(40, 90, 200)), headers=JOB_HEADERS
        )
        assert again.status_code == 202
        second = await poll_until(
            client, again.json()["job_id"], lambda b: b["status"] != "running", limit=300
        )
        assert second["error"]["status_code"] == 504


def test_a_running_job_older_than_the_limit_is_failed_and_later_dropped():
    store = ScanJobStore(ttl_s=10.0, running_limit_s=30.0)
    job = store.create("player_slow")
    store.prune(now=job.created_monotonic + 29.0)
    assert store.get(job.job_id).status == "running"
    store.prune(now=job.created_monotonic + 31.0)
    stale = store.get(job.job_id)
    assert stale.status == "failed" and stale.error["status_code"] == 504
    store.prune(now=stale.finished_monotonic + 11.0)
    assert store.get(job.job_id) is None


def test_both_time_limits_are_settings_with_defaults_above_the_measured_times(monkeypatch):
    from scanmon_gateway.config import GatewaySettings

    monkeypatch.delenv("SCANMON_GENESIS_ATTEMPT_TIMEOUT_S", raising=False)
    monkeypatch.delenv("SCANMON_SCAN_JOB_TIMEOUT_S", raising=False)
    plain = GatewaySettings.from_env()
    # One design attempt was measured at 42 s, a whole new-species scan at about 45 s.
    assert plain.genesis_attempt_timeout_s == 90.0
    assert plain.scan_job_timeout_s == 180.0
    monkeypatch.setenv("SCANMON_GENESIS_ATTEMPT_TIMEOUT_S", "60")
    monkeypatch.setenv("SCANMON_SCAN_JOB_TIMEOUT_S", "120")
    tuned = GatewaySettings.from_env()
    assert (tuned.genesis_attempt_timeout_s, tuned.scan_job_timeout_s) == (60.0, 120.0)


# ---------------------------------------------------------------------------
# How many times a call that was already answered may be paid for
# ---------------------------------------------------------------------------


class CutAfterStart(httpx.AsyncByteStream):
    """A reply that starts and is then cut: by the server closing, or by a read timing out."""

    def __init__(self, head: list[dict], *, read_timeout: bool) -> None:
        self._head = head
        self._read_timeout = read_timeout

    async def __aiter__(self):
        yield sse(self._head)
        if self._read_timeout:
            raise httpx.ReadTimeout("no bytes for too long")


def always_cut_transport(seen: list[dict], *, read_timeout: bool = False):
    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        return httpx.Response(
            200,
            stream=CutAfterStart(
                design_stream_events(WHOLE_REPLY, finish=False)[:6], read_timeout=read_timeout
            ),
            headers={"content-type": "text/event-stream"},
        )

    return httpx.MockTransport(handler)


async def _no_sleep(_seconds: float) -> None:
    return None


@pytest.mark.asyncio
@pytest.mark.parametrize("read_timeout", [False, True])
async def test_a_design_whose_every_stream_is_cut_is_paid_for_twice_at_most(read_timeout):
    seen: list[dict] = []
    synth = OpusGenesisSynthesizer(
        api_key="sk-ant-test-key",
        transport=always_cut_transport(seen, read_timeout=read_timeout),
        sleep_fn=_no_sleep,
    )
    with pytest.raises(ProviderTransientError):
        await design_once(synth)
    # Each of these began to answer, so each is billed: two, not the four of before.
    assert len(seen) == 2


@pytest.mark.asyncio
async def test_refusals_before_any_answer_cost_nothing_and_keep_their_own_retries():
    seen: list[dict] = []
    overloaded = (529, {"type": "error", "error": {"type": "overloaded_error", "message": "x"}})
    synth = designer(
        seen, [overloaded, overloaded, overloaded, design_stream_events(WHOLE_REPLY)]
    )
    result = await design_once(synth)
    assert len(seen) == 4
    assert result.proposal.display_name == "Strumhollow"


# ---------------------------------------------------------------------------
# Usage numbers as the stream reports them
# ---------------------------------------------------------------------------


def with_closing_usage(usage: dict | None, *, stop_reason: str = "end_turn") -> list[dict]:
    """A whole design reply whose closing `message_delta` carries this usage."""
    events = design_stream_events(WHOLE_REPLY)
    closing = next(e for e in events if e["type"] == "message_delta")
    closing["delta"] = {"stop_reason": stop_reason}
    if usage is None:
        closing.pop("usage", None)
    else:
        closing["usage"] = usage
    return events


@pytest.mark.asyncio
async def test_a_null_in_the_closing_usage_does_not_wipe_what_the_start_reported():
    seen: list[dict] = []
    synth = designer(
        seen,
        [
            with_closing_usage(
                {
                    "input_tokens": None,
                    "cache_read_input_tokens": None,
                    "cache_creation_input_tokens": None,
                    "output_tokens": 5100,
                }
            )
        ],
    )
    result = await design_once(synth)
    # Before: TypeError from int(None), after a call that was already paid for.
    assert len(seen) == 1
    assert (result.meta.input_tokens, result.meta.cache_read_tokens) == (640, 2800)
    assert result.meta.output_tokens == 5100
    assert result.meta.cost_micro_usd > 0


@pytest.mark.asyncio
async def test_closing_usage_is_cumulative_and_replaces_the_start_count():
    synth = designer(
        [],
        [
            with_closing_usage(
                {
                    "input_tokens": 640,
                    "cache_read_input_tokens": 0,
                    "cache_creation_input_tokens": 2800,
                    "output_tokens": 5100,
                }
            )
        ],
    )
    result = await design_once(synth)
    # Not 1 + 5100: the closing count is the whole reply. A cache write is charged as one.
    assert result.meta.output_tokens == 5100
    assert (result.meta.cache_read_tokens, result.meta.cache_creation_tokens) == (0, 2800)
    read_instead = designer([], [design_stream_events(WHOLE_REPLY)])
    cheaper = await design_once(read_instead)
    assert result.meta.cost_micro_usd > cheaper.meta.cost_micro_usd


@pytest.mark.asyncio
async def test_a_reply_with_no_closing_usage_and_null_counts_is_still_priced():
    events = with_closing_usage(None)
    events[0]["message"]["usage"] = {"input_tokens": 640, "output_tokens": None}
    result = await design_once(designer([], [events]))
    assert (result.meta.input_tokens, result.meta.output_tokens) == (640, 0)


# ---------------------------------------------------------------------------
# Each call keeps its own time limit on the shared connection pool
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_the_vision_call_keeps_its_own_timeout_on_a_pool_another_call_made(monkeypatch):
    from scanmon_gateway.providers import anthropic_claude
    from scanmon_gateway.providers.base import run_image_precheck
    from tests.test_providers import STREAM_WIRE, _sse, _stream_events

    limits: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        limits.append(dict(request.extensions["timeout"]))
        return httpx.Response(
            200,
            content=_sse(_stream_events(json.dumps(STREAM_WIRE))),
            headers={"content-type": "text/event-stream"},
        )

    # The pool as a design call would have made it first: a 90 s limit.
    pool = httpx.AsyncClient(timeout=90.0, transport=httpx.MockTransport(handler))
    monkeypatch.setattr(anthropic_claude, "_shared_client", lambda _timeout: pool)
    vision = anthropic_claude.AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", timeout_seconds=25.0
    )
    precheck = run_image_precheck(make_test_webp())
    try:
        await vision.extract_ir(precheck.exif_stripped_bytes, "scn_pool_001", precheck)
    finally:
        await pool.aclose()
    assert [limit["read"] for limit in limits] == [25.0]
    assert limits[0]["connect"] == 10.0
