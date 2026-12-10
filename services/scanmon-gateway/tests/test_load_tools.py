"""Load test tooling: the fixture provider's delay switch, the load tool and the model stand-in."""

from __future__ import annotations

import pytest

from scanmon_gateway.providers.base import run_image_precheck
from scanmon_gateway.providers.deterministic_fixture import (
    DeterministicFixtureVisionProvider,
    FixtureDelay,
    photo_fraction,
)
from tests.conftest import make_test_webp


# ---------------------------------------------------------------------------
# Fixture provider delay switch
# ---------------------------------------------------------------------------


def test_fixture_delay_is_off_unless_the_environment_asks_for_it():
    delay = FixtureDelay.from_env({})
    assert delay == FixtureDelay()
    assert delay.delay_ms == 0 and delay.slow_share == 0.0
    assert delay.delay_ms_for("ab" * 32) == 0


def test_fixture_delay_reads_its_settings_and_ignores_nonsense():
    delay = FixtureDelay.from_env(
        {
            "SCANMON_FIXTURE_DELAY_MS": "4000",
            "SCANMON_FIXTURE_SLOW_DELAY_MS": "45000",
            "SCANMON_FIXTURE_SLOW_SHARE": "0.2",
            "SCANMON_FIXTURE_DELAY_SPREAD": "0.25",
        }
    )
    assert delay == FixtureDelay(delay_ms=4000, slow_delay_ms=45000, slow_share=0.2, spread=0.25)
    broken = FixtureDelay.from_env(
        {
            "SCANMON_FIXTURE_DELAY_MS": "soon",
            "SCANMON_FIXTURE_SLOW_SHARE": "7",
            "SCANMON_FIXTURE_DELAY_SPREAD": "-3",
        }
    )
    assert broken.delay_ms == 0 and broken.slow_share == 1.0 and broken.spread == 0.0


def test_photo_fraction_is_stable_and_spread_evenly():
    hashes = [f"{i:064x}" for i in range(2000)]
    fractions = [photo_fraction(h) for h in hashes]
    assert fractions == [photo_fraction(h) for h in hashes]
    assert all(0.0 <= f < 1.0 for f in fractions)
    low = sum(1 for f in fractions if f < 0.2)
    assert 320 <= low <= 480  # a fifth of 2000, give or take


def test_the_slow_share_picks_the_same_photos_every_time():
    delay = FixtureDelay(delay_ms=4000, slow_delay_ms=45000, slow_share=0.2)
    hashes = [f"{i:064x}" for i in range(500)]
    slow = [h for h in hashes if delay.takes_slow_path(h)]
    assert 60 <= len(slow) <= 140
    assert slow == [h for h in hashes if delay.takes_slow_path(h)]
    for h in hashes:
        assert delay.delay_ms_for(h) == (45000 if h in slow else 4000)
    assert not any(FixtureDelay(delay_ms=4000).takes_slow_path(h) for h in hashes)


def test_the_spread_keeps_each_delay_within_its_band_and_fixed_per_photo():
    delay = FixtureDelay(delay_ms=4000, spread=0.25)
    waits = [delay.delay_ms_for(f"{i:064x}") for i in range(300)]
    assert all(3000 <= w <= 5000 for w in waits)
    assert len(set(waits)) > 100
    assert waits == [delay.delay_ms_for(f"{i:064x}") for i in range(300)]


@pytest.mark.asyncio
async def test_fixture_provider_waits_the_chosen_time_and_says_which_path_it_took():
    slept: list[float] = []

    async def fake_sleep(seconds: float) -> None:
        slept.append(seconds)

    image = make_test_webp(fg_rgb=(188, 88, 54))
    precheck = run_image_precheck(image)

    plain = DeterministicFixtureVisionProvider(delay=FixtureDelay(), sleep_fn=fake_sleep)
    result = await plain.extract_ir(image, "scn_plain", precheck)
    assert slept == []
    assert result.meta.request_id == "fixture_scn_plain"

    fast = DeterministicFixtureVisionProvider(
        delay=FixtureDelay(delay_ms=4000, slow_share=0.0), sleep_fn=fake_sleep
    )
    result = await fast.extract_ir(image, "scn_fast", precheck)
    assert slept == [4.0]
    assert result.meta.request_id == "fixture_scn_fast"

    slept.clear()
    slow = DeterministicFixtureVisionProvider(
        delay=FixtureDelay(delay_ms=4000, slow_delay_ms=45000, slow_share=1.0), sleep_fn=fake_sleep
    )
    result = await slow.extract_ir(image, "scn_slow", precheck)
    assert slept == [45.0]
    assert result.meta.request_id == "fixture_slow_scn_slow"
    assert result.ir.observed.object_category_generic == "glazed stoneware ceramic mug"


def test_fixture_provider_takes_its_delay_from_the_environment(monkeypatch):
    monkeypatch.delenv("SCANMON_FIXTURE_DELAY_MS", raising=False)
    assert DeterministicFixtureVisionProvider()._delay == FixtureDelay()
    monkeypatch.setenv("SCANMON_FIXTURE_DELAY_MS", "250")
    assert DeterministicFixtureVisionProvider()._delay.delay_ms == 250
