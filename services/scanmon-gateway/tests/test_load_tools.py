"""Load test tooling: the fixture provider's delay switch, the load tool and the model stand-in."""

from __future__ import annotations

import importlib.util
import io
import json
import random
import sys
from pathlib import Path

import httpx
import pytest
from PIL import Image

from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.domain.species_growth import GrowthRepository, route_and_compile_species
from scanmon_gateway.providers.anthropic_claude import AnthropicClaudeVisionProvider
from scanmon_gateway.providers.base import ProviderTransientError, run_image_precheck
from scanmon_gateway.providers.deterministic_fixture import (
    DeterministicFixtureVisionProvider,
    FixtureDelay,
    photo_fraction,
)
from scanmon_gateway.providers.opus_genesis import (
    DeterministicMockOpusGenesisProvider,
    OpusGenesisSynthesizer,
)
from scanmon_gateway.storage.sqlite_repo import CACHE_MAX_PDQ_HAMMING, pdq_hamming_distance
from tests.conftest import make_test_webp
from tests.test_species_growth import _mk_ir, make_mock_shell_synthesizer

SCRIPTS_DIR = Path(__file__).resolve().parents[1] / "scripts"


def _load_script(name: str):
    """Import a file from scripts/ (that folder is not a package)."""
    if name in sys.modules:
        return sys.modules[name]
    spec = importlib.util.spec_from_file_location(name, SCRIPTS_DIR / f"{name}.py")
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


load_scans = _load_script("load_scans")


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


# ---------------------------------------------------------------------------
# Load tool: pure parts
# ---------------------------------------------------------------------------


def test_only_this_machine_counts_as_a_local_target():
    for url in (
        "http://127.0.0.1:8791",
        "http://localhost:8791/",
        "http://[::1]:8791",
        "http://scanmon.localhost:8791",
    ):
        assert load_scans.is_local_target(url), url
    for url in (
        "http://192.168.1.20:8791",
        "https://scanmon.fly.dev",
        "http://localhost.example.com",
        "http://127.0.0.1.example.com",
        "not a url",
    ):
        assert not load_scans.is_local_target(url), url


def test_the_tool_refuses_a_remote_target_without_the_flag(capsys):
    assert load_scans.main(["--url", "https://scanmon.fly.dev", "--players", "1"]) == 2
    assert "refusing" in capsys.readouterr().err


def test_mix_is_normalised_and_bad_entries_are_refused():
    mix = load_scans.parse_mix("repeat=1,known=7,unseen=2")
    assert mix == pytest.approx({"repeat": 0.1, "known": 0.7, "unseen": 0.2})
    assert load_scans.parse_mix("known=1") == {"repeat": 0.0, "known": 1.0, "unseen": 0.0}
    for bad in ("novel=1", "known", "known=-1", "known=0", ""):
        with pytest.raises(ValueError):
            load_scans.parse_mix(bad)


def test_class_plan_matches_the_mix_exactly_and_is_repeatable():
    mix = load_scans.parse_mix("repeat=0.1,known=0.7,unseen=0.2")
    plan = load_scans.plan_classes(300, mix, random.Random(5))
    assert len(plan) == 300
    assert (plan.count("repeat"), plan.count("known"), plan.count("unseen")) == (30, 210, 60)
    assert plan == load_scans.plan_classes(300, mix, random.Random(5))
    assert plan != sorted(plan)
    odd = load_scans.plan_classes(7, mix, random.Random(5))
    assert len(odd) == 7 and odd.count("known") >= 4


