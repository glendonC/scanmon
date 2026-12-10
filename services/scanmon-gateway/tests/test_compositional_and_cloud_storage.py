"""Comprehensive Gateway Verification & Cloud Contract-Parity Suite.

Verifies:
  - Compositional 40-part schema, live discovered species fixture & shell parity
  - GET /v1/shells/{sha256}.glb (immutable cache, ETag 304, SHA-256 tamper & path traversal
            rejection, <=400 KB), GET /v1/species, Async Background Genesis Worker + WS `species_shell_ready`
  - Backwards-compatible `vfx_recipe` & `audio_timbre` schema contracts + compiler defaults
  - 100% contract parity for PostgresDomainRepository, PostgresGrowthRepository (pgvector <=>),
            S3CompatibleBlobStore, 1-env-var swap, GET /v1/world/quests, GET /v1/species/{id}/evolutions,
            and validator-gated POST /v1/species/{id}/evolutions/propose (strict 0-pt power creep)
"""

from __future__ import annotations

import asyncio
import hashlib
import io
import json
import time
from pathlib import Path
from typing import Any

import jsonschema
import pytest
from fastapi.testclient import TestClient
from PIL import Image

from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import REPO_ROOT, SCHEMAS_DIR, GatewaySettings
from scanmon_gateway.domain.compiler import (
    CANONICAL_SPECIES,
    compile_creature_blueprint,
    compile_default_audio_timbre,
    compile_default_vfx_recipe,
)
from scanmon_gateway.domain.models import (
    AbilityDAG,
    AxisEstimate,
    InferredProperties,
    IntegrityAttestation,
    LabColorEntry,
    MaterialFamily,
    MaterialFamilyDist,
    ObservedCues,
    PhysicalAxes,
    PhysicalIR,
    PipelineVersions,
    ProceduralMotif,
    ScaleCues,
    SilhouetteCues,
    SurfaceAppearance,
    TopologyObservation,
    TopologyTag,
)
from scanmon_gateway.domain.species_growth import (
    build_semantic_vector,
    make_mock_shell_synthesizer,
    normalize_object_archetype,
)
from scanmon_gateway.providers.base import ProviderMeta, VisionToIRProvider, VisionToIRResult
from scanmon_gateway.providers.opus_genesis import (
    COMPOSITIONAL_PART_CATALOG,
    DeterministicMockOpusGenesisProvider,
)
from scanmon_gateway.storage.blob_store import ContentAddressedBlobStore, ForbiddenBlobTypeError
from scanmon_gateway.storage.growth_repo import GrowthRepository
from scanmon_gateway.storage.postgres_repo import (
    POSTGRES_MIGRATION_0001_PATH,
    PostgresDomainRepository,
    PostgresGrowthRepository,
    VerifiedPostgresTestDriver,
    project_sparse_to_pgvector,
)
from scanmon_gateway.storage.s3_blob_store import (
    GLB_MAGIC,
    InMemoryS3Client,
    S3CompatibleBlobStore,
    S3Config,
)
from scanmon_gateway.storage.sqlite_repo import SQLiteRepository


def _make_784_webp(rgb: tuple[int, int, int] = (180, 95, 60)) -> bytes:
    img = Image.new("RGB", (784, 784), rgb)
    buf = io.BytesIO()
    img.save(buf, format="WEBP", quality=80)
    return buf.getvalue()


def _schema_registry() -> Any:
    from referencing import Registry, Resource

    resources = []
    for p in SCHEMAS_DIR.glob("*.v1.json"):
        doc = json.loads(p.read_text(encoding="utf-8"))
        res = Resource.from_contents(doc)
        resources.append((doc["$id"], res))
        resources.append((p.name, res))
    return Registry().with_resources(resources)


def _validate_against_schema(instance: dict[str, Any], schema_filename: str) -> None:
    schema = json.loads((SCHEMAS_DIR / schema_filename).read_text(encoding="utf-8"))
    validator = jsonschema.Draft202012Validator(schema, registry=_schema_registry())
    errors = list(validator.iter_errors(instance))
    assert not errors, f"Schema {schema_filename} errors: {[e.message for e in errors[:5]]}"


