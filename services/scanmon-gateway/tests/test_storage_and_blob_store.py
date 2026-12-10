"""Local-first SQLite WAL/STRICT persistence, SHA-256 blob store & collision-safe cache tests."""

from __future__ import annotations

import sqlite3
from datetime import datetime, timedelta, timezone

import pytest

from scanmon_gateway.domain.compiler import compile_creature_blueprint
from scanmon_gateway.providers.base import ProviderMeta, pdq_hamming_distance
from scanmon_gateway.storage.blob_store import ContentAddressedBlobStore, ForbiddenBlobTypeError
from scanmon_gateway.storage.sqlite_repo import SQLiteRepository
from tests.conftest import make_species_ir, make_test_webp


def test_blob_store_atomic_json_and_refuses_raw_images(tmp_path):
    store = ContentAddressedBlobStore(tmp_path / "blobs")

    # Valid JSON blueprint stores cleanly and deduplicates by SHA-256
    blob1 = store.put_json({"hello": "scanmon", "budget": 988}, media_type="application/scanmon-blueprint+json")
    blob2 = store.put_json({"budget": 988, "hello": "scanmon"}, media_type="application/scanmon-blueprint+json")
    assert blob1.sha256 == blob2.sha256
    assert store.get_json(blob1.sha256) == {"hello": "scanmon", "budget": 988}

    # Refuses image MIME types explicitly
    webp_bytes = make_test_webp()
    for mime in ("image/webp", "image/jpeg", "image/png", "application/octet-stream"):
        with pytest.raises(ForbiddenBlobTypeError):
            store.put_bytes(webp_bytes, media_type=mime)

    # Refuses raw image binary bytes EVEN IF caller lies and claims application/json!
    with pytest.raises(ForbiddenBlobTypeError):
        store.put_bytes(webp_bytes, media_type="application/json")

    jpeg_bytes = make_test_webp(fmt="JPEG")
    with pytest.raises(ForbiddenBlobTypeError):
        store.put_bytes(jpeg_bytes, media_type="application/json")


def test_sqlite_wal_strict_schema_and_zero_raw_photo_columns(tmp_path):
    store = ContentAddressedBlobStore(tmp_path / "blobs")
    repo = SQLiteRepository(tmp_path / "scanmon.sqlite3", store)

    conn = sqlite3.connect(repo.db_path)
    mode = conn.execute("PRAGMA journal_mode;").fetchone()[0]
    assert mode.lower() == "wal"

    tables = {
        row[0]: row[1]
        for row in conn.execute("SELECT name, sql FROM sqlite_master WHERE type='table'").fetchall()
    }
    for expected in (
        "players",
        "scans",
        "physical_ir_snapshots",
        "species_templates",
        "creature_specimens",
        "assets",
        "cost_ledger",
    ):
        assert expected in tables
        assert "STRICT" in tables[expected]
        assert "element_primary" not in tables[expected]
        assert "image_bytes" not in tables[expected]
        assert "raw_photo" not in tables[expected]
    conn.close()