def test_arrival_shapes():
    assert load_scans.arrival_offsets("burst", 4) == [0.0, 0.0, 0.0, 0.0]
    assert load_scans.arrival_offsets("burst", 5, burst_seconds=20.0) == [0.0, 5.0, 10.0, 15.0, 20.0]
    assert load_scans.arrival_offsets("steady", 4, rate=2.0) == [0.0, 0.5, 1.0, 1.5]
    ramp = load_scans.arrival_offsets("ramp", 100, ramp_seconds=60.0)
    assert ramp == sorted(ramp) and ramp[-1] == pytest.approx(60.0)
    first_half = sum(1 for t in ramp if t <= 30.0)
    assert 20 <= first_half <= 30  # a quarter of the arrivals land in the first half
    assert load_scans.arrival_offsets("burst", 0) == []
    with pytest.raises(ValueError):
        load_scans.arrival_offsets("steady", 3, rate=0.0)
    with pytest.raises(ValueError):
        load_scans.arrival_offsets("ramp", 3)
    with pytest.raises(ValueError):
        load_scans.arrival_offsets("wave", 3)


def test_percentiles_use_the_nearest_rank():
    values = [float(v) for v in range(1, 101)]
    assert load_scans.percentile(values, 50) == 50.0
    assert load_scans.percentile(values, 95) == 95.0
    assert load_scans.percentile(values, 99) == 99.0
    assert load_scans.percentile([7.0], 99) == 7.0
    assert load_scans.percentile([], 50) is None
    assert load_scans.spread_of([3.0, 1.0, 2.0]) == {"n": 3, "p50": 2.0, "p95": 3.0, "p99": 3.0, "max": 3.0}


def test_stage_durations_come_from_the_job_stage_log():
    stages = [
        {"id": "received", "at_ms": 0},
        {"id": "looking", "at_ms": 12},
        {"id": "seen", "at_ms": 4012},
        {"id": "matching", "at_ms": 4013},
        {"id": "saving", "at_ms": 4030},
        {"id": "done", "at_ms": 4042},
    ]
    assert load_scans.stage_durations(stages) == {
        "received": 12,
        "looking": 4000,
        "seen": 1,
        "matching": 17,
        "saving": 12,
    }
    assert load_scans.stage_durations([]) == {}


def test_server_path_and_cost_are_read_from_the_reply():
    classify = load_scans.classify_server_path
    assert classify(None) == "none"
    assert classify({"encounter_mode": "RE_ENCOUNTER", "cache_hit": True}) == "same_player_again"
    assert classify({"cache_hit": True, "provider_meta": {"provider_name": "ir_cache"}}) == "photo_read_before"
    assert classify({"first_discovery": True, "genesis_meta": {"cost_micro_usd": 120000}}) == "new_species"
    assert classify({"provider_meta": {"request_id": "fixture_slow_scn_1"}}) == "fixture_slow"
    assert classify({"provider_meta": {"request_id": "fixture_scn_1"}}) == "model_read"
    assert (
        load_scans.scan_cost_micro_usd(
            {"provider_meta": {"cost_micro_usd": 1100}, "genesis_meta": {"cost_micro_usd": 123000}}
        )
        == 124100
    )
    assert load_scans.scan_cost_micro_usd({"provider_meta": {"cost_micro_usd": 0}, "genesis_meta": None}) == 0


def test_ps_output_is_parsed():
    assert load_scans.parse_ps_sample(" 184320  97.5\n") == (184320, 97.5)
    assert load_scans.parse_ps_sample("") is None
    assert load_scans.parse_ps_sample("x y") is None
    assert load_scans.parse_cputime_seconds("  0:07.25") == pytest.approx(7.25)
    assert load_scans.parse_cputime_seconds("1:02:03") == pytest.approx(3723.0)
    assert load_scans.parse_cputime_seconds("2-01:00:00") == pytest.approx(2 * 86400 + 3600)
    assert load_scans.parse_cputime_seconds("") is None


def test_generated_photos_are_valid_small_enough_and_all_different_to_the_server():
    photos = [load_scans.make_photo(seed) for seed in range(12)]
    assert photos[0] == load_scans.make_photo(0)
    keys = []
    for photo in photos:
        assert len(photo) <= 262_144
        with Image.open(io.BytesIO(photo)) as img:
            assert img.format == "WEBP" and img.size == (784, 784)
        keys.append(run_image_precheck(photo).pdq_hash_hex)
    for i, first in enumerate(keys):
        for second in keys[i + 1 :]:
            assert pdq_hamming_distance(first, second) > CACHE_MAX_PDQ_HAMMING
    assert len(load_scans.make_photo(3, detail=0.0)) < len(load_scans.make_photo(3, detail=0.6))