def make_fixture_ir(
    *,
    scan_id: str,
    pdq_hash_hex: str,
    object_category: str,
    dominant_material: MaterialFamily,
    topology_tags: list[TopologyTag],
    scale_cm: float = 16.0,
    origin_h3_cell: str | None = None,
) -> PhysicalIR:
    def _ax(v: float) -> AxisEstimate:
        return AxisEstimate(
            value=v,
            ci=(max(0.0, round(v - 0.08, 3)), min(1.0, round(v + 0.08, 3))),
            confidence=0.88,
            evidence_basis="observed_visual",
            cues=["test_fixture"],
        )

    mat_weights: dict[str, float] = {
        "ceramic_mineral": 0.02,
        "metal_alloy": 0.02,
        "glass_crystalline": 0.02,
        "polymer_plastic": 0.02,
        "elastomer_rubber": 0.02,
        "organic_fibrous": 0.02,
        "composite_hybrid": 0.02,
    }
    mat_weights[dominant_material] = 0.88

    return PhysicalIR(
        scan_id=scan_id,
        pipeline_versions=PipelineVersions(
            vision_extractor="test-vision-v1",
            prompt_version="scanmon.ir.v1",
            calibrator="cal.v1",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict="safe",
            ip_risk_level="none",
            screen_recapture_risk=0.05,
            sensor_depth_available=True,
            pdq_hash_hex=pdq_hash_hex,
            origin_h3_cell=origin_h3_cell,
        ),
        observed=ObservedCues(
            object_category_generic=object_category,
            silhouette=SilhouetteCues(aspect_ratio=1.1, solidity=0.82, symmetry_score=0.86),
            structural_topology=[TopologyObservation(tag=t, confidence=0.9) for t in topology_tags],
            surface_appearance=SurfaceAppearance(
                specular_proxy=0.65,
                micro_roughness_proxy=0.35,
                translucency_class="opaque",
                patina_wear_cues=["clean_factory"],
            ),
            palette_cielab=[
                LabColorEntry(L=55.0, a=18.0, b=24.0, area_weight=0.65),
                LabColorEntry(L=30.0, a=-4.0, b=8.0, area_weight=0.35),
            ],
            procedural_motif=ProceduralMotif(
                pattern_kind="solid",
                stripe_freq=0.1,
                speckle_density=0.2,
                weave_scale=0.1,
                wear_intensity=0.15,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=scale_cm,
                scale_confidence=0.85,
                reference_basis="depth_sensor_fused",
            ),
        ),
        inferred=InferredProperties(
            material_family_dist=MaterialFamilyDist(**mat_weights),  # type: ignore[arg-type]
            physical_axes=PhysicalAxes(
                rigidity=_ax(0.80),
                elasticity=_ax(0.25),
                inertia_mass=_ax(0.62),
                conductivity=_ax(0.82 if dominant_material == "metal_alloy" else 0.12),
                thermal_responsiveness=_ax(0.70),
                optical_reflectivity=_ax(0.60),
                acoustic_resonance=_ax(0.55),
            ),
        ),
        unknown_flags=[],
    )


class _UnseenObjectVisionProvider(VisionToIRProvider):
    """Returns a genuinely unseen real-world object (antique brass telescope) to trigger Branch 3."""

    provider_name = "test_unseen_vision"
    model_id = "test-vision-v1"
    is_mock = True

    async def extract_ir(
        self,
        image_bytes: bytes,
        scan_id: str,
        precheck: Any,
        *,
        scale_cm_hint: float | None = None,
        sensor_depth_available: bool = False,
        origin_h3_cell: str | None = None,
    ) -> VisionToIRResult:
        ir = make_fixture_ir(
            scan_id=scan_id,
            pdq_hash_hex=precheck.pdq_hash_hex,
            object_category="antique brass spyglass telescope",
            dominant_material="metal_alloy",
            topology_tags=["hollow_vessel", "sharp_bevel"],
            scale_cm=scale_cm_hint or 34.0,
            origin_h3_cell=origin_h3_cell,
        )
        return VisionToIRResult(
            ir=ir,
            meta=ProviderMeta(
                provider_name=self.provider_name,
                model_id=self.model_id,
                is_mock=True,
                input_tokens=0,
                output_tokens=0,
                cache_read_tokens=0,
                cache_creation_tokens=0,
                cost_micro_usd=0,
                latency_ms=4,
            ),
        )


# ---------------------------------------------------------------------------
# Compositional 40-Part Grammar & Live Discovered Species
# ---------------------------------------------------------------------------


def test_lane1_compositional_catalog_and_wave11_fixture_verified() -> None:
    assert len(COMPOSITIONAL_PART_CATALOG) == 40
    fixture_path = REPO_ROOT / "client/godot-app/assets/fixtures/wave11_discovered_species.json"
    assert fixture_path.is_file(), "Missing live compositional discovered species fixture"

    data = json.loads(fixture_path.read_text(encoding="utf-8"))
    blueprints = data.get("blueprints", [])
    assert len(blueprints) == 5

    shells_dir = REPO_ROOT / "client/godot-app/assets/creatures/shells"
    for bp in blueprints:
        _validate_against_schema(bp, "creature_blueprint.v1.json")
        assert 840 <= bp["combat_budget"]["total_pts"] <= 1560
        parts = bp["morphology"]["modular_parts"]
        assert parts["back_shell"].startswith("shell:")
        assert parts["head_crest"].startswith("shell:")
        torso_slug = parts["back_shell"].removeprefix("shell:")
        crest_slug = parts["head_crest"].removeprefix("shell:")
        torso_glb = shells_dir / f"{torso_slug}.glb"
        crest_glb = shells_dir / f"{crest_slug}.glb"
        assert torso_glb.is_file() and torso_glb.stat().st_size <= 400_000
        assert crest_glb.is_file() and crest_glb.stat().st_size <= 400_000
        assert torso_glb.read_bytes().startswith(GLB_MAGIC)
        assert crest_glb.read_bytes().startswith(GLB_MAGIC)


