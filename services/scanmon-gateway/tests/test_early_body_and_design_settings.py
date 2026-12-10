"""A new species' body can start while its design is still being written, and the design call
can be sent with another model, effort, speed or cache lifetime."""

from __future__ import annotations

import asyncio
import json
import logging
from pathlib import Path

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.domain.shell_worker import AsyncShellGenesisWorker
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.anthropic_claude import compute_anthropic_cost_micro_usd
from scanmon_gateway.providers.opus_genesis import (
    OpusGenesisSynthesizer,
    compute_opus_cost_micro_usd,
)
from tests.conftest import make_test_webp
from tests.test_species_design_timing import (
    BASE_URL,
    DESIGN_WIRE,
    GUITAR_AXES,
    JOB_HEADERS,
    GuitarVision,
    design_stream_events,
    design_transport,
    guitar_ir,
    make_settings,
    poll_until,
    sse,
)

BODY_SPEC = {
    "species_id": "species_strumhollow",
    "species_slug": "strumhollow",
    "display_name": "Strumhollow",
    "parametric_shell_spec": {"torso_width_scale": 1.1},
}


class RecordingRepo:
    """Stands in for the species store: remembers each body it was asked to save."""

    def __init__(self) -> None:
        self.saved: list[dict] = []

    def update_species_shells(self, **kwargs) -> None:
        self.saved.append(kwargs)


def counting_synthesizer(out_dir: Path, built: list[dict]):
    inner = make_mock_shell_synthesizer(out_dir)

    def _synth(spec_payload, target_dir):
        built.append(dict(spec_payload))
        return inner(spec_payload, target_dir)

    return _synth


def make_worker(tmp_path: Path, built: list[dict], registered: list[str]):
    repo = RecordingRepo()
    worker = AsyncShellGenesisWorker(
        growth_repo=repo,
        shells_out_dir=tmp_path / "shells",
        shell_synthesizer=counting_synthesizer(tmp_path / "shells", built),
        on_shell_registered=lambda sha, _path: registered.append(sha),
    )
    return worker, repo


# ---------------------------------------------------------------------------
# The body worker
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_an_early_body_is_built_once_and_kept_only_when_its_species_claims_it(
    tmp_path, caplog
):
    built: list[dict] = []
    registered: list[str] = []
    events: list[str] = []
    ready: list[dict] = []
    worker, repo = make_worker(tmp_path, built, registered)

    assert worker.start_early(shell_spec_payload=BODY_SPEC, on_event=events.append) is True
    assert worker.start_early(shell_spec_payload=BODY_SPEC) is False
    await asyncio.sleep(0.05)
    # Built, but nothing of it is saved, served or listed until the species is saved.
    assert len(built) == 1
    assert repo.saved == [] and registered == []
    assert worker.get_status("species_strumhollow") is None

    with caplog.at_level(logging.INFO, logger="uvicorn.error"):
        worker.enqueue(shell_spec_payload=BODY_SPEC, on_event=events.append, on_ready=ready.append)
        jobs = await worker.drain()

    assert len(built) == 1, "the body was not built a second time"
    assert jobs[0].status == "ready"
    assert len(repo.saved) == 1 and repo.saved[0]["species_id"] == "species_strumhollow"
    assert len(registered) == 2
    assert events == ["body_start", "body_done"]
    assert ready[0]["species_id"] == "species_strumhollow"
    assert ready[0]["shells"]["torso"]["sha256"] == jobs[0].torso_shell_sha256
    assert ready[0]["shells"]["torso"]["url"] == f"/v1/shells/{jobs[0].torso_shell_sha256}.glb"
    line = next(r.getMessage() for r in caplog.records if "species body timing" in r.getMessage())
    assert "ok=True" in line and "early=True" in line


@pytest.mark.asyncio
async def test_an_early_body_that_read_another_spec_is_built_again(tmp_path):
    built: list[dict] = []
    registered: list[str] = []
    worker, repo = make_worker(tmp_path, built, registered)
    worker.start_early(shell_spec_payload=BODY_SPEC)
    final_spec = {**BODY_SPEC, "parametric_shell_spec": {"torso_width_scale": 0.9}}

    worker.enqueue(shell_spec_payload=final_spec)
    jobs = await worker.drain()

    assert [b["parametric_shell_spec"] for b in built] == [
        {"torso_width_scale": 1.1},
        {"torso_width_scale": 0.9},
    ]
    assert jobs[0].status == "ready" and len(repo.saved) == 1


