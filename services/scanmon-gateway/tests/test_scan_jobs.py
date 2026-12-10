"""Polled scan jobs: real stages, facts read off the photo, visible failures."""

from __future__ import annotations

import asyncio
from pathlib import Path

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.scan_jobs import (
    SCAN_STAGES,
    ScanJobStore,
    partial_seen_from_wire,
    seen_facts_from_ir,
)
from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.domain.species_growth import GrowthRepository, route_and_compile_species
from scanmon_gateway.providers.base import ImagePrecheckResult, ProviderMeta, VisionToIRResult
from scanmon_gateway.providers.deterministic_fixture import DeterministicFixtureVisionProvider
from scanmon_gateway.providers.opus_genesis import DeterministicMockOpusGenesisProvider
from tests.conftest import make_species_ir, make_test_webp
from tests.test_species_growth import _mk_ir, make_mock_shell_synthesizer

BASE_URL = "http://127.0.0.1:8787"
JOB_HEADERS = {"Content-Type": "image/webp", "X-Player-Id": "player_jobs", "X-Scan-Job": "true"}


def _make_settings(tmp_path: Path, **overrides) -> GatewaySettings:
    defaults = dict(
        vision_provider="fixture",
        daily_budget_usd=2.50,
        db_path=tmp_path / "gateway.sqlite3",
        blob_dir=tmp_path / "blobs",
        allow_lan=False,
        daily_novel_scan_cap=12,
        require_exact_784=True,
    )
    defaults.update(overrides)
    return GatewaySettings(**defaults)


async def _poll_until_finished(client: httpx.AsyncClient, job_id: str, limit: int = 400) -> dict:
    for _ in range(limit):
        resp = await client.get(f"/v1/scans/jobs/{job_id}")
        assert resp.status_code == 200
        body = resp.json()
        if body["status"] != "running":
            return body
        await asyncio.sleep(0.01)
    raise AssertionError("scan job never finished")


@pytest.mark.asyncio
async def test_scan_job_answers_at_once_then_reports_stages_and_the_creature(tmp_path):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post(
            "/v1/scans", content=make_test_webp(fg_rgb=(188, 88, 54)), headers=JOB_HEADERS
        )
        assert started.status_code == 202
        first = started.json()
        assert first["job_id"].startswith("job_")
        assert first["status"] == "running"
        assert first["stages"][0]["id"] == "received"
        assert first["result"] is None and first["error"] is None

        done = await _poll_until_finished(client, first["job_id"])
        assert done["status"] == "done" and done["stage"] == "done"
        ids = [s["id"] for s in done["stages"]]
        assert ids[0] == "received" and ids[-1] == "done"
        for must in ("looking", "seen", "matching", "saving"):
            assert must in ids
        assert ids.index("looking") < ids.index("seen") < ids.index("matching") < ids.index("saving")
        order = list(SCAN_STAGES)
        assert ids == sorted(ids, key=order.index)
        stamps = [s["at_ms"] for s in done["stages"]]
        assert stamps == sorted(stamps)
        assert all(s["label"] == SCAN_STAGES[s["id"]] for s in done["stages"])

        result = done["result"]
        assert result["encounter_mode"] == "NOVEL_HATCH"
        assert result["blueprint"]["specimen_id"].startswith("spc_")
        assert "first_discovery" in result and "pioneer_player_id" in result

        seen = done["seen"]
        assert seen == result["seen"]
        assert 2 <= len(seen["object_label"]) <= 80
        assert [t["id"] for t in seen["traits"]] == [
            "rigidity",
            "elasticity",
            "inertia_mass",
            "conductivity",
            "thermal_responsiveness",
            "optical_reflectivity",
            "acoustic_resonance",
        ]
        assert all(0.0 <= t["value"] <= 1.0 for t in seen["traits"])
        assert 1 <= len(seen["materials"]) <= 3
        assert seen["materials"] == sorted(seen["materials"], key=lambda m: m["share"], reverse=True)
        assert all(len(c["hex"]) == 7 and c["hex"].startswith("#") for c in seen["palette"])


