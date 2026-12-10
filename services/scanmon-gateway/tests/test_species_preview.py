"""`species_preview` on a scan job: what is final about the species, shared before the creature."""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.scan_jobs import ScanJobStore, known_species_preview
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.base import ImagePrecheckResult, ProviderMeta, VisionToIRResult
from scanmon_gateway.providers.deterministic_fixture import DeterministicFixtureVisionProvider
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from tests.conftest import make_species_ir, make_test_webp
from tests.test_species_design_timing import (
    BASE_URL,
    DESIGN_WIRE,
    JOB_HEADERS,
    GuitarVision,
    design_transport,
    make_settings,
    new_species_app,
    poll_until,
)

MUG = {"species_id": "species_kilnmug", "display_name": "Kilnmug", "body_family": "biped_hopper"}
CERAMIC = {
    "ceramic_mineral": 0.9, "metal_alloy": 0.02, "glass_crystalline": 0.04, "polymer_plastic": 0.01,
    "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.01,
}  # fmt: skip
SAFE = {"safety_verdict": "safe", "ip_risk_level": "none", "screen_recapture_risk": 0.03}
LABELLED = {**SAFE, "object_category_generic": "glazed stoneware coffee mug"}
KIND_PICKED = {**LABELLED, "known_kind": "coffee_mug"}
MATERIAL_READ = {
    **KIND_PICKED,
    "topology_tags": ["hollow_vessel"],
    "estimated_longest_axis_cm": 11.5,
    "material_family_dist": CERAMIC,
}


def species_of(kind: str, material: str) -> dict | None:
    return dict(MUG) if (kind, material) == ("coffee_mug", "ceramic_mineral") else None


def preview_of(fields: dict) -> dict | None:
    return known_species_preview(fields, known_kinds={"coffee_mug"}, species_of_kind=species_of)


def test_nothing_about_the_species_is_shared_until_the_object_has_passed() -> None:
    assert preview_of({}) is None
    assert preview_of(LABELLED) is None
    # A valid pick changes nothing while a verdict is missing or the object is refused.
    assert preview_of({"known_kind": "coffee_mug"}) is None
    assert preview_of({"safety_verdict": "safe", "known_kind": "coffee_mug"}) is None
    for verdict, ip in (
        ("reject_human_minor", "none"),
        ("reject_pii", "brand_logo"),
        ("safe", "protected_character"),
    ):
        refused = {**MATERIAL_READ, "safety_verdict": verdict, "ip_risk_level": ip}
        assert preview_of(refused) is None
    # A pick that is not one of the kinds the model was shown says nothing.
    assert preview_of({**KIND_PICKED, "known_kind": "none"}) is None
    assert preview_of({**KIND_PICKED, "known_kind": "space_station"}) is None
    assert preview_of({**KIND_PICKED, "known_kind": 7}) is None


def test_a_known_kind_is_shared_at_the_pick_and_the_species_once_the_material_is_read() -> None:
    assert preview_of({**KIND_PICKED, "ip_risk_level": "brand_logo"}) == {
        "first_discovery": False,
        "object_kind": "coffee_mug",
        "species_id": None,
        "display_name": None,
        "body_family": None,
    }
    assert preview_of(MATERIAL_READ) == {
        "first_discovery": False,
        "object_kind": "coffee_mug",
        **MUG,
    }
    # The same kind in a material the index does not hold becomes a new variant: its id and
    # name are not final yet, so they are not shared.
    steel = {**MATERIAL_READ, "material_family_dist": {**CERAMIC, "metal_alloy": 5.0}}
    assert preview_of(steel)["species_id"] is None
    # A half-written value of the wrong kind shares the kind and waits for the rest.
    assert preview_of({**MATERIAL_READ, "material_family_dist": {"ceramic_mineral": "lots"}}) == (
        preview_of(KIND_PICKED)
    )


def test_a_preview_only_gains_facts_and_a_contradiction_withdraws_it() -> None:
    job = ScanJobStore().create("p1")
    assert job.to_public()["species_preview"] is None
    job.set_species_preview(preview_of(KIND_PICKED))
    job.set_species_preview(preview_of(MATERIAL_READ))
    assert job.to_public()["species_preview"]["species_id"] == "species_kilnmug"
    # A later, emptier preview takes nothing back.
    job.set_species_preview(preview_of(KIND_PICKED))
    assert job.to_public()["species_preview"]["display_name"] == "Kilnmug"
    assert "species_preview" in job.to_public()["timing"]
    assert "species_named" in job.to_public()["timing"]

    # The reply was started again and now names another species: the preview is withdrawn and
    # stays withdrawn, so the client never sees it flip to something else.
    job.set_species_preview({**preview_of(MATERIAL_READ), "species_id": "species_other"})
    assert job.to_public()["species_preview"] is None
    job.set_species_preview(preview_of(MATERIAL_READ))
    assert job.to_public()["species_preview"] is None

    # A result that disagrees with the preview wins, and the preview is cleared.
    other = ScanJobStore().create("p1")
    other.set_species_preview(preview_of(MATERIAL_READ))
    other.finish({"first_discovery": False, "blueprint": {"species_id": "species_voltcoil"}})
    assert other.to_public()["species_preview"] is None
    agreed = ScanJobStore().create("p1")
    agreed.set_species_preview(preview_of(MATERIAL_READ))
    agreed.finish({"first_discovery": False, "blueprint": {"species_id": "species_kilnmug"}})
    assert agreed.to_public()["species_preview"]["species_id"] == "species_kilnmug"