# ---------------------------------------------------------------------------
# Content-Addressed GET /v1/shells/{sha256}.glb & Async Maturation
# ---------------------------------------------------------------------------


def test_lane2_shell_streaming_immutable_cache_and_tamper_guards(tmp_path: Path) -> None:
    shells_dir = tmp_path / "shells"
    shells_dir.mkdir(parents=True, exist_ok=True)
    valid_glb = GLB_MAGIC + b"\x00\x00\x00\x00" + b"SCANMON_VALID_COMPOSITIONAL_SHELL_PAYLOAD"
    valid_sha = hashlib.sha256(valid_glb).hexdigest()
    shell_file = shells_dir / "toaster_torso.glb"
    shell_file.write_bytes(valid_glb)

    settings = GatewaySettings(
        db_path=tmp_path / "scanmon.sqlite3",
        blob_dir=tmp_path / "blobs",
        shells_dir=shells_dir,
        require_exact_784=False,
    )
    app = create_app(settings=settings)
    client = TestClient(app)

    # 1. Valid immutable fetch
    r = client.get(f"/v1/shells/{valid_sha}.glb")
    assert r.status_code == 200
    assert r.content == valid_glb
    assert r.headers["content-type"] == "model/gltf-binary"
    assert "immutable" in r.headers["cache-control"]
    assert r.headers["x-content-type-options"] == "nosniff"
    assert r.headers["etag"] == f'"{valid_sha}"'

    # 2. ETag conditional 304 Not Modified
    r_304 = client.get(f"/v1/shells/{valid_sha}.glb", headers={"If-None-Match": f'"{valid_sha}"'})
    assert r_304.status_code == 304

    # 3. Path traversal & malformed digest rejected cleanly
    assert client.get("/v1/shells/not_a_sha.glb").status_code == 400
    assert client.get(f"/v1/shells/{valid_sha.upper()}.glb").status_code == 400
    assert client.get("/v1/shells/../../../../etc/passwd").status_code in (400, 404)
    assert client.get(f"/v1/shells/{'0' * 64}.glb").status_code == 404

    # 4. On-disk tamper detection refuses corrupted bytes!
    shell_file.write_bytes(GLB_MAGIC + b"TAMPERED_MALICIOUS_PAYLOAD")
    r_tamper = client.get(f"/v1/shells/{valid_sha}.glb")
    assert r_tamper.status_code == 500


def test_lane2_async_background_genesis_worker_and_ws_broadcast(tmp_path: Path) -> None:
    shells_dir = tmp_path / "shells"
    shells_dir.mkdir(parents=True, exist_ok=True)
    settings = GatewaySettings(
        db_path=tmp_path / "scanmon.sqlite3",
        blob_dir=tmp_path / "blobs",
        shells_dir=shells_dir,
        async_shell_synthesis=True,
        require_exact_784=False,
    )
    app = create_app(
        settings=settings,
        provider=_UnseenObjectVisionProvider(),
        genesis_provider=DeterministicMockOpusGenesisProvider(),
        shell_synthesizer=make_mock_shell_synthesizer(shells_dir),
    )
    with TestClient(app) as client:
        # Create room & connect a live peer to receive `species_shell_ready`
        room_resp = client.post("/v1/rooms", json={"room_code": "NYC1"})
        assert room_resp.status_code == 200

        with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=plr_pioneer&player_name=GLENDON") as ws:
            snap = ws.receive_json()
            assert snap["type"] == "room_snapshot"

            # Trigger Branch 3 First-Discovery scan - returns playable creature immediately (< 3 s)
            t0 = time.monotonic()
            scan_resp = client.post(
                "/v1/scans",
                content=_make_784_webp(),
                headers={
                    "content-type": "image/webp",
                    "x-player-id": "plr_pioneer",
                    "x-room-code": "NYC1",
                },
            )
            elapsed_s = time.monotonic() - t0
            assert scan_resp.status_code == 200
            assert elapsed_s < 3.0
            body = scan_resp.json()
            assert body["growth_branch"] == "FIRST_DISCOVERY_GENESIS"
            assert body["shell_maturation_status"] == "maturing"
            species_id = body["blueprint"]["species_id"]

            # Receive live `species_shell_ready` broadcast pushed by AsyncShellGenesisWorker!
            shell_ready_msg = ws.receive_json()
            assert shell_ready_msg["type"] == "species_shell_ready"
            assert shell_ready_msg["species_id"] == species_id
            torso_info = shell_ready_msg["shells"]["torso"]
            crest_info = shell_ready_msg["shells"]["crest"]
            assert len(torso_info["sha256"]) == 64
            assert len(crest_info["sha256"]) == 64

        # Both newly synthesized shells are immediately downloadable via GET /v1/shells/{sha256}.glb!
        r_torso = client.get(torso_info["url"])
        r_crest = client.get(crest_info["url"])
        assert r_torso.status_code == 200
        assert r_crest.status_code == 200
        assert hashlib.sha256(r_torso.content).hexdigest() == torso_info["sha256"]
        assert hashlib.sha256(r_crest.content).hexdigest() == crest_info["sha256"]

        # GET /v1/species & GET /v1/species/{id} reflect updated shells + Ability DAGs + audio_timbre
        r_list = client.get("/v1/species")
        assert r_list.status_code == 200
        assert r_list.json()["species_count"] >= 7

        r_detail = client.get(f"/v1/species/{species_id}")
        assert r_detail.status_code == 200
        detail = r_detail.json()
        assert detail["maturation_status"] == "ready"
        assert detail["shells"]["torso_shell_sha256"] == torso_info["sha256"]
        assert detail["shells"]["crest_shell_sha256"] == crest_info["sha256"]
        assert detail["audio_timbre"] is not None
        assert len(detail["abilities_primary"]) == 4
        assert all(a.get("vfx_recipe") is not None for a in detail["abilities_primary"])