def test_photo_class_prediction_follows_the_fixture_rule():
    photo = load_scans.make_photo(21)
    pdq = run_image_precheck(photo).pdq_hash_hex
    assert load_scans.predict_photo_class(photo, "off", 0.5) == "known"
    assert load_scans.predict_photo_class(photo, "fixture", 0.0) == "known"
    assert load_scans.predict_photo_class(photo, "fixture", 1.0) == "unseen"
    expected = "unseen" if FixtureDelay(slow_share=0.5).takes_slow_path(pdq) else "known"
    assert load_scans.predict_photo_class(photo, "fixture", 0.5) == expected


def test_summary_counts_outcomes_and_errors_by_status():
    def rec(**kw):
        base = {
            "outcome": "done",
            "submit_status": 202,
            "error_status": None,
            "accepted_ms": 20.0,
            "total_ms": 4000.0,
            "first_facts_ms": 2000.0,
            "planned_class": "known",
            "server_path": "model_read",
            "stage_ms": {"looking": 3900, "saving": 10},
            "poll_failures": 0,
            "cost_micro_usd": 1000,
        }
        base.update(kw)
        return base

    records = [
        rec(),
        rec(total_ms=6000.0, planned_class="unseen", server_path="new_species", cost_micro_usd=124000),
        rec(outcome="failed", error_status=429, total_ms=50.0, cost_micro_usd=0),
        rec(outcome="failed", error_status=503, total_ms=50.0, cost_micro_usd=0),
        rec(outcome="refused", submit_status=413, error_status=413, cost_micro_usd=0),
        rec(outcome="lost_contact", poll_failures=6, cost_micro_usd=0),
    ]
    summary = load_scans.summarise(records, [1.0, 2.0, 30.0])
    assert summary["scans"] == 6
    assert summary["outcomes"] == {"done": 2, "failed": 2, "lost_contact": 1, "refused": 1}
    assert summary["errors_by_status"] == {"413": 1, "429": 1, "503": 1, "lost_contact": 1}
    assert summary["total_s"]["n"] == 2 and summary["total_s"]["max"] == 6.0
    assert summary["total_s_by_planned_class"]["unseen"]["p50"] == 6.0
    assert set(summary["total_s_by_server_path"]) == {"model_read", "new_species"}
    assert summary["server_stage_ms"]["looking"]["p50"] == 3900.0
    assert summary["poll_ms"]["max"] == 30.0 and summary["poll_failures"] == 6
    assert summary["cost_usd"] == 0.125
    text = load_scans.format_report(
        {
            "config": {
                "label": "t",
                "url": "http://127.0.0.1:8791",
                "players": 6,
                "scans_per_player": 1,
                "arrival": "burst",
                "mix_text": "known=1",
                "procs": 1,
            },
            "wall_s": 6.0,
            "done_per_s": 0.33,
            "peak_in_flight": 6,
            "client_lag_max_ms": 1.0,
            "server": {},
            "spend": {},
            "summary": summary,
        }
    )
    assert "errors by status" in text and "429" in text and "not sampled" in text
    assert "slept" not in text


def test_a_run_the_machine_slept_through_is_flagged():
    report = {
        "config": {
            "label": "t",
            "url": "http://127.0.0.1:8791",
            "players": 1,
            "scans_per_player": 1,
            "arrival": "burst",
            "mix_text": "known=1",
            "procs": 1,
        },
        "wall_s": 500.0,
        "machine_slept_s": 499.0,
        "done_per_s": 0.0,
        "peak_in_flight": 1,
        "client_lag_max_ms": 1.0,
        "server": {},
        "spend": {},
        "summary": load_scans.summarise([], []),
    }
    assert "slept for 499 s" in load_scans.format_report(report)