class SteppedVision(DeterministicFixtureVisionProvider):
    """A vision double whose reply arrives field by field, pausing where the test says."""

    supports_partial = True
    supports_known_kinds = True

    def __init__(self, steps: list[dict], *, safety_verdict: str = "safe") -> None:
        super().__init__()
        self.steps = steps
        self.gates = [asyncio.Event() for _ in steps]
        self.safety_verdict = safety_verdict
        self.known_kinds_seen: list[tuple[str, str]] | None = None

    async def extract_ir(
        self,
        image_bytes,
        scan_id,
        precheck: ImagePrecheckResult,
        *,
        on_partial=None,
        known_kinds=None,
        **kwargs,
    ) -> VisionToIRResult:
        self.known_kinds_seen = known_kinds
        for fields, gate in zip(self.steps, self.gates):
            if on_partial is not None:
                on_partial(fields)
            await gate.wait()
        ir = make_species_ir(
            "kilnmug",
            scan_id=scan_id,
            pdq_hex=precheck.pdq_hash_hex,
            safety_verdict=self.safety_verdict,
        )
        return VisionToIRResult(
            ir=ir,
            meta=ProviderMeta("vision_stub", "stub", True, 0, 0, 0, 0, 0, 1),
            known_kind="coffee_mug",
        )


@pytest.mark.asyncio
async def test_known_object_job_shares_the_species_while_the_photo_is_still_being_read(tmp_path):
    vision = SteppedVision([KIND_PICKED, MATERIAL_READ])
    app = create_app(settings=make_settings(tmp_path), provider=vision)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]

        at_pick = await poll_until(client, job_id, lambda b: b["species_preview"] is not None)
        assert at_pick["status"] == "running" and at_pick["stage"] == "looking"
        assert at_pick["species_preview"] == {
            "first_discovery": False,
            "object_kind": "coffee_mug",
            "species_id": None,
            "display_name": None,
            "body_family": None,
        }
        assert ("coffee_mug", "coffee cup mug beverage drinkware stein") in vision.known_kinds_seen

        vision.gates[0].set()
        named = await poll_until(
            client, job_id, lambda b: (b["species_preview"] or {}).get("species_id")
        )
        assert named["status"] == "running" and named["result"] is None
        vision.gates[1].set()
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")

    assert done["status"] == "done"
    preview = done["species_preview"]
    result = done["result"]
    # Everything the preview said is what the creature turned out to be.
    assert preview["species_id"] == result["blueprint"]["species_id"] == "species_kilnmug"
    assert preview["display_name"] == result["blueprint"]["display_name"]
    assert preview["body_family"] == result["m1_playable_rig"]
    assert preview["first_discovery"] is result["first_discovery"] is False
    assert result["growth_branch"] == "CORE_SPECIES_MATCH"
    assert done["timing"]["species_preview"] <= done["timing"]["species_named"]
    seen_at = next(s["at_ms"] for s in done["stages"] if s["id"] == "seen")
    assert done["timing"]["species_named"] <= seen_at


@pytest.mark.asyncio
async def test_a_refused_photo_never_gets_a_species_preview(tmp_path):
    refused = {**MATERIAL_READ, "safety_verdict": "reject_human_minor"}
    vision = SteppedVision([refused], safety_verdict="reject_human_minor")
    app = create_app(settings=make_settings(tmp_path), provider=vision)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        for _ in range(5):
            await asyncio.sleep(0.01)
            mid = (await client.get(f"/v1/scans/jobs/{job_id}")).json()
            assert mid["species_preview"] is None
        vision.gates[0].set()
        failed = await poll_until(client, job_id, lambda b: b["status"] != "running")
    assert failed["status"] == "failed" and failed["error"]["status_code"] == 422
    assert failed["species_preview"] is None and failed["seen"] is None


