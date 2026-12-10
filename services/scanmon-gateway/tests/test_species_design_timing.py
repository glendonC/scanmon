"""The species design call is streamed and timed: first byte, name known, body spec known, done."""

from __future__ import annotations

import asyncio
import json
import logging
from pathlib import Path

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.scan_jobs import ScanJobStore
from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.domain.shell_worker import AsyncShellGenesisWorker
from scanmon_gateway.domain.species_growth import GrowthRepository, make_mock_shell_synthesizer
from scanmon_gateway.providers.base import ImagePrecheckResult, ProviderMeta, VisionToIRResult
from scanmon_gateway.providers.deterministic_fixture import DeterministicFixtureVisionProvider
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from tests.conftest import make_test_webp
from tests.test_species_growth import _mk_ir

BASE_URL = "http://127.0.0.1:8787"
JOB_HEADERS = {"Content-Type": "image/webp", "X-Player-Id": "player_timing", "X-Scan-Job": "true"}

# One whole design reply in the order the model writes it (the order of the wire schema).
DESIGN_WIRE: dict = {
    "species_slug": "strumhollow",
    "display_name": "Strumhollow",
    "taxonomic_order": "order_stringed_resonators",
    "rig_archetype": "biped_hopper",
    "chassis_form": "RESONATOR",
    "passive_id": "passive_soundbox_overtone_hum",
    "base_stats_5": [68, 64, 72, 70, 76],
    "object_to_anatomy_mapping": {
        "source_object_archetype": "wooden acoustic guitar",
        "torso_shell": "Hourglass spruce soundboard carapace with a carved rosette rim.",
        "head_crest": "Slotted rosewood headstock crown with brass tuning-peg fins.",
        "limbs_locomotion": "Rhythmic strumming bipedal feet.",
        "tail_appendage": "Tapered fretted neck ribbon.",
        "material_contrast": "Satin tonewood against bronze fretwire.",
    },
    "shell_spec": {
        "archetype_motif": "musical_instrument",
        "scales_whd_bevel": [1.1, 1.2, 0.8, 0.12],
        "crest_style": "tuning_peg_crown",
        "specular_zone": "metallic_rim",
        "colors_rgb_9": [0.64, 0.38, 0.18, 0.86, 0.70, 0.44, 0.22, 0.14, 0.10],
        "detail_note": "Arched spruce soundbox with a round sound hole.",
    },
    "abilities": [
        {"display_name": "Pluck Jab", "primary_channel": "Acoustic", "secondary_channel": "Kinetic"},
        {"display_name": "Chord Burst", "primary_channel": "Acoustic", "secondary_channel": "Kinetic"},
        {"display_name": "Fret Slide", "primary_channel": "Kinetic", "secondary_channel": "Acoustic"},
        {"display_name": "Resonant Finale", "primary_channel": "Acoustic", "secondary_channel": "Kinetic"},
    ],
    "lore_tagline_and_notes": [
        "Every footstep strums a warm wooden chord.",
        "Strumhollow amplifies taps inside its arched spruce soundbox.",
    ],
    "counterplay_tips": [
        "Interrupt the long windup of Resonant Finale.",
        "Stay out of the cone of Chord Burst.",
    ],
}

GUITAR_AXES = {
    "rigidity": 0.68,
    "elasticity": 0.35,
    "inertia_mass": 0.48,
    "conductivity": 0.08,
    "thermal_responsiveness": 0.24,
    "optical_reflectivity": 0.32,
    "acoustic_resonance": 0.92,
}


def sse(events: list[dict]) -> bytes:
    return "".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events).encode()


def design_stream_events(text: str, *, finish: bool = True, chunk: int = 41) -> list[dict]:
    """A streamed reply from a model that thinks first: thinking deltas, then the JSON text."""
    events: list[dict] = [
        {
            "type": "message_start",
            "message": {
                "id": "msg_design_001",
                "usage": {
                    "input_tokens": 640,
                    "output_tokens": 1,
                    "cache_read_input_tokens": 2800,
                    "cache_creation_input_tokens": 0,
                },
            },
        },
        {"type": "content_block_start", "index": 0, "content_block": {"type": "thinking"}},
        {
            "type": "content_block_delta",
            "index": 0,
            "delta": {"type": "thinking_delta", "thinking": "A guitar: resonant, stringed."},
        },
        {"type": "content_block_stop", "index": 0},
        {"type": "content_block_start", "index": 1, "content_block": {"type": "text", "text": ""}},
    ]
    events += [
        {
            "type": "content_block_delta",
            "index": 1,
            "delta": {"type": "text_delta", "text": text[i : i + chunk]},
        }
        for i in range(0, len(text), chunk)
    ]
    if finish:
        events += [
            {"type": "content_block_stop", "index": 1},
            {
                "type": "message_delta",
                "delta": {"stop_reason": "end_turn"},
                "usage": {"output_tokens": 5100},
            },
            {"type": "message_stop"},
        ]
    return events