def test_cache_hit_hamming_20_buckets_and_unique_specimen_identity(tmp_path):
    store = ContentAddressedBlobStore(tmp_path / "blobs")
    repo = SQLiteRepository(tmp_path / "scanmon.sqlite3", store)

    base_pdq = "0" * 64
    # Flip 12 bits (3 hex nibbles = 0xfff -> Hamming distance 12 <= 20!)
    near_pdq = "fff" + "0" * 61
    # Flip 28 bits (7 hex nibbles = 0xfffffff -> Hamming distance 28 > 20!)
    far_pdq = "fffffff" + "0" * 57
    assert pdq_hamming_distance(base_pdq, near_pdq) == 12
    assert pdq_hamming_distance(base_pdq, far_pdq) == 28

    ir1 = make_species_ir("kilnmug", scan_id="scn_cache_base_001", pdq_hex=base_pdq)
    bp1 = compile_creature_blueprint(ir1, specimen_id="spc_player_a_001").blueprint
    meta_paid = ProviderMeta(
        provider_name="anthropic_claude",
        model_id="claude-haiku-5-5",
        is_mock=False,
        input_tokens=800,
        output_tokens=400,
        cache_read_tokens=0,
        cache_creation_tokens=0,
        cost_micro_usd=2240,
        latency_ms=420,
    )
    repo.save_novel_scan_and_specimen(
        player_id="player_a",
        ir=ir1,
        blueprint=bp1,
        aspect_bucket="square",
        dominant_lab_bucket="L3_a2_b2",
        scale_band="handheld_8_20cm",
        cache_hit=False,
        meta=meta_paid,
    )

    # Hit when Hamming <= 20 AND aspect/CIELAB/scale buckets match
    hit = repo.find_cached_ir(
        pdq_hash_hex=near_pdq,
        aspect_bucket="square",
        dominant_lab_bucket="L3_a2_b2",
        scale_band="handheld_8_20cm",
    )
    assert hit is not None
    assert hit.hamming_distance == 12

    # Miss when Hamming > 20
    assert (
        repo.find_cached_ir(
            pdq_hash_hex=far_pdq,
            aspect_bucket="square",
            dominant_lab_bucket="L3_a2_b2",
            scale_band="handheld_8_20cm",
        )
        is None
    )

    # Miss when scale_band or dominant_lab_bucket differs (collision-safe!)
    assert (
        repo.find_cached_ir(
            pdq_hash_hex=near_pdq,
            aspect_bucket="square",
            dominant_lab_bucket="L3_a2_b2",
            scale_band="furniture_50_140cm",
        )
        is None
    )

    # Player B hits cache at $0, yet receives a unique specimen_id & independent persistence
    ir2 = hit.ir.model_copy(
        update={
            "scan_id": "scn_cache_hit_b_002",
            "integrity_attestation": hit.ir.integrity_attestation.model_copy(
                update={"pdq_hash_hex": near_pdq}
            ),
        }
    )
    bp2 = compile_creature_blueprint(ir2, specimen_id="spc_player_b_002").blueprint
    assert bp2.specimen_id != bp1.specimen_id

    meta_cache = ProviderMeta("ir_cache", "claude-haiku-5-5", False, 0, 0, 0, 0, 0, 0)
    repo.save_novel_scan_and_specimen(
        player_id="player_b",
        ir=ir2,
        blueprint=bp2,
        aspect_bucket="square",
        dominant_lab_bucket="L3_a2_b2",
        scale_band="handheld_8_20cm",
        cache_hit=True,
        meta=meta_cache,
    )
    assert repo.get_specimen_blueprint("spc_player_a_001") is not None
    assert repo.get_specimen_blueprint("spc_player_b_002") is not None
    assert repo.get_daily_spend_micro_usd() == 2240  # Cache hit added $0!


def test_24h_re_encounter_dedup_window(tmp_path):
    store = ContentAddressedBlobStore(tmp_path / "blobs")
    repo = SQLiteRepository(tmp_path / "scanmon.sqlite3", store)

    t0 = datetime(2026, 12, 8, 12, 0, 0, tzinfo=timezone.utc)
    pdq = "a" * 64
    ir = make_species_ir("voltcoil", scan_id="scn_reenc_001", pdq_hex=pdq)
    bp = compile_creature_blueprint(ir, specimen_id="spc_reenc_001").blueprint
    meta = ProviderMeta("EXPLICITLY_MOCKED_OFFLINE_FIXTURE", "fixture:v1", True, 0, 0, 0, 0, 0, 2)

    repo.save_novel_scan_and_specimen(
        player_id="player_1",
        ir=ir,
        blueprint=bp,
        aspect_bucket="landscape",
        dominant_lab_bucket="L4_a1_b2",
        scale_band="handheld_8_20cm",
        cache_hit=False,
        meta=meta,
        now=t0,
    )

    # 6 hours later -> RE_ENCOUNTER hit!
    hit_6h = repo.find_recent_player_re_encounter(
        player_id="player_1",
        pdq_hash_hex=pdq,
        aspect_bucket="landscape",
        dominant_lab_bucket="L4_a1_b2",
        scale_band="handheld_8_20cm",
        now=t0 + timedelta(hours=6),
    )
    assert hit_6h is not None
    assert hit_6h.specimen_id == "spc_reenc_001"

    # 25 hours later -> outside 24h window -> None!
    miss_25h = repo.find_recent_player_re_encounter(
        player_id="player_1",
        pdq_hash_hex=pdq,
        aspect_bucket="landscape",
        dominant_lab_bucket="L4_a1_b2",
        scale_band="handheld_8_20cm",
        now=t0 + timedelta(hours=25),
    )
    assert miss_25h is None