# ---------------------------------------------------------------------------
# Model stand-in: pure parts
# ---------------------------------------------------------------------------

stub = _load_script("stub_model_server")


def test_stub_decides_a_photo_kind_from_its_image_data_alone():
    samples = [f"image-data-{i}" for i in range(2000)]
    unseen = [s for s in samples if stub.image_is_unseen_kind(s, 0.2)]
    assert 320 <= len(unseen) <= 480
    assert unseen == [s for s in samples if stub.image_is_unseen_kind(s, 0.2)]
    assert not any(stub.image_is_unseen_kind(s, 0.0) for s in samples)
    assert all(stub.image_is_unseen_kind(s, 1.0) for s in samples)
    nouns = {stub.unseen_noun(s, 5) for s in samples}
    assert nouns == set(stub.UNSEEN_NOUNS[:5])
    assert len({stub.unseen_noun(s, 1000) for s in samples}) == len(stub.UNSEEN_NOUNS)
    assert len(set(stub.UNSEEN_NOUNS)) == len(stub.UNSEEN_NOUNS)


def test_stub_reads_the_known_kinds_the_gateway_lists_in_its_prompt():
    prompt = (
        "scan_id=scn_1\nmeasured_symmetry=0.9\n"
        "known_kinds (key = words describing a kind of object already in the index):\n"
        "coffee_mug = mug cup coffee\nstone_block = stone block brick\n"
        "Set known_kind to the key of the entry that is the same kind of everyday object\n"
    )
    assert stub.parse_known_kinds(prompt) == [
        ("coffee_mug", "mug cup coffee"),
        ("stone_block", "stone block brick"),
    ]
    assert stub.parse_known_kinds('Set known_kind to "none".\n') == []
    known = stub.choose_vision_reply("photo-a", prompt, unseen_share=0.0, unseen_kinds=60)
    assert known["known_kind"] in {"coffee_mug", "stone_block"}
    unseen = stub.choose_vision_reply("photo-a", prompt, unseen_share=1.0, unseen_kinds=60)
    assert unseen["known_kind"] == "none" and unseen["object_category_generic"] in stub.UNSEEN_NOUNS
    # Once someone has discovered that kind it is on the list, and the stub picks it from there.
    noun = unseen["object_category_generic"]
    later = stub.choose_vision_reply(
        "photo-a", prompt.replace("stone_block = stone block brick", f"{noun} = {noun} thing"),
        unseen_share=1.0, unseen_kinds=60,
    )  # fmt: skip
    assert later["known_kind"] == noun


def test_stub_stream_events_carry_the_whole_text_and_the_usage():
    text = json_text = '{"a": 1, "b": "two"}'
    events = stub.stream_events(
        text, message_id="msg_1", usage={"input_tokens": 900, "output_tokens": 610}, chunk_chars=5
    )
    kinds = [e["type"] for e in events]
    assert kinds[0] == "message_start" and kinds[-1] == "message_stop"
    assert events[0]["message"]["usage"]["input_tokens"] == 900
    pieces = [e["delta"]["text"] for e in events if e["type"] == "content_block_delta"]
    assert "".join(pieces) == json_text and all(len(p) <= 5 for p in pieces)
    assert events[-2]["usage"] == {"output_tokens": 610}
    wire = stub.encode_sse(events[0]).decode()
    assert wire.startswith("event: message_start\ndata: {") and wire.endswith("\n\n")


def test_stub_limits_refill_steadily_and_say_how_long_to_wait():
    bucket = stub.TokenBucket(60.0, now=0.0)
    for _ in range(60):
        assert bucket.wait_for(1, 0.0) == 0.0
        bucket.take(1, 0.0)
    assert bucket.wait_for(1, 0.0) == pytest.approx(1.0)
    assert bucket.wait_for(1, 0.5) == pytest.approx(0.5)
    assert bucket.wait_for(1, 1.0) == 0.0
    assert stub.TokenBucket(0.0).wait_for(10_000, 0.0) == 0.0

    book = stub.LimitBook(stub.ModelLimits(rpm=50, itpm=2000, otpm=1000), now=0.0)
    assert book.admit(900, 610, 0.0) == (0.0, "")
    wait, which = book.admit(900, 610, 0.0)
    assert which == "output_tokens" and wait == pytest.approx((610 - 390) * 60 / 1000)
    # A refused request uses nothing up.
    assert book.admit(900, 100, 0.0) == (0.0, "")
    assert stub.model_family("claude-haiku-5-5") == "haiku"
    assert stub.model_family("claude-opus-5-5") == "opus"