# ---------------------------------------------------------------------------
# Backwards-Compatible vfx_recipe & audio_timbre Schemas & Defaults
# ---------------------------------------------------------------------------


def test_lane3_vfx_recipe_and_audio_timbre_backwards_compatibility() -> None:
    ir = make_fixture_ir(
        scan_id="scn_lane3_test_0001",
        pdq_hash_hex="a" * 64,
        object_category="ceramic coffee mug",
        dominant_material="ceramic_mineral",
        topology_tags=["hollow_vessel", "looped_handle"],
    )
    compiled = compile_creature_blueprint(ir)
    bp_dict = compiled.blueprint.model_dump(mode="json")

    # 1. With new fields populated -> valid against frozen v1 JSON schemas!
    assert bp_dict["personal_identity"]["audio_timbre"] is not None
    for ab in bp_dict["abilities"]:
        assert ab["vfx_recipe"] is not None
        assert ab["vfx_recipe"]["profile"] in {
            "beam",
            "orb_volley",
            "cone_sweep",
            "ground_geyser",
            "shock_ring",
            "orbit_shards",
        }
        _validate_against_schema(ab, "ability_dag.v1.json")
    _validate_against_schema(bp_dict, "creature_blueprint.v1.json")

    # 2. Legacy payloads WITHOUT optional vfx_recipe / audio_timbre remain 100% valid!
    legacy_bp = json.loads(json.dumps(bp_dict))
    legacy_bp["personal_identity"].pop("audio_timbre", None)
    legacy_bp["morphology"].pop("shell_hashes", None)
    for ab in legacy_bp["abilities"]:
        ab.pop("vfx_recipe", None)
        _validate_against_schema(ab, "ability_dag.v1.json")
    _validate_against_schema(legacy_bp, "creature_blueprint.v1.json")

    # 3. Deterministic coverage across all 6 canonical species & all 7 material families
    profiles_seen: set[str] = set()
    for tpl in CANONICAL_SPECIES.values():
        timbre = compile_default_audio_timbre(
            species_id=tpl.species_id,
            dominant_material=tpl.dominant_material,
            axes=tpl.centroid_axes,
            chassis_form=tpl.chassis_form,
        )
        assert 110.0 <= timbre.base_freq_hz <= 1200.0
        assert 2 <= len(timbre.harmonic_ratios) <= 5
        for ab in tpl.abilities_primary:
            rec = compile_default_vfx_recipe(ab)
            profiles_seen.add(rec.profile)
    assert len(profiles_seen) >= 4


# ---------------------------------------------------------------------------
# Postgres + pgvector & S3 Contract Parity + Quests & 0-Pt Evolutions
# ---------------------------------------------------------------------------


