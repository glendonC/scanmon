"""Hardened FastAPI gateway tests: 256KB pre-read cap, bomb defense, kill-switch, LAN auth, caps."""

from __future__ import annotations

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import MAX_UPLOAD_BYTES, GatewaySettings
from scanmon_gateway.domain.compiler import CANONICAL_SPECIES
from scanmon_gateway.domain.models import ObjectToAnatomyMapping, SpeciesEnrichment
from scanmon_gateway.providers.base import ImagePrecheckResult, ProviderMeta, VisionToIRResult
from scanmon_gateway.providers.deterministic_fixture import DeterministicFixtureVisionProvider
from tests.conftest import make_decompression_bomb_png, make_species_ir, make_test_webp


def _make_settings(tmp_path, **overrides) -> GatewaySettings:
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


@pytest.mark.asyncio
async def test_health_scan_get_creature_and_cost_metrics_e2e(
    tmp_path, blueprint_schema_validator
):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        h = await client.get("/v1/health")
        assert h.status_code == 200
        assert h.json()["status"] == "ok"
        assert h.json()["bind_mode"] == "loopback_only"
        assert h.json()["provider"] == "EXPLICITLY_MOCKED_OFFLINE_FIXTURE"

        # Upload real EXIF-injected 784x784 JPEG
        img_jpeg = make_test_webp(fg_rgb=(188, 88, 54), fmt="JPEG")
        resp = await client.post(
            "/v1/scans",
            content=img_jpeg,
            headers={
                "Content-Type": "image/jpeg",
                "X-Player-Id": "player_alpha",
                "X-Scale-Cm-Hint": "12.0",
            },
        )
        assert resp.status_code == 200
        body = resp.json()
        assert body["encounter_mode"] == "NOVEL_HATCH"
        assert body["cache_hit"] is False
        assert body["m1_playable_rig"] in ("biped_hopper", "quadruped", "floating_construct")
        blueprint_schema_validator.validate(body["blueprint"])

        # Fetch creature by specimen_id
        spec_id = body["blueprint"]["specimen_id"]
        get_resp = await client.get(f"/v1/creatures/{spec_id}")
        assert get_resp.status_code == 200
        assert get_resp.json()["blueprint"] == body["blueprint"]

        # Same player re-scanning same object within 24h -> RE_ENCOUNTER ($0)
        re_resp = await client.post(
            "/v1/scans",
            content=img_jpeg,
            headers={
                "Content-Type": "image/jpeg",
                "X-Player-Id": "player_alpha",
                "X-Scale-Cm-Hint": "12.0",
            },
        )
        assert re_resp.status_code == 200
        assert re_resp.json()["encounter_mode"] == "RE_ENCOUNTER"
        assert re_resp.json()["encounter_count"] == 2
        assert re_resp.json()["blueprint"]["specimen_id"] == spec_id

        # Second player scanning same object -> IR cache hit ($0) BUT unique specimen_id!
        b_resp = await client.post(
            "/v1/scans",
            content=img_jpeg,
            headers={
                "Content-Type": "image/jpeg",
                "X-Player-Id": "player_beta",
                "X-Scale-Cm-Hint": "12.0",
            },
        )
        assert b_resp.status_code == 200
        assert b_resp.json()["encounter_mode"] == "NOVEL_HATCH"
        assert b_resp.json()["cache_hit"] is True
        assert b_resp.json()["blueprint"]["specimen_id"] != spec_id

        # Verify ZERO raw image files exist in blob_dir
        for path in (tmp_path / "blobs").rglob("*"):
            if path.is_file():
                assert path.suffix == ".json"

        # Metrics endpoint
        m = await client.get("/dev/metrics/costs")
        assert m.status_code == 200
        assert m.json()["scan_counts"]["total_scans"] == 3
        assert m.json()["scan_counts"]["re_encounters"] == 1
        assert m.json()["scan_counts"]["cache_hits"] == 2


@pytest.mark.asyncio
async def test_256kb_upload_cap_enforced_before_body_read_and_chunked(tmp_path):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)

    oversized = b"A" * (MAX_UPLOAD_BYTES + 1)

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        # 1. With Content-Length header
        resp = await client.post(
            "/v1/scans",
            content=oversized,
            headers={"Content-Type": "image/webp"},
        )
        assert resp.status_code == 413
        assert resp.json()["max_upload_bytes"] == MAX_UPLOAD_BYTES

        # 2. Chunked stream (no upfront Content-Length)
        async def chunk_gen():
            for _ in range(9):
                yield b"B" * 32_768  # 294_912 > 262_144

        resp_stream = await client.post(
            "/v1/scans",
            content=chunk_gen(),
            headers={"Content-Type": "image/webp"},
        )
        assert resp_stream.status_code == 413