def test_players_get_their_own_id_unless_one_shared_id_is_asked_for():
    own = {load_scans.player_id_for("load_", "42", n, shared=False) for n in range(5)}
    shared = {load_scans.player_id_for("load_", "42", n, shared=True) for n in range(5)}
    assert len(own) == 5 and shared == {"load_42_shared"}
    assert load_scans.build_parser().parse_args([]).one_player_id is False


def test_a_run_makes_new_photos_unless_a_seed_is_given():
    assert load_scans.resolve_seed(7, 1_000.0) == 7
    first, later = load_scans.resolve_seed(0, 1_000.0), load_scans.resolve_seed(0, 1_061.0)
    assert first > 0 and later > 0 and first != later
    assert load_scans.build_parser().parse_args([]).seed == 0


def test_stub_tells_a_photo_reading_from_a_species_design():
    vision = {
        "messages": [
            {
                "role": "user",
                "content": [
                    {"type": "image", "source": {"type": "base64", "data": "QUJD"}},
                    {"type": "text", "text": "scan_id=scn_1"},
                ],
            }
        ]
    }
    assert stub.request_shape(vision) == ("vision", "QUJD", "scan_id=scn_1")
    design = {"messages": [{"role": "user", "content": [{"type": "text", "text": '{"object_archetype_key": "stapler"}'}]}]}
    kind, image, text = stub.request_shape(design)
    assert (kind, image) == ("genesis", "") and stub.archetype_key_from_prompt(text) == "stapler"
    assert stub.archetype_key_from_prompt("nothing here") == "thing"


# ---------------------------------------------------------------------------
# Model stand-in: the gateway's real provider code talks to it
# ---------------------------------------------------------------------------


def _quiet_stub(**overrides):
    """A stand-in that does not wait, plus the clock its limits run on."""
    now = [0.0]

    async def no_wait(seconds: float) -> None:
        now[0] += seconds

    settings = stub.StubSettings(jitter=0.0, **overrides)
    return stub.create_stub_app(settings, clock=lambda: now[0], sleep=no_wait), now, no_wait


@pytest.mark.asyncio
async def test_real_vision_provider_reads_a_streamed_reply_from_the_stub():
    app, _, _ = _quiet_stub(unseen_share=0.0)
    provider = AnthropicClaudeVisionProvider(
        api_key="stub-not-a-key", transport=httpx.ASGITransport(app=app)
    )
    photo = load_scans.make_photo(4)
    precheck = run_image_precheck(photo)
    partials: list[list[str]] = []
    result = await provider.extract_ir(
        precheck.exif_stripped_bytes,
        "scn_stub_1",
        precheck,
        on_partial=lambda fields: partials.append(list(fields)),
        known_kinds=[("coffee_mug", "mug cup coffee"), ("stone_block", "stone block")],
    )
    assert result.known_kind in {"coffee_mug", "stone_block"}
    assert partials and partials[0] == ["safety_verdict"]
    assert result.meta.output_tokens == stub.VISION_OUTPUT_TOKENS
    assert result.meta.cache_read_tokens == stub.VISION_CACHED_PROMPT_TOKENS
    assert result.meta.cost_micro_usd > 0
    assert app.state.stub["stats"].vision_ok == 1 and app.state.stub["stats"].in_flight == 0