def test_lane4_s3_blob_store_contract_parity_and_zero_raw_image_policy(tmp_path: Path) -> None:
    local_store = ContentAddressedBlobStore(tmp_path / "local_blobs")
    s3_client = InMemoryS3Client()
    s3_store = S3CompatibleBlobStore(
        config=S3Config(bucket="scanmon-prod-test", prefix="v1"),
        client=s3_client,
    )

    payload = {"schema_version": "scanmon.blueprint.v1", "species_id": "species_kilnmug", "total_pts": 1000}
    local_blob = local_store.put_json(payload, media_type="application/scanmon-blueprint+json")
    s3_blob = s3_store.put_json(payload, media_type="application/scanmon-blueprint+json")

    assert local_blob.sha256 == s3_blob.sha256
    assert local_blob.byte_size == s3_blob.byte_size
    assert local_store.get_json(local_blob.sha256) == s3_store.get_json(s3_blob.sha256)

    # Zero-raw-image policy parity (JPEG, PNG, WebP magic & image/* MIME refused on BOTH!)
    for raw_bad, mime in [
        (b"\xff\xd8\xff\xe0JPEGDATA", "application/json"),
        (b"\x89PNG\r\n\x1a\nPNGDATA", "application/json"),
        (b'{"fake": 1}', "image/webp"),
    ]:
        with pytest.raises(ForbiddenBlobTypeError):
            local_store.put_bytes(raw_bad, media_type=mime)
        with pytest.raises(ForbiddenBlobTypeError):
            s3_store.put_bytes(raw_bad, media_type=mime)

    # Content-addressed .glb shell roundtrip + tamper / size enforcement
    valid_glb = GLB_MAGIC + b"\x00\x00\x00\x00" + b"S3_SHELL_PAYLOAD"
    stored_glb = s3_store.put_shell_glb(valid_glb)
    assert s3_store.get_shell_glb(stored_glb.sha256) == valid_glb
    with pytest.raises(ForbiddenBlobTypeError):
        s3_store.put_shell_glb(b"NOT_A_GLB_FILE")
    with pytest.raises(ForbiddenBlobTypeError):
        s3_store.put_shell_glb(GLB_MAGIC + b"0" * 400_005)


def test_lane4_postgres_domain_and_growth_pgvector_contract_parity(tmp_path: Path) -> None:
    # Verify SQL migration file exists and defines pgvector HNSW cosine indexes
    assert POSTGRES_MIGRATION_0001_PATH.is_file()
    ddl = POSTGRES_MIGRATION_0001_PATH.read_text(encoding="utf-8")
    assert "CREATE EXTENSION IF NOT EXISTS vector;" in ddl
    assert "vector(128)" in ddl
    assert "vector_cosine_ops" in ddl

    # Construct SQLite vs Postgres+S3 side-by-side
    sq_blobs = ContentAddressedBlobStore(tmp_path / "sq_blobs")
    sq_repo = SQLiteRepository(tmp_path / "sq.sqlite3", sq_blobs)
    sq_growth = GrowthRepository(tmp_path / "sq.sqlite3")

    pg_driver = VerifiedPostgresTestDriver()
    s3_blobs = S3CompatibleBlobStore(
        config=S3Config(bucket="scanmon-pg-test", prefix="blobs"),
        client=InMemoryS3Client(),
    )
    pg_repo = PostgresDomainRepository(driver=pg_driver, blob_store=s3_blobs)
    pg_growth = PostgresGrowthRepository(driver=pg_driver)

    # 1. DomainRepository parity across players, H3 opt-in, novel scan, RE_ENCOUNTER, IR cache, costs
    ir = make_fixture_ir(
        scan_id="scn_parity_0001",
        pdq_hash_hex="1" * 64,
        object_category="ceramic coffee mug",
        dominant_material="ceramic_mineral",
        topology_tags=["hollow_vessel", "looped_handle"],
    )
    bp = compile_creature_blueprint(ir, specimen_id="spc_parity_0001").blueprint
    meta = ProviderMeta(
        provider_name="anthropic",
        model_id="claude-haiku-5-5",
        is_mock=False,
        input_tokens=800,
        output_tokens=300,
        cache_read_tokens=0,
        cache_creation_tokens=0,
        cost_micro_usd=2100,
        latency_ms=420,
    )

    for repo in (sq_repo, pg_repo):
        repo.ensure_player("plr_cloud", opt_in_h3_location=False)
        assert repo.is_player_h3_opt_in("plr_cloud") is False
        repo.ensure_player("plr_cloud_optin", opt_in_h3_location=True)
        assert repo.is_player_h3_opt_in("plr_cloud_optin") is True
        repo.save_novel_scan_and_specimen(
            player_id="plr_cloud",
            ir=ir,
            blueprint=bp,
            aspect_bucket="square",
            dominant_lab_bucket="L50_a10_b10",
            scale_band="handheld",
            cache_hit=False,
            meta=meta,
        )
        loaded_bp = repo.get_specimen_blueprint("spc_parity_0001")
        assert loaded_bp is not None and loaded_bp.species_id == bp.species_id
        assert repo.count_player_novel_scans_today("plr_cloud") == 1
        assert repo.get_daily_spend_micro_usd() == 2100

        re_hit = repo.find_recent_player_re_encounter(
            player_id="plr_cloud",
            pdq_hash_hex="1" * 64,
            aspect_bucket="square",
            dominant_lab_bucket="L50_a10_b10",
            scale_band="handheld",
        )
        assert re_hit is not None and re_hit.specimen_id == "spc_parity_0001"
        rec_upd = repo.record_re_encounter(
            scan_id="scn_parity_0002",
            player_id="plr_cloud",
            specimen_id="spc_parity_0001",
            pdq_hash_hex="1" * 64,
            aspect_bucket="square",
            dominant_lab_bucket="L50_a10_b10",
            scale_band="handheld",
            origin_h3_cell=None,
        )
        assert rec_upd.encounter_count == 2

        cache_hit = repo.find_cached_ir(
            pdq_hash_hex="1" * 64,
            aspect_bucket="square",
            dominant_lab_bucket="L50_a10_b10",
            scale_band="handheld",
        )
        assert cache_hit is not None and cache_hit.source_scan_id == "scn_parity_0001"

    assert sq_repo.get_cost_metrics(daily_budget_micro_usd=2_500_000)["today_spend_micro_usd"] == (
        pg_repo.get_cost_metrics(daily_budget_micro_usd=2_500_000)["today_spend_micro_usd"]
    )

    # 2. GrowthRepository parity + pgvector `<=>` cosine search ranking!
    assert len(sq_growth.list_all_species_templates()) == len(pg_growth.list_all_species_templates()) == 6
    assert len(sq_growth.list_global_discovery_index()) == len(pg_growth.list_global_discovery_index()) == 6

    q_key, q_toks = normalize_object_archetype("ceramic coffee mug")
    q_sparse = build_semantic_vector(q_key, q_toks)
    matches = pg_growth.query_nearest_semantic_matches(semantic_vector=q_sparse, limit=3)
    assert len(matches) == 3
    top_sim, top_rec = matches[0]
    assert top_rec.species_id == "species_kilnmug"
    assert top_sim > 0.98

    # Verify real Postgres `$1..$N` parameterized SQL & `<=>` pgvector operator were executed!
    assert any("<=>" in q and "$1::vector" in q for q in pg_driver.executed_queries)

    # 3. Verify 1-env-var swap parsing & FastAPI running transparently on Postgres+S3!
    pg_app = create_app(
        settings=GatewaySettings(
            db_backend="postgres",
            blob_backend="s3",
            s3_bucket="scanmon-pg-test",
            shells_dir=tmp_path / "shells",
            require_exact_784=False,
        ),
        repo=pg_repo,
        growth_repo=pg_growth,
        blob_store=s3_blobs,
    )
    pg_client = TestClient(pg_app)
    r_h = pg_client.get("/v1/health")
    assert r_h.status_code == 200
    assert r_h.json()["db_backend"] == "postgres"
    assert r_h.json()["blob_backend"] == "s3"
    assert pg_client.get("/v1/species").json()["species_count"] == 6