@pytest.mark.asyncio
async def test_decompression_bomb_rejected_via_api(tmp_path):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    bomb_png = make_decompression_bomb_png()

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        resp = await client.post(
            "/v1/scans",
            content=bomb_png,
            headers={"Content-Type": "image/png"},
        )
        assert resp.status_code == 422
        assert "exceeds cap" in resp.json()["detail"] or "Decompression bomb" in resp.json()["detail"]


@pytest.mark.asyncio
async def test_daily_spend_kill_switch_blocks_uncached_scans(tmp_path):
    settings = _make_settings(tmp_path, daily_budget_usd=0.001)  # 1000 micro-USD budget
    app = create_app(settings=settings)
    # Record 1000 micro-USD spent today -> kill-switch tripped!
    app.state.repo.record_cost_entry(
        meta=ProviderMeta("anthropic_claude", "claude-haiku-5-5", False, 500, 150, 0, 0, 1000, 200)
    )
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        h = await client.get("/v1/health")
        assert h.json()["kill_switch_tripped"] is True

        resp = await client.post(
            "/v1/scans",
            content=make_test_webp(),
            headers={"Content-Type": "image/webp"},
        )
        assert resp.status_code == 503
        assert "kill-switch" in resp.json()["detail"]


@pytest.mark.asyncio
async def test_daily_novel_scan_cap_enforced_at_12(tmp_path):
    app = create_app(settings=_make_settings(tmp_path, daily_novel_scan_cap=12))
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        # 12 distinct images with distinct dominant colors/aspect ratios -> all succeed
        colors = [
            (200, 50, 50),
            (50, 200, 50),
            (50, 50, 200),
            (220, 180, 40),
            (180, 40, 220),
            (40, 200, 210),
            (240, 120, 60),
            (60, 110, 160),
            (140, 90, 40),
            (90, 150, 70),
            (210, 160, 190),
            (40, 40, 45),
        ]
        for idx, col in enumerate(colors):
            img = make_test_webp(
                fg_rgb=col,
                bbox=(100 + idx * 10, 120, 580 + idx * 5, 620 - idx * 8),
                stripes=(idx % 4) + 1,
            )
            r = await client.post(
                "/v1/scans",
                content=img,
                headers={
                    "Content-Type": "image/webp",
                    "X-Player-Id": "player_cap_test",
                    "X-Scale-Cm-Hint": str(5.0 + idx * 15.0),
                },
            )
            assert r.status_code == 200, f"Scan {idx} failed: {r.text}"
            assert r.json()["encounter_mode"] == "NOVEL_HATCH", f"Scan {idx} unexpectedly deduped"

        # 13th distinct novel object -> HTTP 429!
        img13 = make_test_webp(fg_rgb=(250, 240, 180), bbox=(80, 300, 700, 500), specular_dot=True)
        r13 = await client.post(
            "/v1/scans",
            content=img13,
            headers={
                "Content-Type": "image/webp",
                "X-Player-Id": "player_cap_test",
                "X-Scale-Cm-Hint": "220.0",
            },
        )
        assert r13.status_code == 429
        assert "12/12" in r13.json()["detail"]


@pytest.mark.asyncio
async def test_allow_lan_requires_csprng_bearer_token(tmp_path):
    app = create_app(settings=_make_settings(tmp_path, allow_lan=True, lan_bearer_token=None))
    assert app.state.lan_token is not None and len(app.state.lan_token) >= 32
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        # Missing token -> 401
        r_no = await client.get("/dev/metrics/costs")
        assert r_no.status_code == 401

        # Wrong token -> 401
        r_bad = await client.get(
            "/dev/metrics/costs", headers={"Authorization": "Bearer wrong_token"}
        )
        assert r_bad.status_code == 401

        # Valid CSPRNG token -> 200
        r_ok = await client.get(
            "/dev/metrics/costs",
            headers={"Authorization": f"Bearer {app.state.lan_token}"},
        )
        assert r_ok.status_code == 200


