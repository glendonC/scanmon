"""A model reply that is started again: what was shared from the broken stream is withdrawn at
once, and what is stored and shown afterwards comes from one reply only."""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from tests.conftest import make_test_webp
from tests.test_species_design_timing import (
    BASE_URL,
    JOB_HEADERS,
    GuitarVision,
    design_stream_events,
    make_settings,
    poll_until,
)
from tests.test_stream_failures import WHOLE_REPLY, scripted_transport

# The same design under another name, as a second attempt might give it.
RENAMED_REPLY = WHOLE_REPLY.replace("Strumhollow", "Twangbox").replace("strumhollow", "twangbox")
# The first attempt breaks off after its name has streamed.
CUT_AFTER_NAME = design_stream_events(WHOLE_REPLY[:120], finish=False)


class HeldRetry:
    """Stands in for the wait between two attempts, so a test can look at the job in between."""

    def __init__(self) -> None:
        self.waiting = asyncio.Event()
        self.go_on = asyncio.Event()

    async def sleep(self, _seconds: float) -> None:
        self.waiting.set()
        await self.go_on.wait()


async def job_now(client: httpx.AsyncClient, job_id: str) -> dict:
    return (await client.get(f"/v1/scans/jobs/{job_id}")).json()


@pytest.mark.asyncio
async def test_a_design_retry_that_renames_the_species_is_stored_whole(tmp_path):
    held = HeldRetry()
    seen: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            transport=scripted_transport(
                seen, [CUT_AFTER_NAME, design_stream_events(RENAMED_REPLY)]
            ),
            sleep_fn=held.sleep,
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        await asyncio.wait_for(held.waiting.wait(), timeout=5)

        # Between the attempts: the name the broken stream gave is no longer shown.
        between = await job_now(client, job_id)
        assert between["status"] == "running"
        assert between["species_preview"] is None
        assert "species_preview_withdrawn" in between["timing"]

        held.go_on.set()
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")

    assert done["status"] == "done", done["error"]
    assert len(seen) == 2
    blueprint = done["result"]["blueprint"]
    # One reply, whole: nothing of the first attempt is in what was stored.
    assert blueprint["display_name"] == "Twangbox"
    assert blueprint["species_id"] == "species_twangbox"
    assert "strumhollow" not in json.dumps(done["result"]).lower()
    # The preview was built again from the second reply and agrees with the result.
    assert done["species_preview"]["display_name"] == "Twangbox"
    assert done["species_preview"]["species_id"] == blueprint["species_id"]


# ---------------------------------------------------------------------------
# The photo read: a job that failed shows nothing that was read from the photo
# ---------------------------------------------------------------------------

from scanmon_gateway.api.scan_jobs import ScanJobStore  # noqa: E402
from scanmon_gateway.providers.anthropic_claude import AnthropicClaudeVisionProvider  # noqa: E402
from tests.test_providers import STREAM_WIRE, _stream_events  # noqa: E402

VISION_TEXT = json.dumps(STREAM_WIRE)


def vision_reply(**changes) -> list[dict]:
    return _stream_events(json.dumps({**STREAM_WIRE, **changes}))


def vision_cut_before(field: str, **changes) -> list[dict]:
    """The photo read's stream, broken off just before `field` starts."""
    text = json.dumps({**STREAM_WIRE, **changes})
    return _stream_events(text[: text.index(f'"{field}"')], finish=False)


# Broken off once the kind is picked and the material read: the species is named by then.
CUT_AFTER_NAMING = vision_cut_before("physical_axes")
# Broken off once the kind is picked, before the material: a preview without a species yet.
CUT_BEFORE_NAMING = vision_cut_before("specular_proxy")
SERVER_ERROR = (500, {"type": "error", "error": {"type": "api_error", "message": "x"}})


async def _no_wait(_seconds: float) -> None:
    return None


def vision_app(tmp_path, replies: list, seen: list[dict] | None = None, sleep_fn=_no_wait):
    vision = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        transport=scripted_transport(seen if seen is not None else [], replies),
        sleep_fn=sleep_fn,
    )
    return create_app(settings=make_settings(tmp_path), provider=vision)