@pytest.mark.asyncio
async def test_real_species_designer_accepts_the_stub_design():
    app, _, _ = _quiet_stub()
    synth = OpusGenesisSynthesizer(api_key="stub-not-a-key", transport=httpx.ASGITransport(app=app))
    ir = _mk_ir(
        scan_id="scn_stub_2",
        category="stapler",
        dominant_material="metal_alloy",
        topologies=[("monolithic_block", 0.8)],
        axes={axis: 0.5 for axis in stub.PHYSICAL_AXES},
    )
    result = await synth.synthesize_species(
        ir=ir,
        object_archetype_key="stapler",
        shrunk_axes={axis: 0.5 for axis in stub.PHYSICAL_AXES},
        existing_species_names=["Kilnmug"],
    )
    assert result.proposal.species_slug == "stub_stapler"
    assert len(result.proposal.abilities) == 4
    assert result.meta.output_tokens == stub.GENESIS_OUTPUT_TOKENS and result.meta.cost_micro_usd > 100_000
    assert app.state.stub["stats"].genesis_kinds == {"stapler": 1}


@pytest.mark.asyncio
async def test_stub_streams_a_species_design_when_asked_to():
    app, now, _ = _quiet_stub(genesis_total_s=40.0)
    body = {
        "model": "claude-opus-5-5",
        "stream": True,
        "messages": [
            {"role": "user", "content": [{"type": "text", "text": '{"object_archetype_key": "stapler"}'}]}
        ],
    }
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://stub") as client:
        reply = await client.post("/v1/messages", json=body, headers={"x-api-key": "stub-not-a-key"})
    assert reply.status_code == 200 and reply.headers["content-type"].startswith("text/event-stream")
    events = [json.loads(line[6:]) for line in reply.text.splitlines() if line.startswith("data: ")]
    text = "".join(e["delta"]["text"] for e in events if e["type"] == "content_block_delta")
    assert json.loads(text) == stub.genesis_wire_reply("stapler")
    assert events[-2]["usage"]["output_tokens"] == stub.GENESIS_OUTPUT_TOKENS
    # A quarter of the time passes before the reply starts, the rest while it is written.
    assert now[0] == pytest.approx(40.0)
    stats = app.state.stub["stats"]
    assert stats.genesis_ok == 1 and stats.vision_ok == 0 and stats.in_flight == 0


@pytest.mark.asyncio
async def test_stub_429_carries_retry_after_and_the_provider_waits_that_long():
    app, now, no_wait = _quiet_stub(unseen_share=0.0, limits={"haiku": stub.ModelLimits(rpm=2)})
    waits: list[float] = []

    async def provider_sleep(seconds: float) -> None:
        waits.append(seconds)
        await no_wait(seconds)

    provider = AnthropicClaudeVisionProvider(
        api_key="stub-not-a-key", transport=httpx.ASGITransport(app=app), sleep_fn=provider_sleep
    )
    precheck = run_image_precheck(load_scans.make_photo(5))
    for n in range(3):
        await provider.extract_ir(precheck.exif_stripped_bytes, f"scn_limit_{n}", precheck)
    stats = app.state.stub["stats"]
    assert stats.vision_ok == 3 and stats.refused_429 >= 1
    assert stats.refused_by_limit == {"requests": stats.refused_429}
    assert waits and all(w >= 1.0 for w in waits)


@pytest.mark.asyncio
async def test_stub_529_exhausts_the_provider_retries():
    app, _, no_wait = _quiet_stub(overloaded_share=1.0)
    provider = AnthropicClaudeVisionProvider(
        api_key="stub-not-a-key", transport=httpx.ASGITransport(app=app), sleep_fn=no_wait
    )
    precheck = run_image_precheck(load_scans.make_photo(6))
    with pytest.raises(ProviderTransientError):
        await provider.extract_ir(precheck.exif_stripped_bytes, "scn_529", precheck)
    assert app.state.stub["stats"].refused_529 == 4  # the first try and three retries