@pytest.mark.asyncio
async def test_unsafe_scan_rejected_with_zero_image_persistence(tmp_path):
    class RejectingProvider(DeterministicFixtureVisionProvider):
        async def extract_ir(
            self,
            image_bytes: bytes,
            scan_id: str,
            precheck: ImagePrecheckResult,
            *,
            scale_cm_hint: float | None = None,
            sensor_depth_available: bool = False,
            origin_h3_cell: str | None = None,
        ) -> VisionToIRResult:
            ir = make_species_ir(
                "kilnmug",
                scan_id=scan_id,
                pdq_hex=precheck.pdq_hash_hex,
                safety_verdict="reject_human_minor",
            )
            return VisionToIRResult(
                ir=ir,
                meta=ProviderMeta("reject_stub", "stub", True, 0, 0, 0, 0, 0, 1),
            )

    app = create_app(settings=_make_settings(tmp_path), provider=RejectingProvider())
    transport = httpx.ASGITransport(app=app)

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        blobs_before = set((tmp_path / "blobs").rglob("*"))
        resp = await client.post(
            "/v1/scans",
            content=make_test_webp(),
            headers={"Content-Type": "image/webp"},
        )
        assert resp.status_code == 422
        assert resp.json()["detail"]["safety_verdict"] == "reject_human_minor"
        # Zero new blobs written for rejected scan
        assert set((tmp_path / "blobs").rglob("*")) == blobs_before


@pytest.mark.asyncio
async def test_multipart_upload_and_404_missing_creature(tmp_path, blueprint_schema_validator):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    img = make_test_webp(fg_rgb=(162, 198, 174))

    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        missing = await client.get("/v1/creatures/spc_does_not_exist")
        assert missing.status_code == 404

        resp = await client.post(
            "/v1/scans",
            files={"file": ("crop.webp", img, "image/webp")},
            data={
                "player_id": "player_multipart",
                "scale_cm_hint": "22.0",
                "sensor_depth_available": "true",
            },
        )
        assert resp.status_code == 200
        body = resp.json()
        blueprint_schema_validator.validate(body["blueprint"])
        assert body["blueprint"]["taxonomy"]["rig_archetype"] in (
            "biped_hopper",
            "quadruped",
            "floating_construct",
        )


@pytest.mark.asyncio
async def test_species_enrichment_endpoint_sqlite_and_scan_attachment(
    tmp_path, blueprint_schema_validator
):
    app = create_app(settings=_make_settings(tmp_path))
    tpl = CANONICAL_SPECIES["species_kilnmug"]
    all_abls = list(tpl.abilities_primary) + [tpl.core_2_sidegrade]
    sample_enrichment = SpeciesEnrichment(
        species_id="species_kilnmug",
        tagline="Kiln-Fired Plaza Thermal Hopper",
        field_notes=(
            "Kilnmug hops between Washington Square stone benches, storing radiant warmth inside its glazed stoneware belly. "
            "Cold hydrant splashes make its rim hiss into brisk steam clouds."
        ),
        silhouette_design_cues=[
            "Thick dipped ceramic glaze over matte clay foot",
            "Looped stoneware handle arching behind torso",
            "Expressive chipped rim crest tilted forward",
        ],
        counterplay_tips=[
            "Exploit its 24-tick Kiln Surge telegraph with fast Optical or Electric range interrupts.",
            "Pair Fluid surfaces with rapid temperature swings to expose Thermal Shock brittle windows.",
        ],
        ability_flavor={
            a.ability_id: f"Manifests {a.display_name} directly from its kiln-fired vessel chassis."
            for a in all_abls
        },
        object_to_anatomy_mapping=ObjectToAnatomyMapping(
            source_object_archetype="glazed terracotta ceramic mug",
            torso_shell="Hollow glazed ceramic cylinder forms the creature's warm core torso.",
            head_crest="Flared drinking lip with a proud rim chip frames its brow crest.",
            limbs_locomotion="Sturdy unglazed terracotta feet deliver springy bipedal plaza hops.",
            tail_appendage="Curved ceramic C-handle loops behind as an expressive counterbalance tail.",
            material_contrast="Glossy speckled rim glaze contrasts against matte raw clay stoneware base.",
        ),
        model_id="claude-opus-5-5",
        prompt_version="species_enricher_opus_v1.0",
    )
    blob = app.state.repo.save_species_enrichment(sample_enrichment)
    assert app.state.blob_store.get_json(blob.sha256)["species_id"] == "species_kilnmug"

    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        # 1. GET /v1/species/{species_id}/enrichment
        r_enr = await client.get("/v1/species/species_kilnmug/enrichment")
        assert r_enr.status_code == 200
        enr_doc = r_enr.json()
        assert enr_doc["tagline"] == "Kiln-Fired Plaza Thermal Hopper"
        assert enr_doc["object_to_anatomy_mapping"]["source_object_archetype"] == "glazed terracotta ceramic mug"

        r_404 = await client.get("/v1/species/species_unknown_xyz/enrichment")
        assert r_404.status_code == 404

        # 2. Scan terracotta mug -> response includes both valid blueprint AND cached enrichment
        img = make_test_webp(fg_rgb=(188, 88, 54))
        r_scan = await client.post(
            "/v1/scans",
            content=img,
            headers={"Content-Type": "image/webp", "X-Player-Id": "player_enr_01"},
        )
        assert r_scan.status_code == 200
        scan_body = r_scan.json()
        blueprint_schema_validator.validate(scan_body["blueprint"])
        if scan_body["blueprint"]["species_id"] == "species_kilnmug":
            assert scan_body["enrichment"]["species_id"] == "species_kilnmug"
            assert "object_to_anatomy_mapping" in scan_body["enrichment"]

        # 3. GET /v1/creatures/{specimen_id} also returns cached enrichment
        spec_id = scan_body["blueprint"]["specimen_id"]
        r_get = await client.get(f"/v1/creatures/{spec_id}")
        assert r_get.status_code == 200
        if scan_body["blueprint"]["species_id"] == "species_kilnmug":
            assert r_get.json()["enrichment"]["model_id"] == "claude-opus-5-5"