async def run_job(app) -> dict:
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        return await poll_until(client, started.json()["job_id"], lambda b: b["status"] != "running")


def test_a_job_that_fails_takes_back_everything_read_from_the_photo():
    job = ScanJobStore().create("p1")
    job.set_partial_seen({"object_label": "glazed stoneware coffee mug"})
    job.set_species_preview(
        {
            "first_discovery": False,
            "object_kind": "coffee_mug",
            "species_id": "species_kilnmug",
            "display_name": "Kilnmug",
            "body_family": "biped_hopper",
        }
    )
    assert job.to_public()["seen"] and job.to_public()["species_preview"]
    job.fail(422, {"error": "scan_rejected_policy"})
    shown = job.to_public()
    assert shown["status"] == "failed"
    assert shown["seen"] is None and shown["species_preview"] is None

    # The whole set of facts, shared after the photo had passed, goes the same way.
    later = ScanJobStore().create("p1")
    later.set_seen({"object_label": "glazed stoneware coffee mug"})
    later.fail(500, "Internal Server Error")
    assert later.to_public()["seen"] is None
    # A body that is saved after the failure is not put on the failed job either.
    later.set_species_body({"species_id": "species_kilnmug"})
    assert later.to_public()["species_body"] is None


@pytest.mark.asyncio
async def test_a_photo_refused_on_the_second_read_shows_no_species_from_the_first(tmp_path):
    seen: list[dict] = []
    refused = vision_reply(safety_verdict="reject_human_minor")
    done = await run_job(vision_app(tmp_path, [CUT_AFTER_NAMING, refused], seen))
    assert len(seen) == 2
    assert done["status"] == "failed" and done["error"]["status_code"] == 422
    # Before: the species the first read named was still on the failed job.
    assert done["species_preview"] is None
    assert done["seen"] is None
    assert done["result"] is None


@pytest.mark.asyncio
async def test_a_read_the_model_refuses_after_naming_a_species_shows_nothing(tmp_path):
    refusal = vision_reply()
    next(e for e in refusal if e["type"] == "message_delta")["delta"] = {"stop_reason": "refusal"}
    done = await run_job(vision_app(tmp_path, [refusal]))
    assert done["status"] == "failed"
    assert done["species_preview"] is None and done["seen"] is None


@pytest.mark.asyncio
async def test_a_read_that_keeps_failing_after_naming_a_species_shows_nothing(tmp_path):
    seen: list[dict] = []
    replies = [CUT_AFTER_NAMING, SERVER_ERROR, SERVER_ERROR, SERVER_ERROR]
    done = await run_job(vision_app(tmp_path, replies, seen))
    assert len(seen) == 4
    assert done["status"] == "failed" and done["error"]["status_code"] == 503
    assert done["species_preview"] is None and done["seen"] is None


# ---------------------------------------------------------------------------
# The photo read is started again: taken back at once, shared afresh from the new read
# ---------------------------------------------------------------------------

from tests.test_species_design_timing import sse  # noqa: E402


class HeldStream(httpx.AsyncByteStream):
    """A reply that pauses after `head` until the test lets it go on."""

    def __init__(self, head: list[dict], tail: list[dict]) -> None:
        self._head, self._tail = head, tail
        self.reached = asyncio.Event()
        self.go_on = asyncio.Event()

    async def __aiter__(self):
        yield sse(self._head)
        self.reached.set()
        await self.go_on.wait()
        yield sse(self._tail)


@pytest.mark.asyncio
async def test_a_photo_read_started_again_takes_back_what_the_first_read_shared(tmp_path):
    held = HeldRetry()
    seen: list[dict] = []
    app = vision_app(tmp_path, [CUT_AFTER_NAMING, vision_reply()], seen, sleep_fn=held.sleep)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        await asyncio.wait_for(held.waiting.wait(), timeout=5)

        # Before: the species and the facts of the broken read stayed up for the whole retry.
        between = await job_now(client, job_id)
        assert between["status"] == "running"
        assert between["species_preview"] is None
        assert between["seen"] is None
        assert "species_preview_withdrawn" in between["timing"]

        held.go_on.set()
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")

    assert done["status"] == "done", done["error"]
    assert len(seen) == 2
    # Built again from the second read, and in agreement with the creature.
    assert done["species_preview"]["species_id"] == done["result"]["blueprint"]["species_id"]
    assert done["seen"]["object_label"] == "glazed stoneware coffee mug"