def test_lane4_gateway_quests_and_zero_power_creep_evolution_gate(tmp_path: Path) -> None:
    settings = GatewaySettings(
        db_path=tmp_path / "scanmon.sqlite3",
        blob_dir=tmp_path / "blobs",
        shells_dir=tmp_path / "shells",
        require_exact_784=False,
    )
    app = create_app(settings=settings)
    client = TestClient(app)

    # 1. GET /v1/world/quests (all 8 + city filters)
    r_all = client.get("/v1/world/quests")
    assert r_all.status_code == 200
    q_all = r_all.json()
    assert q_all["schema_version"] == "scanmon.world_quests.v1"
    assert q_all["quest_count"] == 8

    for city in ("nyc_manhattan_lower", "tokyo_shibuya", "london_soho", "seoul_hongdae"):
        r_c = client.get(f"/v1/world/quests?city_id={city}")
        assert r_c.status_code == 200
        assert r_c.json()["quest_count"] == 2

    # 2. GET /v1/species/{id}/evolutions (0-pt power delta guaranteed for every sidegrade!)
    r_evo = client.get("/v1/species/species_kilnmug/evolutions")
    assert r_evo.status_code == 200
    evo_data = r_evo.json()
    assert evo_data["sidegrade_count"] >= 2
    for entry in evo_data["evolutions"]:
        assert entry["delta_pts"] == 0
        assert entry["cost_pts"] == entry["base_slot_cost_pts"]
        assert entry["ability"]["budget_audit"]["status"] == "APPROVED"
        assert entry["ability"]["vfx_recipe"] is not None
        _validate_against_schema(entry["ability"], "ability_dag.v1.json")

    # 3. POST /v1/species/{id}/evolutions/propose - legal auto-calibrated AI proposal (0 pt creep!)
    r_prop = client.post(
        "/v1/species/species_kilnmug/evolutions/propose",
        json={
            "slot": "core_1",
            "display_name": "Obsidian Steam Vent",
            "target_channel": "Acoustic",
            "synergy_summary": "Acoustic ceramic kiln echo sidegrade with 0-pt budget parity.",
        },
    )
    assert r_prop.status_code == 200
    prop_body = r_prop.json()
    assert prop_body["approved"] is True
    assert prop_body["power_creep_pts"] == 0
    assert prop_body["proposed_cost_pts"] == prop_body["base_slot_cost_pts"]

    # 4. Power-creep rejection test: strict uncalibrated over-budget candidate MUST fail with 422!
    base_c1 = CANONICAL_SPECIES["species_kilnmug"].abilities_primary[1].model_dump(mode="json")
    over_budget = json.loads(json.dumps(base_c1))
    over_budget["dag"]["nodes"][0]["magnitude_milli"] = 5800  # Massive power inflation!
    r_creep = client.post(
        "/v1/species/species_kilnmug/evolutions/propose",
        json={
            "slot": "core_1",
            "display_name": "Overpowered Scald",
            "ability_candidate": over_budget,
            "allow_auto_calibrate": False,
        },
    )
    assert r_creep.status_code == 422

    # 5. Illegal Law 3/4 unconditional immunity candidate rejected cleanly with 422!
    illegal_cc = json.loads(json.dumps(base_c1))
    illegal_cc["envelope"]["timing_ticks"]["windup"] = 8
    illegal_cc["dag"]["nodes"][0]["applies_hard_cc"] = True
    illegal_cc["dag"]["nodes"][0]["duration_ticks"] = 120
    r_illegal = client.post(
        "/v1/species/species_kilnmug/evolutions/propose",
        json={
            "slot": "core_1",
            "display_name": "Infinite Stunlock",
            "ability_candidate": illegal_cc,
            "allow_auto_calibrate": False,
        },
    )
    assert r_illegal.status_code == 422