@pytest.mark.asyncio
async def test_a_dropped_early_body_is_never_saved(tmp_path):
    built: list[dict] = []
    registered: list[str] = []
    worker, repo = make_worker(tmp_path, built, registered)
    worker.start_early(shell_spec_payload=BODY_SPEC)
    worker.drop_early("species_strumhollow")
    await asyncio.sleep(0.05)
    assert await worker.drain() == []
    assert repo.saved == [] and registered == []
    # The same species can still get a body the ordinary way afterwards.
    worker.enqueue(shell_spec_payload=BODY_SPEC)
    jobs = await worker.drain()
    assert jobs[0].status == "ready" and len(built) == 2


@pytest.mark.asyncio
async def test_a_body_without_an_early_start_is_built_as_before(tmp_path, caplog):
    built: list[dict] = []
    registered: list[str] = []
    events: list[str] = []
    worker, repo = make_worker(tmp_path, built, registered)
    with caplog.at_level(logging.INFO, logger="uvicorn.error"):
        worker.enqueue(shell_spec_payload=BODY_SPEC, on_event=events.append)
        jobs = await worker.drain()
    assert jobs[0].status == "ready" and len(built) == 1 and len(repo.saved) == 1
    assert events == ["body_start", "body_done"]
    line = next(r.getMessage() for r in caplog.records if "species body timing" in r.getMessage())
    assert "early=False" in line


# ---------------------------------------------------------------------------
# A scan, end to end
# ---------------------------------------------------------------------------


def held_design_app(
    tmp_path: Path,
    *,
    text: str,
    hold_after: str,
    release: asyncio.Event,
    built: list[dict],
    **settings,
):
    """A server whose design reply stops just past `hold_after` until `release` is set."""
    cut = text.index(hold_after) + len(hold_after)

    class HeldStream(httpx.AsyncByteStream):
        async def __aiter__(self):
            events = design_stream_events(text)
            written = 0
            split = len(events) - 1
            for i, event in enumerate(events):
                delta = event.get("delta") or {}
                if event["type"] == "content_block_delta" and delta.get("type") == "text_delta":
                    written += len(delta["text"])
                    if written >= cut:
                        split = i
                        break
            yield sse(events[: split + 1])
            await release.wait()
            yield sse(events[split + 1 :])

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200, stream=HeldStream(), headers={"content-type": "text/event-stream"}
        )

    return create_app(
        settings=make_settings(tmp_path, **settings),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=httpx.MockTransport(handler)
        ),
        shell_synthesizer=counting_synthesizer(tmp_path / "shells", built),
    )


