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