@pytest.mark.asyncio
async def test_plain_scan_still_answers_in_one_reply_and_carries_the_seen_facts(tmp_path):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        resp = await client.post(
            "/v1/scans",
            content=make_test_webp(fg_rgb=(60, 140, 90)),
            headers={"Content-Type": "image/webp", "X-Player-Id": "player_plain"},
        )
        assert resp.status_code == 200
        body = resp.json()
        assert body["encounter_mode"] == "NOVEL_HATCH"
        assert len(body["seen"]["traits"]) == 7
        assert "job_id" not in body


@pytest.mark.asyncio
async def test_scan_job_of_a_known_object_says_it_was_recognised(tmp_path):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    img = make_test_webp(fg_rgb=(120, 60, 200))
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        first = await client.post("/v1/scans", content=img, headers=JOB_HEADERS)
        await _poll_until_finished(client, first.json()["job_id"])
        again = await client.post("/v1/scans", content=img, headers=JOB_HEADERS)
        done = await _poll_until_finished(client, again.json()["job_id"])
        assert done["status"] == "done"
        assert [s["id"] for s in done["stages"]] == ["received", "recognised", "done"]
        assert done["result"]["encounter_mode"] == "RE_ENCOUNTER"


@pytest.mark.asyncio
async def test_scan_job_stays_running_while_the_model_is_thinking(tmp_path):
    release = asyncio.Event()

    class SlowProvider(DeterministicFixtureVisionProvider):
        async def extract_ir(self, image_bytes, scan_id, precheck, **kwargs) -> VisionToIRResult:
            await release.wait()
            return await super().extract_ir(image_bytes, scan_id, precheck, **kwargs)

    app = create_app(settings=_make_settings(tmp_path), provider=SlowProvider())
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post(
            "/v1/scans", content=make_test_webp(fg_rgb=(20, 90, 160)), headers=JOB_HEADERS
        )
        job_id = started.json()["job_id"]
        for _ in range(5):
            await asyncio.sleep(0.01)
            mid = (await client.get(f"/v1/scans/jobs/{job_id}")).json()
            assert mid["status"] == "running"
        assert mid["stage"] == "looking"
        assert mid["seen"] is None and mid["result"] is None
        assert mid["elapsed_ms"] >= 40
        release.set()
        done = await _poll_until_finished(client, job_id)
        assert done["status"] == "done"