def design_transport(seen_payloads: list[dict] | None = None, wire: dict | None = None):
    def handler(request: httpx.Request) -> httpx.Response:
        if seen_payloads is not None:
            seen_payloads.append(json.loads(request.content))
        return httpx.Response(
            200,
            content=sse(design_stream_events(json.dumps(wire or DESIGN_WIRE))),
            headers={"content-type": "text/event-stream"},
        )

    return httpx.MockTransport(handler)


def guitar_ir(scan_id: str = "scan_guitar_timing_001"):
    return _mk_ir(
        scan_id=scan_id,
        category="wooden acoustic guitar",
        dominant_material="organic_fibrous",
        topologies=[("stringed", 0.96), ("hollow_vessel", 0.84)],
        axes=GUITAR_AXES,
        longest_cm=98.0,
    )


class GuitarVision(DeterministicFixtureVisionProvider):
    """A vision double that always sees an object the index has never held."""

    async def extract_ir(
        self, image_bytes, scan_id, precheck: ImagePrecheckResult, **kwargs
    ) -> VisionToIRResult:
        ir = guitar_ir(scan_id)
        ir = ir.model_copy(
            update={
                "integrity_attestation": ir.integrity_attestation.model_copy(
                    update={"pdq_hash_hex": precheck.pdq_hash_hex}
                )
            }
        )
        return VisionToIRResult(
            ir=ir, meta=ProviderMeta("vision_stub", "stub", True, 0, 0, 0, 0, 0, 1)
        )


def make_settings(tmp_path: Path, **overrides) -> GatewaySettings:
    defaults = dict(
        vision_provider="fixture",
        daily_budget_usd=2.50,
        db_path=tmp_path / "gateway.sqlite3",
        blob_dir=tmp_path / "blobs",
        shells_dir=tmp_path / "shells",
        allow_lan=False,
        daily_novel_scan_cap=12,
        require_exact_784=True,
    )
    defaults.update(overrides)
    return GatewaySettings(**defaults)


def new_species_app(tmp_path: Path, *, seen_payloads: list[dict] | None = None, **overrides):
    return create_app(
        settings=make_settings(tmp_path, **overrides),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=design_transport(seen_payloads)
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )


async def poll_until(client: httpx.AsyncClient, job_id: str, done, limit: int = 500) -> dict:
    for _ in range(limit):
        body = (await client.get(f"/v1/scans/jobs/{job_id}")).json()
        if done(body):
            return body
        await asyncio.sleep(0.01)
    raise AssertionError("scan job never reached the awaited state")


@pytest.mark.asyncio
async def test_design_reply_is_streamed_and_its_fields_arrive_in_order(caplog):
    seen_payloads: list[dict] = []
    partials: list[list[str]] = []
    synth = OpusGenesisSynthesizer(
        api_key="sk-ant-test-key", transport=design_transport(seen_payloads)
    )
    with caplog.at_level(logging.INFO, logger="uvicorn.error"):
        result = await synth.synthesize_species(
            ir=guitar_ir(),
            object_archetype_key="acoustic_guitar",
            shrunk_axes=GUITAR_AXES,
            existing_species_names=[],
            on_partial=lambda fields: partials.append(list(fields)),
        )

    assert seen_payloads[0]["stream"] is True
    assert result.proposal.display_name == "Strumhollow"
    # Fields are reported whole and in the order written: the name second, the body spec ninth.
    assert partials[0] == ["species_slug"]
    assert partials[1] == ["species_slug", "display_name"]
    with_body = next(p for p in partials if "shell_spec" in p)
    assert with_body[-1] == "shell_spec" and len(with_body) == 9
    # Once the body spec is whole the reply is no longer parsed on every chunk.
    assert partials[-1] == with_body

    timing = result.timing
    assert timing is not None
    assert set(timing) >= {"first_byte_ms", "first_text_ms", "name_ms", "body_spec_ms", "total_ms"}
    assert (
        timing["first_byte_ms"]
        <= timing["first_text_ms"]
        <= timing["name_ms"]
        <= timing["body_spec_ms"]
        <= timing["total_ms"]
    )
    # Cost is read from the streamed usage: 640 in, 5100 out, 2800 cache read.
    assert result.meta.output_tokens == 5100
    assert result.meta.cost_micro_usd == 640 * 4 + 5100 * 20 + round(2800 * 0.2)

    lines = [r.getMessage() for r in caplog.records if "species design timing" in r.getMessage()]
    assert len(lines) == 1
    for key in ("first_byte_ms=", "first_text_ms=", "name_ms=", "body_spec_ms=", "total_ms="):
        assert key in lines[0]
    assert "output_tokens=5100" in lines[0]