def test_database_made_before_rarity_tiers_accepts_every_tier_after_reopen(tmp_path):
    db_path = tmp_path / "scanmon.sqlite3"
    store = ContentAddressedBlobStore(tmp_path / "blobs")
    SQLiteRepository(db_path, store)

    # Rebuild the file the way an older gateway left it: both tables capped at 975..1000.
    conn = sqlite3.connect(db_path, isolation_level=None)
    version = conn.execute("PRAGMA schema_version;").fetchone()[0]
    conn.execute("PRAGMA writable_schema = ON;")
    conn.execute(
        "UPDATE sqlite_master SET sql = replace(sql, 'BETWEEN 840 AND 1560', 'BETWEEN 975 AND 1000') "
        "WHERE type = 'table';"
    )
    conn.execute(f"PRAGMA schema_version = {version + 1};")
    conn.execute("PRAGMA writable_schema = OFF;")
    conn.close()

    def table_sql() -> str:
        with sqlite3.connect(db_path) as check:
            rows = check.execute(
                "SELECT sql FROM sqlite_master WHERE name IN ('species_templates', 'creature_specimens');"
            ).fetchall()
        return " ".join(r[0] for r in rows)

    assert table_sql().count("BETWEEN 975 AND 1000") == 2

    repo = SQLiteRepository(db_path, store)

    assert "BETWEEN 975 AND 1000" not in table_sql()
    assert table_sql().count("BETWEEN 840 AND 1560") == 2

    ir = make_species_ir("kilnmug", scan_id="scn_legacy_db_001", pdq_hex="0" * 64)
    blueprint = compile_creature_blueprint(ir, specimen_id="spc_common_tier").blueprint
    common = blueprint.model_copy(
        update={"combat_budget": blueprint.combat_budget.model_copy(update={"total_pts": 875})}
    )
    repo.save_novel_scan_and_specimen(
        player_id="player_legacy",
        ir=ir,
        blueprint=common,
        aspect_bucket="square",
        dominant_lab_bucket="L3_a2_b2",
        scale_band="handheld_8_20cm",
        cache_hit=False,
        meta=ProviderMeta(
            provider_name="anthropic_claude",
            model_id="claude-haiku-5-5",
            is_mock=False,
            input_tokens=800,
            output_tokens=400,
            cache_read_tokens=0,
            cache_creation_tokens=0,
            cost_micro_usd=2240,
            latency_ms=420,
        ),
    )
    with sqlite3.connect(db_path) as check:
        saved = check.execute(
            "SELECT power_budget_pts FROM creature_specimens WHERE specimen_id = 'spc_common_tier';"
        ).fetchone()
    assert saved == (875,)


def test_runtime_built_shells_default_to_the_data_folder_not_the_authored_assets(monkeypatch):
    from scanmon_gateway.config import GATEWAY_ROOT, REPO_ROOT, GatewaySettings

    monkeypatch.delenv("SCANMON_SHELLS_DIR", raising=False)
    authored = REPO_ROOT / "tools" / "creature-lab" / "outputs" / "shells"
    for settings in (GatewaySettings(), GatewaySettings.from_env()):
        assert settings.shells_dir == GATEWAY_ROOT / "data" / "shells"
        assert not settings.shells_dir.is_relative_to(authored)