@pytest.mark.asyncio
async def test_new_species_job_shares_the_name_before_the_design_reply_is_whole(tmp_path):
    release = asyncio.Event()
    text = json.dumps(DESIGN_WIRE)
    cut = text.index('"taxonomic_order"') + 30

    class TwoPartStream(httpx.AsyncByteStream):
        """The design reply in two parts: up to just past the name, then the rest on release."""

        async def __aiter__(self):
            from tests.test_species_design_timing import design_stream_events, sse

            events = design_stream_events(text)
            split = next(
                i
                for i, e in enumerate(events)
                if e["type"] == "content_block_delta"
                and e["delta"].get("type") == "text_delta"
                and sum(
                    len(x["delta"]["text"])
                    for x in events[: i + 1]
                    if x["type"] == "content_block_delta" and x["delta"].get("type") == "text_delta"
                )
                >= cut
            )
            yield sse(events[: split + 1])
            await release.wait()
            yield sse(events[split + 1 :])

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200, stream=TwoPartStream(), headers={"content-type": "text/event-stream"}
        )

    app = create_app(
        settings=make_settings(tmp_path),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=httpx.MockTransport(handler)
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        early = await poll_until(client, job_id, lambda b: b["species_preview"] is not None)
        # The design reply is not whole yet: the job is still designing.
        assert early["status"] == "running" and early["stage"] == "designing_species"
        assert early["species_preview"] == {
            "first_discovery": True,
            "object_kind": "acoustic_guitar",
            "species_id": "species_strumhollow",
            "display_name": "Strumhollow",
            "body_family": None,
        }
        release.set()
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")

    assert done["status"] == "done", done["error"]
    result = done["result"]
    assert done["species_preview"] == early["species_preview"]
    assert result["blueprint"]["species_id"] == "species_strumhollow"
    assert result["blueprint"]["display_name"] == "Strumhollow"
    assert result["first_discovery"] is True
    # Both on the job's own clock: the name was shared before the design step was over.
    stage_at = {stage["id"]: stage["at_ms"] for stage in done["stages"]}
    assert done["timing"]["species_named"] <= stage_at["building_body"]


@pytest.mark.asyncio
async def test_a_name_already_taken_gets_the_same_numbered_id_in_preview_and_result(tmp_path):
    app = new_species_app(tmp_path)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        first = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        await poll_until(client, first.json()["job_id"], lambda b: b["status"] != "running")

        # A second unseen kind for which the model happens to choose the same slug again.
        class PianoVision(GuitarVision):
            async def extract_ir(self, image_bytes, scan_id, precheck, **kwargs):
                res = await super().extract_ir(image_bytes, scan_id, precheck, **kwargs)
                observed = res.ir.observed.model_copy(
                    update={"object_category_generic": "upright piano"}
                )
                return VisionToIRResult(
                    ir=res.ir.model_copy(update={"observed": observed}), meta=res.meta
                )

        # A second server on the same database, whose vision double sees the piano.
        piano_app = create_app(
            settings=make_settings(tmp_path),
            provider=PianoVision(),
            genesis_provider=OpusGenesisSynthesizer(
                api_key="sk-ant-test-key", transport=design_transport()
            ),
            shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
        )
    transport = httpx.ASGITransport(app=piano_app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        second = await client.post(
            "/v1/scans",
            content=make_test_webp(fg_rgb=(20, 30, 40)),
            headers={**JOB_HEADERS, "X-Player-Id": "player_piano"},
        )
        done = await poll_until(client, second.json()["job_id"], lambda b: b["status"] != "running")

    assert done["status"] == "done", done["error"]
    assert done["result"]["growth_branch"] == "FIRST_DISCOVERY_GENESIS"
    assert done["species_preview"]["species_id"] == "species_strumhollow_2"
    assert done["result"]["blueprint"]["species_id"] == "species_strumhollow_2"


@pytest.mark.asyncio
async def test_the_real_vision_provider_streams_into_the_species_preview(tmp_path):
    from scanmon_gateway.providers.anthropic_claude import AnthropicClaudeVisionProvider
    from tests.test_providers import STREAM_WIRE, _sse, _stream_events

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            content=_sse(_stream_events(json.dumps(STREAM_WIRE))),
            headers={"content-type": "text/event-stream"},
        )

    vision = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler)
    )
    app = create_app(settings=make_settings(tmp_path), provider=vision)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        done = await poll_until(client, started.json()["job_id"], lambda b: b["status"] != "running")
    assert done["status"] == "done", done["error"]
    assert done["species_preview"] == {
        "first_discovery": False,
        "object_kind": "coffee_mug",
        "species_id": done["result"]["blueprint"]["species_id"],
        "display_name": done["result"]["blueprint"]["display_name"],
        "body_family": done["result"]["m1_playable_rig"],
    }
    assert done["result"]["growth_branch"] == "CORE_SPECIES_MATCH"