@pytest.mark.asyncio
async def test_a_stream_that_breaks_is_retried_and_the_second_reply_is_kept_whole():
    attempts = 0
    renamed = {**DESIGN_WIRE, "species_slug": "twangbox", "display_name": "Twangbox"}

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        if attempts == 1:
            # Breaks off after the name: no message_stop.
            cut = json.dumps(DESIGN_WIRE)[:120]
            body = sse(design_stream_events(cut, finish=False))
        else:
            body = sse(design_stream_events(json.dumps(renamed)))
        return httpx.Response(200, content=body, headers={"content-type": "text/event-stream"})

    async def no_sleep(_seconds: float) -> None:
        return None

    names: list[str] = []
    restarts: list[int] = []
    synth = OpusGenesisSynthesizer(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler), sleep_fn=no_sleep
    )
    result = await synth.synthesize_species(
        ir=guitar_ir(),
        object_archetype_key="acoustic_guitar",
        shrunk_axes=GUITAR_AXES,
        existing_species_names=[],
        on_partial=lambda fields: names.extend(
            [fields["display_name"]] if "display_name" in fields else []
        ),
        on_restart=lambda: restarts.append(len(names)),
    )
    assert attempts == 2
    # A listener was told "Strumhollow", then that the reply was started again, then the name
    # the second reply chose. The species is the second reply, whole.
    assert names[0] == "Strumhollow" and names[-1] == "Twangbox"
    assert restarts == [names.index("Twangbox")]
    assert result.proposal.display_name == "Twangbox"
    assert result.proposal.species_slug == "twangbox"


@pytest.mark.asyncio
async def test_new_species_scan_job_carries_design_and_body_timing(tmp_path, caplog):
    app = new_species_app(tmp_path)
    transport = httpx.ASGITransport(app=app)
    with caplog.at_level(logging.INFO, logger="uvicorn.error"):
        async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
            started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
            assert started.status_code == 202
            job_id = started.json()["job_id"]
            done = await poll_until(client, job_id, lambda b: b["status"] != "running")
            assert done["status"] == "done", done["error"]
            assert done["result"]["growth_branch"] == "FIRST_DISCOVERY_GENESIS"
            # The body is built after the creature is returned; its marks land on the same job.
            final = await poll_until(client, job_id, lambda b: "body_done" in b["timing"])

    marks = final["timing"]
    for name in (
        "design_sent",
        "design_first_byte",
        "design_first_text",
        "design_name",
        "design_body_spec",
        "design_done",
        "body_start",
        "body_done",
    ):
        assert name in marks, name
    assert marks["design_sent"] <= marks["design_first_byte"] <= marks["design_name"]
    assert marks["design_name"] <= marks["design_body_spec"] <= marks["design_done"]
    assert marks["body_start"] <= marks["body_done"]
    stage_at = {s["id"]: s["at_ms"] for s in final["stages"]}
    assert stage_at["designing_species"] <= marks["design_sent"] <= stage_at["building_body"]

    body_lines = [r.getMessage() for r in caplog.records if "species body timing" in r.getMessage()]
    assert len(body_lines) == 1
    for key in ("wait_ms=", "build_ms=", "save_ms=", "total_ms=", "ok=True"):
        assert key in body_lines[0]


@pytest.mark.asyncio
async def test_known_object_scan_job_has_an_empty_timing_table(tmp_path):
    app = create_app(settings=make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        done = await poll_until(client, started.json()["job_id"], lambda b: b["status"] != "running")
        assert done["status"] == "done"
        assert done["timing"] == {}


def test_job_marks_keep_the_first_time_and_outlive_the_job() -> None:
    job = ScanJobStore().create("p1")
    job.mark("design_sent", at_ms=40)
    job.mark("design_sent", at_ms=90)
    job.finish({"ok": True})
    job.mark("body_done")
    public = job.to_public()
    assert public["timing"]["design_sent"] == 40
    assert public["timing"]["body_done"] >= 0
    # elapsed_ms still stops at the moment the creature was ready.
    assert public["elapsed_ms"] == job.to_public()["elapsed_ms"]


@pytest.mark.asyncio
async def test_shell_worker_reports_body_start_and_end(tmp_path):
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    events: list[str] = []
    worker = AsyncShellGenesisWorker(
        growth_repo=repo,
        shells_out_dir=tmp_path / "shells",
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    worker.enqueue(
        shell_spec_payload={
            "species_id": "species_never_saved",
            "species_slug": "never_saved",
            "display_name": "Never Saved",
        },
        on_event=events.append,
    )
    jobs = await worker.drain()
    # The species was never saved, so the build cannot be recorded: the failure is reported.
    assert events[0] == "body_start"
    assert events[-1] in {"body_done", "body_failed"}
    assert jobs[0].status in {"ready", "failed"}


@pytest.mark.asyncio
async def test_health_says_whether_species_design_is_on(tmp_path):
    app = new_species_app(tmp_path)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        health = (await client.get("/health")).json()
    assert health["species_design"] == {
        "enabled": True,
        "model_id": "claude-opus-5-5",
        "is_mock": False,
        "settings": {
            "effort": "default",
            "speed": "standard",
            "thinking": "default",
            "cache_ttl": "5m",
        },
        "early_body_build": False,
    }
    assert health["model_calls_billed"] is True

    plain = create_app(settings=make_settings(tmp_path / "plain"))
    transport = httpx.ASGITransport(app=plain)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        health = (await client.get("/health")).json()
    assert health["species_design"]["enabled"] is False
    assert health["model_calls_billed"] is False