@pytest.mark.asyncio
async def test_the_second_read_is_shared_from_its_first_fields_on(tmp_path):
    relabelled = {**STREAM_WIRE, "object_category_generic": "enamel camping mug"}
    text = json.dumps(relabelled)
    whole = _stream_events(text)
    # Held once the kind is picked: fewer whole fields than the broken read had reached.
    upto = 2 + len(text[: text.index('"specular_proxy"')]) // 37
    second = HeldStream(whole[:upto], whole[upto:])
    requests = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal requests
        requests += 1
        headers = {"content-type": "text/event-stream"}
        if requests == 1:
            return httpx.Response(200, content=sse(CUT_AFTER_NAMING), headers=headers)
        return httpx.Response(200, stream=second, headers=headers)

    vision = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler), sleep_fn=_no_wait
    )
    app = create_app(settings=make_settings(tmp_path), provider=vision)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        await asyncio.wait_for(second.reached.wait(), timeout=5)

        # Before: silent until the new read had more whole fields than the broken one, so the
        # first read's label and species were still shown here.
        during = await job_now(client, job_id)
        assert during["status"] == "running"
        assert during["seen"]["object_label"] == "enamel camping mug"
        assert during["species_preview"] == {
            "first_discovery": False,
            "object_kind": "coffee_mug",
            "species_id": None,
            "display_name": None,
            "body_family": None,
        }

        second.go_on.set()
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")

    assert done["status"] == "done", done["error"]
    assert done["seen"]["object_label"] == "enamel camping mug"
    assert done["species_preview"]["species_id"] == done["result"]["blueprint"]["species_id"]


METAL = {
    "ceramic_mineral": 0.02, "metal_alloy": 0.9, "glass_crystalline": 0.04, "polymer_plastic": 0.01,
    "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.01,
}  # fmt: skip


@pytest.mark.asyncio
@pytest.mark.parametrize("first", [CUT_BEFORE_NAMING, CUT_AFTER_NAMING], ids=["before", "after"])
@pytest.mark.parametrize(
    "second",
    [
        {"known_kind": "none", "object_category_generic": "enamel camping mug"},
        {"material_family_dist": METAL},
    ],
    ids=["another_kind", "another_material"],
)
async def test_a_second_read_that_differs_never_leaves_the_first_reads_species(
    tmp_path, first, second
):
    done = await run_job(vision_app(tmp_path, [first, vision_reply(**second)]))
    assert done["status"] == "done", done["error"]
    preview = done["species_preview"]
    final_id = done["result"]["blueprint"]["species_id"]
    # Whatever the second read led to, the preview is its own: nothing, or the same species.
    assert preview is None or preview["species_id"] in (None, final_id)
    if "known_kind" in second:
        assert preview is None
        assert done["seen"]["object_label"] == "enamel camping mug"


# ---------------------------------------------------------------------------
# A new species' name is shared early; a design that is then rejected takes it back
# ---------------------------------------------------------------------------

from scanmon_gateway.api import app as app_module  # noqa: E402