@pytest.mark.asyncio
async def test_scan_job_failure_is_reported_with_its_reason(tmp_path):
    class RejectingProvider(DeterministicFixtureVisionProvider):
        async def extract_ir(
            self, image_bytes, scan_id, precheck: ImagePrecheckResult, **kwargs
        ) -> VisionToIRResult:
            ir = make_species_ir(
                "kilnmug",
                scan_id=scan_id,
                pdq_hex=precheck.pdq_hash_hex,
                safety_verdict="reject_human_minor",
            )
            return VisionToIRResult(
                ir=ir, meta=ProviderMeta("reject_stub", "stub", True, 0, 0, 0, 0, 0, 1)
            )

    class BrokenProvider(DeterministicFixtureVisionProvider):
        async def extract_ir(self, image_bytes, scan_id, precheck, **kwargs) -> VisionToIRResult:
            raise RuntimeError("boom")

    app = create_app(settings=_make_settings(tmp_path), provider=RejectingProvider())
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        assert started.status_code == 202
        failed = await _poll_until_finished(client, started.json()["job_id"])
        assert failed["status"] == "failed"
        assert failed["error"]["status_code"] == 422
        assert failed["error"]["detail"]["safety_verdict"] == "reject_human_minor"
        assert failed["result"] is None
        # Facts about a rejected photo are never shared.
        assert failed["seen"] is None

    broken_app = create_app(settings=_make_settings(tmp_path / "b"), provider=BrokenProvider())
    transport = httpx.ASGITransport(app=broken_app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        failed = await _poll_until_finished(client, started.json()["job_id"])
        assert failed["status"] == "failed"
        assert failed["error"]["status_code"] == 500
        assert "boom" not in str(failed["error"]["detail"])


@pytest.mark.asyncio
async def test_bad_photo_is_refused_before_any_job_starts_and_unknown_job_is_404(tmp_path):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        bad = await client.post("/v1/scans", content=b"not an image", headers=JOB_HEADERS)
        assert bad.status_code == 422
        missing = await client.get("/v1/scans/jobs/job_does_not_exist")
        assert missing.status_code == 404


@pytest.mark.asyncio
async def test_first_discovery_reports_species_design_and_body_build(tmp_path: Path) -> None:
    repo = GrowthRepository(tmp_path / "growth.sqlite3")
    stages: list[str] = []
    guitar_ir = _mk_ir(
        scan_id="scan_guitar_stage_001",
        category="wooden acoustic guitar",
        dominant_material="organic_fibrous",
        topologies=[("stringed", 0.96), ("hollow_vessel", 0.84)],
        axes={
            "rigidity": 0.68,
            "elasticity": 0.35,
            "inertia_mass": 0.48,
            "conductivity": 0.08,
            "thermal_responsiveness": 0.24,
            "optical_reflectivity": 0.32,
            "acoustic_resonance": 0.92,
        },
        longest_cm=98.0,
    )
    res = await route_and_compile_species(
        ir=guitar_ir,
        player_id="player_musician",
        repo=repo,
        genesis_provider=DeterministicMockOpusGenesisProvider(),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
        shells_out_dir=tmp_path / "shells",
        on_stage=stages.append,
    )
    assert res.branch == "FIRST_DISCOVERY_GENESIS"
    assert stages == ["designing_species", "building_body"]

    # A second scan of the same kind of object matches the new species: nothing is designed.
    stages.clear()
    again = await route_and_compile_species(
        ir=guitar_ir.model_copy(update={"scan_id": "scan_guitar_stage_002"}),
        player_id="player_other",
        repo=repo,
        genesis_provider=DeterministicMockOpusGenesisProvider(),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
        shells_out_dir=tmp_path / "shells",
        on_stage=stages.append,
    )
    assert again.branch != "FIRST_DISCOVERY_GENESIS"
    assert stages == []


def test_seen_facts_and_job_store_limits() -> None:
    seen = seen_facts_from_ir(make_species_ir("kilnmug"))
    assert seen["materials"][0]["family"] == "ceramic_mineral"
    assert seen["longest_axis_cm"] > 0

    store = ScanJobStore(ttl_s=10.0, max_jobs=3)
    a = store.create("p1")
    a.enter_stage("looking")
    a.enter_stage("looking")
    a.enter_stage("not_a_stage")
    assert [s["id"] for s in a.stages] == ["received", "looking"]
    a.finish({"ok": True})
    a.enter_stage("saving")
    assert [s["id"] for s in a.stages] == ["received", "looking", "done"]
    b = store.create("p1")
    b.fail(503, "busy")
    assert b.to_public()["error"] == {"status_code": 503, "detail": "busy"}
    running = store.create("p1")
    # Over the cap: the oldest finished job goes, a running one never does.
    store.create("p2")
    assert store.get(a.job_id) is None
    assert store.get(running.job_id) is not None
    assert len(store) == 3
    # Past the time limit: finished jobs go.
    store.prune(now=b.finished_monotonic + 11.0)
    assert store.get(b.job_id) is None
    assert store.get(running.job_id) is not None


WIRE_SO_FAR = {
    "safety_verdict": "safe",
    "ip_risk_level": "none",
    "object_category_generic": "glazed stoneware coffee mug",
    "estimated_longest_axis_cm": 11.5,
    "translucency_class": "opaque",
    "material_family_dist": {"ceramic_mineral": 9.0, "glass_crystalline": 1.0},
}


def test_nothing_is_shared_from_a_half_written_reply_until_the_object_has_passed() -> None:
    precheck = type("P", (), {"palette_cielab": make_species_ir("kilnmug").observed.palette_cielab})()
    assert partial_seen_from_wire({}, precheck) is None
    assert partial_seen_from_wire({"safety_verdict": "safe"}, precheck) is None
    for verdict, ip in (("reject_human_minor", "none"), ("safe", "protected_character")):
        fields = {**WIRE_SO_FAR, "safety_verdict": verdict, "ip_risk_level": ip}
        assert partial_seen_from_wire(fields, precheck) is None
    # A value of the wrong kind in a half-written reply shares nothing rather than failing the scan.
    assert partial_seen_from_wire({**WIRE_SO_FAR, "estimated_longest_axis_cm": "big"}, precheck) is None

    early = partial_seen_from_wire(
        {"safety_verdict": "safe", "ip_risk_level": "brand_logo"}, precheck
    )
    assert early is not None and early["partial"] is True
    assert set(early) == {"partial", "palette"} and len(early["palette"]) >= 1

    seen = partial_seen_from_wire(WIRE_SO_FAR, precheck)
    assert seen is not None
    assert seen["object_label"] == "glazed stoneware coffee mug"
    assert seen["longest_axis_cm"] == 11.5
    assert seen["surface"] == {"translucency": "opaque"}
    assert seen["materials"] == [
        {"family": "ceramic_mineral", "share": 0.9},
        {"family": "glass_crystalline", "share": 0.1},
    ]
    assert "traits" not in seen
    # The early palette is the one the finished reading carries.
    assert seen["palette"] == seen_facts_from_ir(make_species_ir("kilnmug"))["palette"]


@pytest.mark.asyncio
async def test_scan_job_shares_facts_while_the_model_is_still_writing_and_passes_the_known_kinds(
    tmp_path,
):
    release = asyncio.Event()
    got: dict = {}

    class StreamingProvider(DeterministicFixtureVisionProvider):
        supports_partial = True
        supports_known_kinds = True

        async def extract_ir(self, image_bytes, scan_id, precheck, **kwargs) -> VisionToIRResult:
            got["known_kinds"] = kwargs.pop("known_kinds")
            on_partial = kwargs.pop("on_partial")
            on_partial({"safety_verdict": "reject_pet", "ip_risk_level": "none"})
            got["after_reject"] = True
            on_partial(WIRE_SO_FAR)
            await release.wait()
            res = await super().extract_ir(image_bytes, scan_id, precheck, **kwargs)
            return VisionToIRResult(ir=res.ir, meta=res.meta, known_kind="coffee_mug")

    app = create_app(settings=_make_settings(tmp_path), provider=StreamingProvider())
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post(
            "/v1/scans", content=make_test_webp(fg_rgb=(30, 140, 90)), headers=JOB_HEADERS
        )
        job_id = started.json()["job_id"]
        for _ in range(5):
            await asyncio.sleep(0.01)
            mid = (await client.get(f"/v1/scans/jobs/{job_id}")).json()
        assert mid["status"] == "running" and mid["stage"] == "looking"
        assert mid["seen"]["partial"] is True
        assert mid["seen"]["object_label"] == "glazed stoneware coffee mug"
        assert "traits" not in mid["seen"]
        release.set()
        done = await _poll_until_finished(client, job_id)
        assert done["status"] == "done"
        assert "partial" not in done["seen"] and len(done["seen"]["traits"]) == 7
        assert done["seen"] == done["result"]["seen"]
    keys = [key for key, _words in got["known_kinds"]]
    assert "coffee_mug" in keys and len(keys) == len(set(keys))
    assert all(words for _key, words in got["known_kinds"])


@pytest.mark.asyncio
async def test_a_photo_read_before_stays_the_kind_of_object_it_was_the_first_time(tmp_path):
    img = make_test_webp(fg_rgb=(30, 140, 90))
    calls = {"n": 0}

    class PicksSpring(DeterministicFixtureVisionProvider):
        supports_known_kinds = True

        async def extract_ir(self, image_bytes, scan_id, precheck, **kwargs) -> VisionToIRResult:
            calls["n"] += 1
            kwargs.pop("known_kinds")
            res = await super().extract_ir(image_bytes, scan_id, precheck, **kwargs)
            return VisionToIRResult(ir=res.ir, meta=res.meta, known_kind="tension_spring")

    async def species_of(app, player: str) -> str:
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
            started = await client.post(
                "/v1/scans", content=img, headers={**JOB_HEADERS, "X-Player-Id": player}
            )
            done = await _poll_until_finished(client, started.json()["job_id"])
            assert done["status"] == "done"
            return done["result"]["blueprint"]["species_id"]

    # Read by its label alone, this photo is not a spring.
    plain = create_app(settings=_make_settings(tmp_path / "plain"))
    assert not (await species_of(plain, "player_plain")).startswith("species_voltcoil")

    app = create_app(settings=_make_settings(tmp_path / "picked"), provider=PicksSpring())
    first = await species_of(app, "player_first")
    assert first.startswith("species_voltcoil")
    # A second player's copy of the photo reuses the stored reading: no model call, same kind.
    assert await species_of(app, "player_second") == first
    assert calls["n"] == 1