# ===========================================================================
# Regressions (P0-2 AsyncpgSyncDriver in running loop + P1-1 S3 worker)
# ===========================================================================


def test_asyncpg_sync_driver_runs_safely_inside_active_event_loop_with_typed_dates() -> None:
    """P0-2: AsyncpgSyncDriver uses a persistent background loop+pool & coerces timestamptz/date."""
    from contextlib import asynccontextmanager
    from datetime import date, datetime, timezone

    from scanmon_gateway.storage.postgres_repo import AsyncpgSyncDriver

    captured: list[tuple[str, str, tuple[Any, ...]]] = []
    pool_creations = 0
    pool_closed = False

    class _FakeConn:
        async def execute(self, sql: str, *args: Any) -> None:
            captured.append(("execute", sql, args))

        async def fetchrow(self, sql: str, *args: Any) -> dict[str, Any]:
            captured.append(("fetchrow", sql, args))
            return {"ok": True, "count": 42}

        async def fetch(self, sql: str, *args: Any) -> list[dict[str, Any]]:
            captured.append(("fetch", sql, args))
            return [{"id": 1}, {"id": 2}]

    class _FakePool:
        @asynccontextmanager
        async def acquire(self) -> Any:
            yield _FakeConn()

        async def close(self) -> None:
            nonlocal pool_closed
            pool_closed = True

    async def _fake_pool_factory(dsn: str, *, min_size: int, max_size: int) -> _FakePool:
        nonlocal pool_creations
        pool_creations += 1
        assert dsn == "postgresql://scanmon:test@localhost/scanmon"
        assert min_size == 1 and max_size == 8
        return _FakePool()

    driver = AsyncpgSyncDriver(
        "postgresql://scanmon:test@localhost/scanmon",
        pool_factory=_fake_pool_factory,
    )

    async def _invoke_from_inside_running_fastapi_like_loop() -> None:
        # Must NOT raise `RuntimeError: asyncio.run() cannot be called from a running event loop`!
        driver.execute(
            "INSERT INTO ledger (id, day_utc, created_utc) VALUES ($1, $2::date, $3::timestamptz);",
            ("row_1", "2026-12-09", "2026-12-09T15:30:00Z"),
        )
        row = driver.fetchone("SELECT * FROM ledger WHERE day_utc = $1::date;", ("2026-12-09",))
        assert row == {"ok": True, "count": 42}
        rows = driver.fetchall("SELECT id FROM ledger WHERE created_utc >= $1::timestamptz;", ("2026-12-09T00:00:00Z",))
        assert len(rows) == 2

    asyncio.run(_invoke_from_inside_running_fastapi_like_loop())
    driver.close()

    # Persistent pool created exactly once across all 3 queries and closed cleanly!
    assert pool_creations == 1
    assert pool_closed is True
    assert len(captured) == 3

    # Verify strict asyncpg native datetime/date coercion on ::date and ::timestamptz params
    _, _, exec_args = captured[0]
    assert exec_args[0] == "row_1"
    assert isinstance(exec_args[1], date) and not isinstance(exec_args[1], datetime)
    assert exec_args[1] == date(2026, 12, 9)
    assert isinstance(exec_args[2], datetime) and exec_args[2].tzinfo == timezone.utc


