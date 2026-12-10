"""The measuring client: photo preparation, the paid gate, and a real row from a scan job."""

from __future__ import annotations

import io

import httpx
import pytest
from PIL import Image

from scripts import measure_new_species as measure
from tests.test_species_design_timing import BASE_URL, new_species_app

BILLED_HEALTH = {
    "provider": "anthropic_claude",
    "model_id": "claude-haiku-5-5",
    "is_mock": False,
    "model_calls_billed": True,
    "species_design": {"enabled": True, "model_id": "claude-opus-5-5", "is_mock": False},
    "daily_budget_usd": 2.5,
    "today_spend_usd": 2.3,
}


def test_a_photo_is_prepared_the_way_the_game_sends_it(tmp_path) -> None:
    wide = tmp_path / "wide.png"
    Image.new("RGB", (1200, 800), (40, 120, 200)).save(wide)
    sent = measure.prepare_photo(wide)
    assert len(sent) <= measure.MAX_UPLOAD_BYTES
    with Image.open(io.BytesIO(sent)) as img:
        assert img.format == "JPEG" and img.size == (784, 784)
    # Drawn shapes differ from one index to the next, so each is its own photo to the server.
    assert measure.drawn_photo(0) != measure.drawn_photo(1)


def test_a_billed_server_is_not_called_without_the_paid_flag() -> None:
    ok, plan = measure.paid_gate(
        BILLED_HEALTH, calls=4, usd_each=0.127, paid=False, what="new-species scans"
    )
    assert ok is False
    assert "about $0.51 in all" in plan
    assert "--paid" in plan
    # The budget left ($0.20) is smaller than the plan, which would silently stop the designs.
    assert "SCANMON_DAILY_BUDGET_USD" in plan

    ok, plan = measure.paid_gate(
        BILLED_HEALTH, calls=1, usd_each=0.127, paid=True, what="new-species scans"
    )
    assert ok is True and "--paid" not in plan

    free = {**BILLED_HEALTH, "model_calls_billed": False}
    ok, plan = measure.paid_gate(free, calls=9, usd_each=0.127, paid=False, what="scans")
    assert ok is True and "not billed" in plan


@pytest.mark.asyncio
async def test_the_cli_stops_before_any_scan_when_it_would_cost_money(monkeypatch, capsys) -> None:
    posted: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/health":
            return httpx.Response(200, json=BILLED_HEALTH)
        posted.append(request.url.path)
        return httpx.Response(500)

    real_client = httpx.AsyncClient

    def fake_client(**kwargs):
        return real_client(transport=httpx.MockTransport(handler), base_url="http://server.test")

    monkeypatch.setattr(measure.httpx, "AsyncClient", fake_client)
    code = await measure.main_async(["--drawn", "2"])
    assert code == measure.EXIT_NEEDS_PAID
    assert posted == []
    assert "Nothing was sent" in capsys.readouterr().out


@pytest.mark.asyncio
async def test_one_new_species_scan_becomes_a_row_with_every_time_in_it(tmp_path) -> None:
    app = new_species_app(tmp_path)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        health = await measure.fetch_health(client)
        assert health["species_design"]["enabled"] is True
        row = await measure.scan_once(
            client, measure.drawn_photo(3), label="guitar", player_id="measure_test_1", poll_s=0.01
        )
        again = await measure.scan_once(
            client, measure.drawn_photo(4), label="guitar_2", player_id="measure_test_2", poll_s=0.01
        )

    assert row["status"] == "done" and row["new_species"] is True
    assert row["display_name"] == "Strumhollow"
    for key in (
        "creature_ms",
        "vision_ms",
        "first_byte_ms",
        "thinking_ms",
        "name_ms",
        "body_spec_ms",
        "design_ms",
        "body_build_ms",
        "body_after_creature_ms",
    ):
        assert isinstance(row[key], int) and row[key] >= 0, key
    assert row["design_output_tokens"] == 5100
    assert row["cost_usd"] > 0.1

    # A second object of the same kind matches the species just made: no design call, no cost.
    assert again["new_species"] is False and again["branch"] == "CORE_SPECIES_MATCH"
    assert again["design_ms"] is None and again["cost_usd"] == 0.0

    table = measure.format_table([row, again])
    lines = table.splitlines()
    assert lines[0].split()[0] == "photo" and len(lines) == 4
    assert "new species" in lines[2] and "known" in lines[3]
    summary = measure.summarize([row, again])
    assert summary.startswith("1 of 2 scans made a new species.")
    assert "not a new species: guitar_2 (known)" in summary
