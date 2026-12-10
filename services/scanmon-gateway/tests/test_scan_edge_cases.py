"""Cases the two audits of the scan wait work found untested: a refused photo makes no design
call, two players find the same new kind at once, a known kind turns up in a new material, and
a photo that was read before is scanned by someone else."""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.anthropic_claude import AnthropicClaudeVisionProvider
from scanmon_gateway.providers.base import VisionToIRResult
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from tests.conftest import make_test_webp
from tests.test_species_design_timing import (
    BASE_URL,
    JOB_HEADERS,
    GuitarVision,
    design_transport,
    make_settings,
    new_species_app,
    poll_until,
)
from tests.test_stream_failures import scripted_transport
from tests.test_stream_restarts import METAL, vision_reply


# Two scans of one new kind at the same moment: the second waits for the first and matches it.
DESIGN_CALLS_FOR_TWO_FINDERS = 1


def agrees(job: dict) -> bool:
    """A finished job's preview is nothing, or says what the creature turned out to be."""
    preview = job["species_preview"]
    if preview is None:
        return True
    result = job["result"]
    same_species = preview["species_id"] in (None, result["blueprint"]["species_id"])
    same_kind = "first_discovery" not in result or bool(result["first_discovery"]) == bool(
        preview["first_discovery"]
    )
    return same_species and same_kind


class RefusingGuitarVision(GuitarVision):
    """Reads a new kind of object, and refuses it."""

    def __init__(self, **attestation) -> None:
        super().__init__()
        self._attestation = attestation

    async def extract_ir(self, image_bytes, scan_id, precheck, **kwargs):
        res = await super().extract_ir(image_bytes, scan_id, precheck, **kwargs)
        refused = res.ir.integrity_attestation.model_copy(update=self._attestation)
        return VisionToIRResult(
            ir=res.ir.model_copy(update={"integrity_attestation": refused}), meta=res.meta
        )


@pytest.mark.asyncio
@pytest.mark.parametrize(
    "attestation",
    [{"safety_verdict": "reject_human_minor"}, {"ip_risk_level": "protected_character"}],
    ids=["unsafe", "protected_character"],
)
async def test_a_refused_photo_makes_no_design_call_and_shows_no_timing_of_one(
    tmp_path, attestation
):
    design_requests: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path),
        provider=RefusingGuitarVision(**attestation),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=design_transport(design_requests)
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        done = await poll_until(client, started.json()["job_id"], lambda b: b["status"] != "running")
        health = (await client.get("/health")).json()

    assert done["status"] == "failed" and done["error"]["status_code"] == 422
    assert design_requests == []
    assert health["today_spend_usd"] == 0
    assert done["seen"] is None and done["species_preview"] is None and done["result"] is None
    assert [m for m in done["timing"] if m.startswith(("design_", "species_", "body_"))] == []
    assert [s["id"] for s in done["stages"] if s["id"] in {"seen", "designing_species"}] == []


@pytest.mark.asyncio
async def test_two_players_finding_the_same_new_kind_at_once_both_get_a_creature(tmp_path):
    design_requests: list[dict] = []
    app = new_species_app(tmp_path, seen_payloads=design_requests)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        starts = await asyncio.gather(
            *(
                client.post(
                    "/v1/scans",
                    content=make_test_webp(fg_rgb=colour),
                    headers={**JOB_HEADERS, "X-Player-Id": player},
                )
                for player, colour in (("player_a", (200, 60, 40)), ("player_b", (40, 60, 200)))
            )
        )
        jobs = [
            await poll_until(client, s.json()["job_id"], lambda b: b["status"] != "running")
            for s in starts
        ]

    assert [j["status"] for j in jobs] == ["done", "done"], [j["error"] for j in jobs]
    # Each job's preview is its own creature's species, or was taken back: never the other's.
    assert all(agrees(j) for j in jobs)
    # One species, found first by one of them: no second, numbered copy of the same kind.
    assert {j["result"]["blueprint"]["species_id"] for j in jobs} == {"species_strumhollow"}
    assert sorted(j["result"]["first_discovery"] for j in jobs) == [False, True]
    assert len(design_requests) == DESIGN_CALLS_FOR_TWO_FINDERS


@pytest.mark.asyncio
async def test_a_known_kind_in_a_new_material_never_shows_the_old_materials_species(tmp_path):
    design_requests: list[dict] = []
    vision = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        transport=scripted_transport([], [vision_reply(material_family_dist=METAL)]),
    )
    app = create_app(
        settings=make_settings(tmp_path),
        provider=vision,
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=design_transport(design_requests)
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        done = await poll_until(client, started.json()["job_id"], lambda b: b["status"] != "running")

    assert done["status"] == "done", done["error"]
    assert agrees(done)
    # A metal mug is a variant of the mug, made without a design call. Its id and name are
    # not final while the photo is read, so the preview gives the kind and leaves them out:
    # the ceramic mug's species is never shown for it.
    assert done["result"]["growth_branch"] == "MATERIAL_FORM_VARIANT"
    assert done["result"]["blueprint"]["species_id"] == "species_kilnmug_metal_alloy"
    assert done["species_preview"] == {
        "first_discovery": False,
        "object_kind": "coffee_mug",
        "species_id": None,
        "display_name": None,
        "body_family": None,
    }
    assert design_requests == []


@pytest.mark.asyncio
async def test_a_photo_read_before_is_not_read_again_and_its_preview_agrees(tmp_path):
    vision_requests: list[dict] = []
    vision = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key",
        transport=scripted_transport(vision_requests, [vision_reply()]),
    )
    app = create_app(settings=make_settings(tmp_path), provider=vision)
    transport = httpx.ASGITransport(app=app)
    photo = make_test_webp()
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        jobs = []
        for player in ("player_a", "player_b"):
            started = await client.post(
                "/v1/scans", content=photo, headers={**JOB_HEADERS, "X-Player-Id": player}
            )
            jobs.append(
                await poll_until(
                    client, started.json()["job_id"], lambda b: b["status"] != "running"
                )
            )

    assert [j["status"] for j in jobs] == ["done", "done"], [j["error"] for j in jobs]
    assert len(vision_requests) == 1  # the second player's scan came from the cache
    assert all(agrees(j) for j in jobs)
    first, second = (j["result"]["blueprint"]["species_id"] for j in jobs)
    assert first == second
    # No stream on the cached path, so nothing is shared early; the result says it all.
    assert jobs[1]["species_preview"] is None
    assert json.dumps(jobs[1]["seen"]) == json.dumps(jobs[0]["seen"])