@pytest.mark.asyncio
async def test_stub_refuses_a_request_without_a_key_header():
    app, _, _ = _quiet_stub()
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://stub") as client:
        resp = await client.post("/v1/messages", json={"model": "claude-haiku-5-5", "messages": []})
        assert resp.status_code == 401 and resp.json()["error"]["type"] == "authentication_error"
        assert (await client.get("/_stats")).json()["requests"] == 1
        assert (await client.post("/_reset")).json() == {"reset": True}
        assert (await client.get("/_stats")).json()["requests"] == 0


@pytest.mark.asyncio
async def test_whole_scan_through_the_stub_and_the_load_tool_predicts_each_photo(tmp_path):
    app, _, _ = _quiet_stub(unseen_share=0.5)
    transport = httpx.ASGITransport(app=app)
    gateway = create_app(
        settings=GatewaySettings(
            vision_provider="anthropic",
            anthropic_api_key="stub-not-a-key",
            daily_budget_usd=50.0,
            db_path=tmp_path / "gateway.sqlite3",
            blob_dir=tmp_path / "blobs",
            shells_dir=tmp_path / "shells",
            daily_novel_scan_cap=100,
        ),
        provider=AnthropicClaudeVisionProvider(api_key="stub-not-a-key", transport=transport),
        genesis_provider=OpusGenesisSynthesizer(api_key="stub-not-a-key", transport=transport),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    seen: dict[str, int] = {"known": 0, "unseen": 0}
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=gateway), base_url="http://127.0.0.1:8787"
    ) as client:
        for seed in range(40, 52):
            photo = load_scans.make_photo(seed)
            predicted = load_scans.predict_photo_class(photo, "stub", 0.5)
            resp = await client.post(
                "/v1/scans",
                content=photo,
                headers={"Content-Type": "image/webp", "X-Player-Id": f"p_{seed}"},
            )
            assert resp.status_code == 200, resp.text
            body = resp.json()
            if predicted == "unseen":
                assert body["seen"]["object_label"] in stub.UNSEEN_NOUNS
            else:
                # A known photo is read as a kind from the index, never as a first discovery.
                assert load_scans.classify_server_path(body) == "model_read"
            seen[predicted] += 1
        await gateway.state.shell_worker.drain()
        spend = (await client.get("/health")).json()["today_spend_usd"]
    stats = app.state.stub["stats"]
    assert seen["known"] >= 1 and seen["unseen"] >= 1
    assert stats.vision_ok == 12 and stats.genesis_ok >= 1
    assert spend > 0.1 * stats.genesis_ok


@pytest.mark.asyncio
async def test_every_stub_noun_is_a_kind_the_starting_index_does_not_have(tmp_path):
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    designer = DeterministicMockOpusGenesisProvider()
    for number, noun in enumerate(stub.UNSEEN_NOUNS):
        ir = _mk_ir(
            scan_id=f"scn_noun_{number}",
            category=noun,
            dominant_material="ceramic_mineral",
            topologies=[("hollow_vessel", 0.9), ("looped_handle", 0.9)],
            axes={axis: 0.62 for axis in stub.PHYSICAL_AXES},
        )
        routed = await route_and_compile_species(
            ir=ir,
            player_id="p_nouns",
            repo=repo,
            genesis_provider=designer,
            shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
            shells_out_dir=tmp_path / "shells",
            defer_shell_synthesis=True,
        )
        assert routed.branch == "FIRST_DISCOVERY_GENESIS", noun


def test_a_run_without_repeats_needs_no_known_photos() -> None:
    need, early = load_scans.photos_needed(["unseen"] * 30, repeat_pool=8)
    assert need == {"known": 0, "unseen": 30}
    assert early == 0


def test_repeats_get_early_photos_to_repeat() -> None:
    need, early = load_scans.photos_needed(["repeat"] * 3 + ["known"] * 5 + ["unseen"] * 2, repeat_pool=8)
    assert early == 3
    assert need == {"known": 8, "unseen": 2}
    need, early = load_scans.photos_needed(["repeat"] * 20, repeat_pool=0)
    assert early == 1
    assert need == {"known": 1, "unseen": 0}