@pytest.mark.asyncio
async def test_auto_seeded_opus_enrichments_available_at_zero_cost(tmp_path):
    app = create_app(settings=_make_settings(tmp_path))
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        for sid in (
            "species_kilnmug",
            "species_voltcoil",
            "species_lumenfacet",
            "species_chimebell",
            "species_plushdamper",
            "species_stonebulwark",
        ):
            r = await client.get(f"/v1/species/{sid}/enrichment")
            assert r.status_code == 200, f"Missing auto-seeded enrichment for {sid}"
            doc = r.json()
            assert doc["species_id"] == sid
            assert doc["model_id"] == "claude-opus-5-5"
            assert len(doc["silhouette_design_cues"]) == 3
            assert len(doc["counterplay_tips"]) == 2
            assert len(doc["ability_flavor"]) >= 4
            assert "source_object_archetype" in doc["object_to_anatomy_mapping"]
        # Auto-seeding incurs $0 cost on ledger
        m = await client.get("/dev/metrics/costs")
        assert m.json()["today_spend_micro_usd"] == 0


@pytest.mark.asyncio
async def test_re_encounter_respects_h3_opt_in_privacy_p1a(tmp_path):
    """P1-A: Non-opted-in players must NEVER persist origin_h3_cell on NOVEL_HATCH OR RE_ENCOUNTER."""
    import sqlite3

    app = create_app(settings=_make_settings(tmp_path))
    img = make_test_webp(fg_rgb=(176, 84, 52))
    headers = {
        "Content-Type": "image/webp",
        "X-Player-Id": "player_h3_privacy_test",
        "X-Origin-H3-Cell": "892a100d2c3ffff",
    }
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        r1 = await client.post("/v1/scans", content=img, headers=headers)
        assert r1.status_code == 200
        assert r1.json()["encounter_mode"] == "NOVEL_HATCH"

        r2 = await client.post("/v1/scans", content=img, headers=headers)
        assert r2.status_code == 200
        assert r2.json()["encounter_mode"] == "RE_ENCOUNTER"

    with sqlite3.connect(str(app.state.settings.db_path)) as conn:
        rows = conn.execute(
            "SELECT encounter_mode, origin_h3_cell FROM scans WHERE player_id = ? ORDER BY rowid",
            ("player_h3_privacy_test",),
        ).fetchall()
    assert rows == [("NOVEL_HATCH", None), ("RE_ENCOUNTER", None)], f"Leaked H3 cell: {rows}"


@pytest.mark.asyncio
async def test_record_cost_entry_meters_genesis_in_daily_spend_p1b(tmp_path):
    """P1-B: Auxiliary Genesis spend logged via record_cost_entry counts toward daily spend ledger."""
    from scanmon_gateway.providers.base import ProviderMeta

    app = create_app(settings=_make_settings(tmp_path, daily_budget_usd=0.05))
    app.state.repo.record_cost_entry(
        scan_id=None,
        meta=ProviderMeta(
            provider_name="anthropic_opus_genesis",
            model_id="claude-opus-5-5",
            is_mock=False,
            input_tokens=1800,
            output_tokens=900,
            cache_read_tokens=0,
            cache_creation_tokens=0,
            cost_micro_usd=65_000,
            latency_ms=1450,
        ),
    )
    assert app.state.repo.get_daily_spend_micro_usd() >= 65_000
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1:8787") as client:
        r_metrics = await client.get("/dev/metrics/costs")
        assert r_metrics.status_code == 200
        assert r_metrics.json()["today_spend_micro_usd"] >= 65_000
        # Daily spend ($0.065 >= $0.05 budget) trips kill-switch on next uncached scan!
        r_blocked = await client.post(
            "/v1/scans",
            content=make_test_webp(fg_rgb=(50, 120, 200)),
            headers={"Content-Type": "image/webp", "X-Player-Id": "player_budget_check"},
        )
        assert r_blocked.status_code == 503