def test_async_shell_worker_replicates_to_s3_blob_store_and_enforces_sha256(tmp_path: Path) -> None:
    """P1-1: AsyncShellGenesisWorker calls S3CompatibleBlobStore.put_shell_glb(..., expected_sha256=...) cleanly."""
    from scanmon_gateway.domain.shell_worker import AsyncShellGenesisWorker
    from scanmon_gateway.domain.species_growth import ShellArtifactInfo, ShellSynthesisOutput
    from scanmon_gateway.storage.blob_store import ForbiddenBlobTypeError
    from scanmon_gateway.storage.growth_repo import GrowthRepository
    from scanmon_gateway.storage.s3_blob_store import (
        InMemoryS3Client,
        S3CompatibleBlobStore,
        S3Config,
    )

    s3_store = S3CompatibleBlobStore(
        config=S3Config(bucket="scanmon-shell-test", prefix="prod"),
        client=InMemoryS3Client(),
    )

    # First verify mismatch rejection directly
    good_glb = b"glTF\x02\x00\x00\x00" + b"\x00" * 64
    good_sha = hashlib.sha256(good_glb).hexdigest()
    with pytest.raises(ForbiddenBlobTypeError):
        s3_store.put_shell_glb(good_glb, expected_sha256="0" * 64)

    stored = s3_store.put_shell_glb(good_glb, expected_sha256=good_sha)
    assert stored.sha256 == good_sha
    assert s3_store.get_shell_glb(good_sha) == good_glb

    # Now run full AsyncShellGenesisWorker with S3CompatibleBlobStore enabled!
    growth_repo = GrowthRepository(tmp_path / "growth.sqlite3")
    shells_dir = tmp_path / "shells"
    shells_dir.mkdir(parents=True, exist_ok=True)
    registered: dict[str, Path] = {}

    def _fake_synth(spec_payload: dict[str, Any], out_dir: Path) -> ShellSynthesisOutput:
        slug = str(spec_payload["species_slug"])
        torso_bytes = b"glTF\x02\x00\x00\x00" + f"torso:{slug}".encode("utf-8") + b"\x00" * 32
        crest_bytes = b"glTF\x02\x00\x00\x00" + f"crest:{slug}".encode("utf-8") + b"\x00" * 32
        torso_path = out_dir / f"{slug}_torso_shell.glb"
        crest_path = out_dir / f"{slug}_crest_shell.glb"
        torso_path.write_bytes(torso_bytes)
        crest_path.write_bytes(crest_bytes)
        return ShellSynthesisOutput(
            species_slug=slug,
            torso=ShellArtifactInfo(
                socket_slot="torso",
                shell_id=f"shell:{slug}_torso_shell",
                file_path=torso_path,
                file_relpath=f"assets/creatures/shells/{torso_path.name}",
                shell_sha256=hashlib.sha256(torso_bytes).hexdigest(),
                tri_count=640,
                byte_size=len(torso_bytes),
                qa_passed=True,
            ),
            crest=ShellArtifactInfo(
                socket_slot="crest",
                shell_id=f"shell:{slug}_crest_shell",
                file_path=crest_path,
                file_relpath=f"assets/creatures/shells/{crest_path.name}",
                shell_sha256=hashlib.sha256(crest_bytes).hexdigest(),
                tri_count=280,
                byte_size=len(crest_bytes),
                qa_passed=True,
            ),
            preview_png=None,
            qa_report_path=None,
            qa_report={"passed": True},
            synthesis_ms=12,
        )

    worker = AsyncShellGenesisWorker(
        growth_repo=growth_repo,
        shells_out_dir=shells_dir,
        blob_store=s3_store,
        on_shell_registered=lambda sha, p: registered.__setitem__(sha, p),
        shell_synthesizer=_fake_synth,
    )

    async def _run_job() -> None:
        job = worker.enqueue(
            shell_spec_payload={
                "species_id": "species_kilnmug",
                "species_slug": "s3_toaster",
                "display_name": "S3 Toaster",
            },
        )
        await worker.drain(timeout_s=5.0)
        assert job.status == "ready", f"Expected ready, got status={job.status} error={job.error}"
        assert job.error is None
        assert job.torso_shell_sha256 is not None
        assert job.crest_shell_sha256 is not None
        assert s3_store.get_shell_glb(job.torso_shell_sha256) is not None
        assert s3_store.get_shell_glb(job.crest_shell_sha256) is not None
        assert job.torso_shell_sha256 in registered
        assert job.crest_shell_sha256 in registered

    asyncio.run(_run_job())