@pytest.mark.asyncio
async def test_a_design_rejected_after_its_name_was_shared_takes_the_name_back_at_once(
    tmp_path, monkeypatch
):
    rejected = asyncio.Event()
    real_compile = app_module.compile_creature_blueprint

    async def rejecting_route(*, ir, genesis_provider, **_kwargs):
        await genesis_provider.synthesize_species(
            ir=ir,
            object_archetype_key="acoustic_guitar",
            shrunk_axes={},
            existing_species_names=[],
        )
        raise ValueError("Ability kit budget failed to converge")

    def held_compile(*args, **kwargs):
        # The plain creature the scan falls back to. Runs right after the rejection.
        rejected.set()
        return real_compile(*args, **kwargs)

    monkeypatch.setattr(app_module, "route_and_compile_species", rejecting_route)
    monkeypatch.setattr(app_module, "compile_creature_blueprint", held_compile)
    app = create_app(
        settings=make_settings(tmp_path),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            transport=scripted_transport([], [design_stream_events(WHOLE_REPLY)]),
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    job = None
    real_finish = app_module.ScanJob.finish

    def watched_finish(self, result):
        # What a poll would have shown between the rejection and the result.
        nonlocal job
        job = dict(self.to_public())
        return real_finish(self, result)

    monkeypatch.setattr(app_module.ScanJob, "finish", watched_finish)
    done = await run_job(app)
    assert rejected.is_set()
    assert done["status"] == "done", done["error"]
    assert "Strumhollow" not in json.dumps(done["result"])
    # Before: the name stayed up until the result landed, and only then was it cleared.
    assert job is not None and job["status"] == "running"
    assert job["species_preview"] is None
    assert "species_preview_withdrawn" in job["timing"]
    assert done["species_preview"] is None


@pytest.mark.asyncio
async def test_a_design_call_that_fails_after_its_name_was_shared_shows_no_name(tmp_path):
    seen: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            transport=scripted_transport(seen, [CUT_AFTER_NAME, CUT_AFTER_NAME]),
            sleep_fn=_no_wait,
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    done = await run_job(app)
    assert len(seen) == 2
    assert done["status"] == "failed"
    assert done["species_preview"] is None and done["seen"] is None
    assert "species_preview_withdrawn" in done["timing"]


# ---------------------------------------------------------------------------
# What the server writes to its log about a preview
# ---------------------------------------------------------------------------


def test_a_preview_that_disagrees_with_the_result_is_logged_without_what_was_read(caplog):
    job = ScanJobStore().create("p1")
    job.set_species_preview(
        {
            "first_discovery": True,
            "object_kind": "glazed_stoneware_coffee_mug",
            "species_id": "species_kilnmug",
            "display_name": "Kilnmug",
            "body_family": None,
        }
    )
    with caplog.at_level("ERROR", logger="scanmon_gateway.scan_jobs"):
        job.finish({"first_discovery": False, "blueprint": {"species_id": "species_voltcoil"}})
    assert job.to_public()["species_preview"] is None
    (record,) = caplog.records
    line = record.getMessage()
    # The job and which facts disagreed: enough to find it. Not the model's label of the
    # photo, and not the names.
    assert job.job_id in line
    assert "species_id" in line and "first_discovery" in line
    for value in ("coffee", "kilnmug", "Kilnmug", "voltcoil"):
        assert value not in line


# ---------------------------------------------------------------------------
# The preview is a nicety: a lookup that fails inside the stream does not fail the scan
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_a_species_lookup_that_fails_while_the_photo_is_read_only_costs_the_preview(
    tmp_path, caplog
):
    reading = False

    class WatchedVision(AnthropicClaudeVisionProvider):
        async def extract_ir(self, *args, **kwargs):
            nonlocal reading
            reading = True
            try:
                return await super().extract_ir(*args, **kwargs)
            finally:
                reading = False

    vision = WatchedVision(
        api_key="sk-ant-test-key", transport=scripted_transport([], [vision_reply()])
    )
    app = create_app(settings=make_settings(tmp_path), provider=vision)
    repo = app.state.growth_repo
    real_lookup = repo.get_species_template
    failed_lookups = 0

    def lookup(species_id):
        nonlocal failed_lookups
        if reading:
            failed_lookups += 1
            raise RuntimeError("database is locked")
        return real_lookup(species_id)

    repo.get_species_template = lookup
    with caplog.at_level("WARNING", logger="scanmon_gateway.scan_jobs"):
        done = await run_job(app)

    # Before: 500, the scan failed for the sake of a preview.
    assert done["status"] == "done", done["error"]
    assert failed_lookups == 1  # not asked again for the rest of the read
    # The kind had been shared before the lookup; the species was never named early.
    assert done["species_preview"]["object_kind"] == "coffee_mug"
    assert done["species_preview"]["species_id"] is None
    skipped = [r.getMessage() for r in caplog.records if "preview" in r.getMessage()]
    assert len(skipped) == 1 and "Kilnmug" not in skipped[0] and "coffee" not in skipped[0]
