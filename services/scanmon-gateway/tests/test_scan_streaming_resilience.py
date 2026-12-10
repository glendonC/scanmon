"""Findings of the second audit of the scan wait work, each with the sequence that showed it."""

from __future__ import annotations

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