@pytest.mark.asyncio
async def test_with_the_switch_on_the_body_starts_while_the_design_is_still_being_written(
    tmp_path,
):
    release = asyncio.Event()
    built: list[dict] = []
    app = held_design_app(
        tmp_path,
        text=json.dumps(DESIGN_WIRE),
        hold_after='"abilities": [',
        release=release,
        built=built,
        early_body_build=True,
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        early = await poll_until(client, job_id, lambda b: "body_start" in b["timing"])
        # The design reply is still open, and Blender is already at work on the body.
        assert early["status"] == "running" and early["stage"] == "designing_species"
        assert early["species_body"] is None
        await asyncio.sleep(0.05)
        assert len(built) == 1
        index = (await client.get("/v1/discovery/index")).json()
        assert "species_strumhollow" not in json.dumps(index), "nothing is saved before the design"

        release.set()
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")
        assert done["status"] == "done", done["error"]
        final = await poll_until(client, job_id, lambda b: b["species_body"] is not None)

    assert len(built) == 1, "the body was built once, from the streamed spec"
    stage_at = {stage["id"]: stage["at_ms"] for stage in final["stages"]}
    assert final["timing"]["body_start"] <= stage_at["building_body"]
    assert "body_done" in final["timing"]
    body = final["species_body"]
    assert body["species_id"] == final["result"]["blueprint"]["species_id"] == "species_strumhollow"
    assert set(body["shells"]) == {"torso", "crest"}
    assert body["shells"]["torso"]["url"] == f"/v1/shells/{body['shells']['torso']['sha256']}.glb"
    # What the early build was given is what the routing would have given it.
    assert built[0]["species_slug"] == "strumhollow"
    assert built[0]["display_name"] == "Strumhollow"
    assert built[0]["object_archetype_key"] == "acoustic_guitar"
    assert built[0]["rig_archetype"] == "biped_hopper"
    assert built[0]["dominant_material"] == "organic_fibrous"
    assert app.state.shell_worker._early == {}


@pytest.mark.asyncio
async def test_with_the_switch_off_the_body_starts_after_the_design_as_before(tmp_path):
    release = asyncio.Event()
    built: list[dict] = []
    app = held_design_app(
        tmp_path,
        text=json.dumps(DESIGN_WIRE),
        hold_after='"abilities": [',
        release=release,
        built=built,
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        await poll_until(client, job_id, lambda b: b["species_preview"] is not None)
        await asyncio.sleep(0.05)
        waiting = (await client.get(f"/v1/scans/jobs/{job_id}")).json()
        assert waiting["status"] == "running" and built == []
        assert "body_start" not in waiting["timing"]
        release.set()
        final = await poll_until(client, job_id, lambda b: b["species_body"] is not None)

    assert final["status"] == "done" and len(built) == 1
    stage_at = {stage["id"]: stage["at_ms"] for stage in final["stages"]}
    assert stage_at["building_body"] <= final["timing"]["body_start"]
    assert final["species_body"]["species_id"] == "species_strumhollow"


@pytest.mark.asyncio
async def test_an_early_body_is_forgotten_when_the_design_reply_turns_out_unreadable(tmp_path):
    release = asyncio.Event()
    release.set()
    built: list[dict] = []
    whole = json.dumps(DESIGN_WIRE)
    # The reply is cut off inside the abilities: the body spec streamed, the rest never did.
    broken = whole[: whole.index('"abilities": [') + 20]
    app = held_design_app(
        tmp_path,
        text=broken,
        hold_after='"abilities": [',
        release=release,
        built=built,
        early_body_build=True,
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")
        await asyncio.sleep(0.05)
        index = (await client.get("/v1/discovery/index")).json()

    assert done["status"] == "failed"
    assert done["species_body"] is None
    worker = app.state.shell_worker
    assert worker._early == {} and worker.list_jobs() == []
    assert "species_strumhollow" not in json.dumps(index)


# ---------------------------------------------------------------------------
# The design request's settings
# ---------------------------------------------------------------------------


def build_payload(synth: OpusGenesisSynthesizer) -> dict:
    return synth.build_request_payload(
        ir=guitar_ir(),
        object_archetype_key="acoustic_guitar",
        shrunk_axes=GUITAR_AXES,
        existing_species_names=[],
    )


def test_with_no_settings_the_design_request_is_what_it_always_was():
    payload = build_payload(OpusGenesisSynthesizer(api_key="k"))
    assert payload["model"] == "claude-opus-5-5"
    assert "speed" not in payload and "thinking" not in payload
    assert set(payload["output_config"]) == {"format"}
    assert payload["system"][0]["cache_control"] == {"type": "ephemeral"}


def test_effort_speed_model_and_cache_lifetime_reach_the_request():
    synth = OpusGenesisSynthesizer(api_key="k", effort="low", speed="fast", cache_ttl_1h=True)
    payload = build_payload(synth)
    assert payload["speed"] == "fast"
    assert payload["output_config"]["effort"] == "low"
    assert payload["system"][0]["cache_control"] == {"type": "ephemeral", "ttl": "1h"}
    assert synth.request_settings == {
        "effort": "low",
        "speed": "fast",
        "thinking": "default",
        "cache_ttl": "1h",
    }

    sonnet = OpusGenesisSynthesizer(
        api_key="k", model_id="claude-sonnet-5-5", thinking="between_tools"
    )
    payload = build_payload(sonnet)
    assert payload["model"] == "claude-sonnet-5-5"
    assert payload["thinking"] == {"type": "between_tools"}


def test_a_setting_the_model_would_refuse_is_never_sent():
    # Fast mode is not on Sonnet, thinking cannot be turned off on Opus 5.5, and "turbo" is no
    # effort level: each would be an HTTP 400, which would fail the scan.
    sonnet = build_payload(
        OpusGenesisSynthesizer(api_key="k", model_id="claude-sonnet-5-5", speed="fast")
    )
    assert "speed" not in sonnet
    opus = build_payload(OpusGenesisSynthesizer(api_key="k", thinking="disabled", effort="turbo"))
    assert "thinking" not in opus and set(opus["output_config"]) == {"format"}


def fast_stream_transport(seen: list[dict], *, speed_in_usage: str | None, statuses: list[int]):
    """Answers with each status in turn, then with a whole streamed design reply."""

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        if len(seen) <= len(statuses):
            return httpx.Response(
                statuses[len(seen) - 1],
                json={"type": "error", "error": {"type": "rate_limit_error", "message": "fast"}},
                headers={"retry-after": "30"},
            )
        events = design_stream_events(json.dumps(DESIGN_WIRE))
        if speed_in_usage is not None:
            events[0]["message"]["usage"]["speed"] = speed_in_usage
        return httpx.Response(
            200, content=sse(events), headers={"content-type": "text/event-stream"}
        )

    return httpx.MockTransport(handler)


async def design_once(synth: OpusGenesisSynthesizer):
    return await synth.synthesize_species(
        ir=guitar_ir(),
        object_archetype_key="acoustic_guitar",
        shrunk_axes=GUITAR_AXES,
        existing_species_names=[],
    )


@pytest.mark.asyncio
async def test_a_fast_reply_is_metered_at_twice_the_price():
    seen: list[dict] = []
    plain = await design_once(
        OpusGenesisSynthesizer(api_key="k", transport=design_transport())
    )
    fast = await design_once(
        OpusGenesisSynthesizer(
            api_key="k",
            speed="fast",
            transport=fast_stream_transport(seen, speed_in_usage="fast", statuses=[]),
        )
    )
    assert seen[0]["speed"] == "fast"
    # The same tokens: the plain call costs what the Opus price list says, the fast one double.
    assert plain.meta.cost_micro_usd == compute_opus_cost_micro_usd(
        input_tokens=640, output_tokens=5100, cache_read_tokens=2800, cache_creation_tokens=0
    )
    assert fast.meta.cost_micro_usd == 2 * plain.meta.cost_micro_usd


@pytest.mark.asyncio
async def test_a_refused_fast_request_is_sent_again_at_standard_speed_without_waiting():
    for refusal in (429, 529):
        seen: list[dict] = []
        slept: list[float] = []

        async def no_sleep(seconds: float) -> None:
            slept.append(seconds)

        synth = OpusGenesisSynthesizer(
            api_key="k",
            speed="fast",
            sleep_fn=no_sleep,
            transport=fast_stream_transport(seen, speed_in_usage="standard", statuses=[refusal]),
        )
        result = await design_once(synth)
        assert [p.get("speed") for p in seen] == ["fast", None]
        assert slept == [], "the standard request went out at once"
        assert result.proposal.display_name == "Strumhollow"
        # It ran at standard speed, so it is metered at the standard price.
        assert result.meta.cost_micro_usd == compute_opus_cost_micro_usd(
            input_tokens=640, output_tokens=5100, cache_read_tokens=2800, cache_creation_tokens=0
        )


@pytest.mark.asyncio
async def test_the_design_call_is_priced_by_its_model_and_cache_lifetime():
    sonnet = await design_once(
        OpusGenesisSynthesizer(
            api_key="k", model_id="claude-sonnet-5-5", transport=design_transport()
        )
    )
    assert sonnet.meta.model_id == "claude-sonnet-5-5"
    assert sonnet.meta.cost_micro_usd == compute_anthropic_cost_micro_usd(
        input_tokens=640,
        output_tokens=5100,
        cache_read_tokens=2800,
        cache_creation_tokens=0,
        model_id="claude-sonnet-5-5",
    )
    assert sonnet.meta.cost_micro_usd < 60_000  # about half of the Opus call's 105,120
    # A prompt kept for an hour is written at twice the input price: $8 per million on Opus 5.5.
    assert (
        compute_anthropic_cost_micro_usd(
            input_tokens=0,
            output_tokens=0,
            cache_creation_tokens=1_000_000,
            model_id="claude-opus-5-5",
            cache_ttl_1h=True,
        )
        == 8_000_000
    )


def test_the_switches_are_read_from_the_environment(monkeypatch):
    for name in (
        "SCANMON_GENESIS_MODEL",
        "SCANMON_GENESIS_EFFORT",
        "SCANMON_GENESIS_SPEED",
        "SCANMON_GENESIS_THINKING",
        "SCANMON_GENESIS_CACHE_TTL",
        "SCANMON_EARLY_BODY",
    ):
        monkeypatch.delenv(name, raising=False)
    plain = GatewaySettings.from_env()
    assert plain.genesis_model == "claude-opus-5-5"
    assert (plain.genesis_effort, plain.genesis_speed, plain.genesis_thinking) == ("", "", "")
    assert plain.genesis_cache_ttl == "5m" and plain.early_body_build is False

    monkeypatch.setenv("SCANMON_GENESIS_MODEL", "claude-sonnet-5-5")
    monkeypatch.setenv("SCANMON_GENESIS_EFFORT", "Low")
    monkeypatch.setenv("SCANMON_GENESIS_SPEED", "fast")
    monkeypatch.setenv("SCANMON_GENESIS_CACHE_TTL", "1h")
    monkeypatch.setenv("SCANMON_EARLY_BODY", "on")
    tuned = GatewaySettings.from_env()
    assert tuned.genesis_model == "claude-sonnet-5-5"
    assert (tuned.genesis_effort, tuned.genesis_speed) == ("low", "fast")
    assert tuned.genesis_cache_ttl == "1h" and tuned.early_body_build is True
