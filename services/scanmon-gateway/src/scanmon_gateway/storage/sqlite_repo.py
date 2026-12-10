"""DomainRepository Protocol & Local-First SQLite (WAL + STRICT) implementation.

Implements contracts:
  - Collision-safe IR cache lookup: 256-bit PDQ (Hamming <= 20) + aspect bucket + dominant
    CIELAB bucket + scale band
  - 24-hour per-player RE_ENCOUNTER deduplication ($0, increments encounter_count)
  - Harmonized 12 novel scans/day cap per player
  - Daily spend kill-switch (SCANMON_DAILY_BUDGET_USD) over cost_ledger
  - Zero raw image bytes stored anywhere
"""

from __future__ import annotations

import json
import sqlite3
from contextlib import closing, contextmanager
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Iterator, Protocol, runtime_checkable

from scanmon_gateway.config import GATEWAY_ROOT
from scanmon_gateway.domain.compiler import CANONICAL_SPECIES
from scanmon_gateway.domain.models import CreatureBlueprint, PhysicalIR, SpeciesEnrichment
from scanmon_gateway.providers.base import ProviderMeta, pdq_hamming_distance
from scanmon_gateway.storage.blob_store import ContentAddressedBlobStore, StoredBlob
from scanmon_gateway.storage.uuidv7 import generate_uuidv7, utc_day_str, utc_now, utc_now_iso

MIGRATION_0001_PATH = Path(__file__).resolve().parent / "migrations" / "0001_init.sql"
_LEGACY_POWER_BUDGET_CHECK = "power_budget_pts BETWEEN 975 AND 1000"
_CURRENT_POWER_BUDGET_CHECK = "power_budget_pts BETWEEN 840 AND 1560"
SPECIES_ENRICHMENTS_FIXTURE_PATH = GATEWAY_ROOT / "fixtures" / "species_enrichments_v1.json"
CACHE_MAX_PDQ_HAMMING = 20
RE_ENCOUNTER_WINDOW_HOURS = 24

_SPECIES_ENRICHMENTS_DDL = """
CREATE TABLE IF NOT EXISTS species_enrichments (
    species_id TEXT PRIMARY KEY REFERENCES species_templates(species_id) ON DELETE RESTRICT,
    model_id TEXT NOT NULL,
    prompt_version TEXT NOT NULL,
    enrichment_blob_sha256 TEXT NOT NULL REFERENCES assets(sha256) ON DELETE RESTRICT,
    enrichment_json TEXT NOT NULL,
    created_utc TEXT NOT NULL,
    updated_utc TEXT NOT NULL
) STRICT;
"""


class PersistenceError(Exception):
    """Base error for persistence/quota violations."""


class DailyScanCapExceededError(PersistenceError):
    """Raised when a player exceeds their daily novel scan quota (default 12/day)."""


class DailySpendBudgetExceededError(PersistenceError):
    """Raised when the gateway hits SCANMON_DAILY_BUDGET_USD before a paid AI call."""


@dataclass(frozen=True, slots=True)
class CacheHitRecord:
    source_scan_id: str
    hamming_distance: int
    ir: PhysicalIR
    ir_blob_sha256: str


@dataclass(frozen=True, slots=True)
class ReEncounterHit:
    specimen_id: str
    source_scan_id: str
    hamming_distance: int
    encounter_count: int
    blueprint: CreatureBlueprint


@runtime_checkable
class DomainRepository(Protocol):
    """Portable persistence boundary (SQLite local-first in M1, Postgres/Supabase in M2+)."""

    def ensure_player(self, player_id: str, *, opt_in_h3_location: bool = False) -> None: ...

    def count_player_novel_scans_today(
        self, player_id: str, *, now: datetime | None = None
    ) -> int: ...

    def find_recent_player_re_encounter(
        self,
        *,
        player_id: str,
        pdq_hash_hex: str,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        now: datetime | None = None,
    ) -> ReEncounterHit | None: ...

    def find_cached_ir(
        self,
        *,
        pdq_hash_hex: str,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
    ) -> CacheHitRecord | None: ...

    def record_re_encounter(
        self,
        *,
        scan_id: str,
        player_id: str,
        specimen_id: str,
        pdq_hash_hex: str,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        origin_h3_cell: str | None,
        now: datetime | None = None,
    ) -> ReEncounterHit: ...

    def save_novel_scan_and_specimen(
        self,
        *,
        player_id: str,
        ir: PhysicalIR,
        blueprint: CreatureBlueprint,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        cache_hit: bool,
        meta: ProviderMeta,
        now: datetime | None = None,
    ) -> None: ...

    def save_rejected_scan(
        self,
        *,
        player_id: str,
        ir: PhysicalIR,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        meta: ProviderMeta,
        now: datetime | None = None,
    ) -> None: ...

    def get_specimen_blueprint(self, specimen_id: str) -> CreatureBlueprint | None: ...

    def save_species_enrichment(
        self,
        enrichment: SpeciesEnrichment,
        *,
        meta: ProviderMeta | None = None,
        now: datetime | None = None,
    ) -> StoredBlob: ...

    def get_species_enrichment(self, species_id: str) -> SpeciesEnrichment | None: ...

    def list_species_enrichments(self) -> dict[str, SpeciesEnrichment]: ...

    def get_daily_spend_micro_usd(self, *, now: datetime | None = None) -> int: ...

    def get_cost_metrics(
        self, *, daily_budget_micro_usd: int, now: datetime | None = None
    ) -> dict[str, Any]: ...


class SQLiteRepository:
    """SQLite 3 (WAL + STRICT + FOREIGN KEYS=ON) implementation of DomainRepository."""

    def __init__(self, db_path: Path, blob_store: ContentAddressedBlobStore) -> None:
        self._db_path = db_path.resolve()
        self._db_path.parent.mkdir(parents=True, exist_ok=True)
        self._blob_store = blob_store
        self._init_schema()
        self._seed_canonical_species()
        self._seed_species_enrichments_from_fixture()

    @property
    def db_path(self) -> Path:
        return self._db_path

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(self._db_path, timeout=10.0)
        with closing(conn):
            conn.row_factory = sqlite3.Row
            conn.execute("PRAGMA journal_mode = WAL;")
            conn.execute("PRAGMA foreign_keys = ON;")
            conn.execute("PRAGMA busy_timeout = 5000;")
            with conn:
                yield conn

    def is_player_h3_opt_in(self, player_id: str) -> bool:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT opt_in_h3_location FROM players WHERE player_id = ?;",
                (player_id,),
            ).fetchone()
            return bool(row and row["opt_in_h3_location"] == 1)

    def _init_schema(self) -> None:
        sql = MIGRATION_0001_PATH.read_text(encoding="utf-8")
        with self._connect() as conn:
            conn.executescript(sql)
            conn.executescript(_SPECIES_ENRICHMENTS_DDL)
        self._widen_legacy_power_budget_checks()

    def _widen_legacy_power_budget_checks(self) -> None:
        """Bring a database made before the rarity tiers up to the current point range.

        Such a file still holds `power_budget_pts BETWEEN 975 AND 1000`, which rejects every
        creature that is not in the uncommon tier. SQLite cannot alter a CHECK, and widening one
        leaves stored rows valid, so the stored table definitions are rewritten in place.
        """
        conn = sqlite3.connect(self._db_path, timeout=10.0, isolation_level=None)
        with closing(conn):
            stale = conn.execute(
                "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND instr(sql, ?) > 0;",
                (_LEGACY_POWER_BUDGET_CHECK,),
            ).fetchone()[0]
            if not stale:
                return
            conn.execute("BEGIN IMMEDIATE;")
            try:
                schema_version = int(conn.execute("PRAGMA schema_version;").fetchone()[0])
                conn.execute("PRAGMA writable_schema = ON;")
                conn.execute(
                    "UPDATE sqlite_master SET sql = replace(sql, ?, ?) "
                    "WHERE type = 'table' AND instr(sql, ?) > 0;",
                    (
                        _LEGACY_POWER_BUDGET_CHECK,
                        _CURRENT_POWER_BUDGET_CHECK,
                        _LEGACY_POWER_BUDGET_CHECK,
                    ),
                )
                conn.execute(f"PRAGMA schema_version = {schema_version + 1};")
                conn.execute("PRAGMA writable_schema = OFF;")
                verdict = conn.execute("PRAGMA integrity_check;").fetchone()[0]
                if verdict != "ok":
                    raise sqlite3.DatabaseError(f"power budget CHECK upgrade failed: {verdict}")
                conn.execute("COMMIT;")
            except BaseException:
                conn.execute("ROLLBACK;")
                raise

    def _seed_canonical_species(self) -> None:
        now_iso = utc_now_iso()
        with self._connect() as conn:
            for sid, tpl in CANONICAL_SPECIES.items():
                ability_sum = sum(
                    a.budget_audit.computed_cost_pts for a in tpl.abilities_primary
                )
                total_pts = 350 + 150 + ability_sum
                tpl_json = json.dumps(
                    {
                        "species_id": tpl.species_id,
                        "display_name": tpl.display_name,
                        "rig_archetype": tpl.rig_archetype,
                        "chassis_form": tpl.chassis_form,
                        "taxonomic_order": tpl.taxonomic_order,
                        "dominant_material": tpl.dominant_material,
                        "base_stats": list(tpl.base_stats),
                        "passive_id": tpl.passive_id,
                        "power_budget_pts": total_pts,
                    },
                    sort_keys=True,
                )
                conn.execute(
                    """
                    INSERT INTO species_templates (
                        species_id, display_name, rig_archetype, chassis_form,
                        taxonomic_order, dominant_material, power_budget_pts,
                        template_json, created_utc
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(species_id) DO NOTHING
                    """,
                    (
                        sid,
                        tpl.display_name,
                        tpl.rig_archetype,
                        tpl.chassis_form,
                        tpl.taxonomic_order,
                        tpl.dominant_material,
                        total_pts,
                        tpl_json,
                        now_iso,
                    ),
                )

    def _seed_species_enrichments_from_fixture(self) -> None:
        """Auto-seed SQLite + SHA-256 blob store from verified fixture pack when empty ($0 startup)."""
        if not SPECIES_ENRICHMENTS_FIXTURE_PATH.is_file():
            return
        with self._connect() as conn:
            row = conn.execute("SELECT COUNT(*) AS cnt FROM species_enrichments;").fetchone()
            if row and int(row["cnt"]) > 0:
                return
        try:
            doc = json.loads(SPECIES_ENRICHMENTS_FIXTURE_PATH.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return
        raw_items = doc.get("enrichments", {})
        items = raw_items.values() if isinstance(raw_items, dict) else raw_items
        for entry in items:
            if not isinstance(entry, dict):
                continue
            sid = entry.get("species_id")
            if sid not in CANONICAL_SPECIES:
                continue
            enrichment = SpeciesEnrichment.model_validate(entry)
            self.save_species_enrichment(enrichment, meta=None)

    def _upsert_asset(
        self,
        conn: sqlite3.Connection,
        *,
        sha256: str,
        media_type: str,
        byte_size: int,
        rel_path: str,
        created_utc: str,
    ) -> None:
        conn.execute(
            """
            INSERT INTO assets (sha256, media_type, byte_size, rel_path, created_utc)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(sha256) DO NOTHING
            """,
            (sha256, media_type, byte_size, rel_path, created_utc),
        )

    def ensure_player(self, player_id: str, *, opt_in_h3_location: bool = False) -> None:
        now_iso = utc_now_iso()
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO players (player_id, created_utc, opt_in_h3_location)
                VALUES (?, ?, ?)
                ON CONFLICT(player_id) DO NOTHING
                """,
                (player_id, now_iso, 1 if opt_in_h3_location else 0),
            )

    def count_player_novel_scans_today(
        self, player_id: str, *, now: datetime | None = None
    ) -> int:
        day_str = utc_day_str(now)
        with self._connect() as conn:
            row = conn.execute(
                """
                SELECT COUNT(*) AS cnt
                FROM scans
                WHERE player_id = ?
                  AND scan_day_utc = ?
                  AND encounter_mode = 'NOVEL_HATCH'
                """,
                (player_id, day_str),
            ).fetchone()
            return int(row["cnt"]) if row else 0

    def find_recent_player_re_encounter(
        self,
        *,
        player_id: str,
        pdq_hash_hex: str,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        now: datetime | None = None,
    ) -> ReEncounterHit | None:
        ref_now = (now or utc_now()).astimezone(timezone.utc)
        cutoff_iso = utc_now_iso(ref_now - timedelta(hours=RE_ENCOUNTER_WINDOW_HOURS))

        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT s.scan_id, s.pdq_hash_hex, c.specimen_id, c.encounter_count, c.blueprint_json
                FROM scans s
                JOIN creature_specimens c ON c.scan_id = s.scan_id
                WHERE s.player_id = ?
                  AND s.created_utc >= ?
                  AND s.safety_verdict = 'safe'
                  AND s.encounter_mode = 'NOVEL_HATCH'
                  AND s.aspect_bucket = ?
                  AND s.dominant_lab_bucket = ?
                  AND s.scale_band = ?
                ORDER BY s.created_utc DESC
                LIMIT 64
                """,
                (player_id, cutoff_iso, aspect_bucket, dominant_lab_bucket, scale_band),
            ).fetchall()

        best: tuple[int, sqlite3.Row] | None = None
        for row in rows:
            dist = pdq_hamming_distance(pdq_hash_hex, row["pdq_hash_hex"])
            if dist <= CACHE_MAX_PDQ_HAMMING:
                if best is None or dist < best[0]:
                    best = (dist, row)

        if best is None:
            return None

        dist, row = best
        bp = CreatureBlueprint.model_validate_json(row["blueprint_json"])
        return ReEncounterHit(
            specimen_id=row["specimen_id"],
            source_scan_id=row["scan_id"],
            hamming_distance=dist,
            encounter_count=int(row["encounter_count"]),
            blueprint=bp,
        )

    def find_cached_ir(
        self,
        *,
        pdq_hash_hex: str,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
    ) -> CacheHitRecord | None:
        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT s.scan_id, s.pdq_hash_hex, p.ir_json, p.ir_blob_sha256
                FROM scans s
                JOIN physical_ir_snapshots p ON p.scan_id = s.scan_id
                WHERE s.safety_verdict = 'safe'
                  AND s.ip_risk_level != 'protected_character'
                  AND s.aspect_bucket = ?
                  AND s.dominant_lab_bucket = ?
                  AND s.scale_band = ?
                ORDER BY s.created_utc DESC
                LIMIT 128
                """,
                (aspect_bucket, dominant_lab_bucket, scale_band),
            ).fetchall()

        best: tuple[int, sqlite3.Row] | None = None
        for row in rows:
            dist = pdq_hamming_distance(pdq_hash_hex, row["pdq_hash_hex"])
            if dist <= CACHE_MAX_PDQ_HAMMING:
                if best is None or dist < best[0]:
                    best = (dist, row)

        if best is None:
            return None

        dist, row = best
        ir = PhysicalIR.model_validate_json(row["ir_json"])
        return CacheHitRecord(
            source_scan_id=row["scan_id"],
            hamming_distance=dist,
            ir=ir,
            ir_blob_sha256=row["ir_blob_sha256"],
        )

    def record_re_encounter(
        self,
        *,
        scan_id: str,
        player_id: str,
        specimen_id: str,
        pdq_hash_hex: str,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        origin_h3_cell: str | None,
        now: datetime | None = None,
    ) -> ReEncounterHit:
        ts = now or utc_now()
        now_iso = utc_now_iso(ts)
        day_str = utc_day_str(ts)

        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO scans (
                    scan_id, player_id, created_utc, scan_day_utc,
                    pdq_hash_hex, aspect_bucket, dominant_lab_bucket, scale_band,
                    safety_verdict, ip_risk_level, origin_h3_cell,
                    cache_hit, encounter_mode, provider_name, ir_blob_sha256
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'safe', 'none', ?, 1, 'RE_ENCOUNTER', 'cache_re_encounter', NULL)
                """,
                (
                    scan_id,
                    player_id,
                    now_iso,
                    day_str,
                    pdq_hash_hex,
                    aspect_bucket,
                    dominant_lab_bucket,
                    scale_band,
                    origin_h3_cell,
                ),
            )
            conn.execute(
                """
                UPDATE creature_specimens
                SET encounter_count = encounter_count + 1,
                    last_encounter_utc = ?
                WHERE specimen_id = ?
                """,
                (now_iso, specimen_id),
            )
            row = conn.execute(
                """
                SELECT specimen_id, scan_id, encounter_count, blueprint_json
                FROM creature_specimens
                WHERE specimen_id = ?
                """,
                (specimen_id,),
            ).fetchone()
            assert row is not None
            bp = CreatureBlueprint.model_validate_json(row["blueprint_json"])
            return ReEncounterHit(
                specimen_id=row["specimen_id"],
                source_scan_id=row["scan_id"],
                hamming_distance=0,
                encounter_count=int(row["encounter_count"]),
                blueprint=bp,
            )

    def save_novel_scan_and_specimen(
        self,
        *,
        player_id: str,
        ir: PhysicalIR,
        blueprint: CreatureBlueprint,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        cache_hit: bool,
        meta: ProviderMeta,
        now: datetime | None = None,
    ) -> None:
        ts = now or utc_now()
        now_iso = utc_now_iso(ts)
        day_str = utc_day_str(ts)

        ir_dict = ir.model_dump(mode="json")
        bp_dict = blueprint.model_dump(mode="json")
        ir_blob = self._blob_store.put_json(
            ir_dict, media_type="application/scanmon-ir+json"
        )
        bp_blob = self._blob_store.put_json(
            bp_dict, media_type="application/scanmon-blueprint+json"
        )

        ir_json_str = json.dumps(ir_dict, sort_keys=True, separators=(",", ":"))
        bp_json_str = json.dumps(bp_dict, sort_keys=True, separators=(",", ":"))

        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO players (player_id, created_utc, opt_in_h3_location)
                VALUES (?, ?, 0)
                ON CONFLICT(player_id) DO NOTHING
                """,
                (player_id, now_iso),
            )
            self._upsert_asset(
                conn,
                sha256=ir_blob.sha256,
                media_type=ir_blob.media_type,
                byte_size=ir_blob.byte_size,
                rel_path=ir_blob.rel_path,
                created_utc=now_iso,
            )
            self._upsert_asset(
                conn,
                sha256=bp_blob.sha256,
                media_type=bp_blob.media_type,
                byte_size=bp_blob.byte_size,
                rel_path=bp_blob.rel_path,
                created_utc=now_iso,
            )
            conn.execute(
                """
                INSERT INTO scans (
                    scan_id, player_id, created_utc, scan_day_utc,
                    pdq_hash_hex, aspect_bucket, dominant_lab_bucket, scale_band,
                    safety_verdict, ip_risk_level, origin_h3_cell,
                    cache_hit, encounter_mode, provider_name, ir_blob_sha256
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'NOVEL_HATCH', ?, ?)
                """,
                (
                    ir.scan_id,
                    player_id,
                    now_iso,
                    day_str,
                    ir.integrity_attestation.pdq_hash_hex,
                    aspect_bucket,
                    dominant_lab_bucket,
                    scale_band,
                    ir.integrity_attestation.safety_verdict,
                    ir.integrity_attestation.ip_risk_level,
                    ir.integrity_attestation.origin_h3_cell,
                    1 if cache_hit else 0,
                    meta.provider_name,
                    ir_blob.sha256,
                ),
            )
            conn.execute(
                """
                INSERT INTO physical_ir_snapshots (
                    ir_id, scan_id, schema_version, created_utc, ir_blob_sha256, ir_json
                ) VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    generate_uuidv7(),
                    ir.scan_id,
                    ir.schema_version,
                    now_iso,
                    ir_blob.sha256,
                    ir_json_str,
                ),
            )
            conn.execute(
                """
                INSERT INTO creature_specimens (
                    specimen_id, player_id, scan_id, species_id, display_name,
                    rig_archetype, chassis_form, taxonomic_order, dominant_material,
                    discovery_rarity_tier, power_budget_pts, blueprint_blob_sha256,
                    blueprint_json, encounter_count, created_utc, last_encounter_utc
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
                """,
                (
                    blueprint.specimen_id,
                    player_id,
                    ir.scan_id,
                    blueprint.species_id,
                    blueprint.display_name,
                    blueprint.taxonomy.rig_archetype,
                    blueprint.taxonomy.chassis_form,
                    blueprint.taxonomy.taxonomic_order,
                    blueprint.taxonomy.dominant_material,
                    blueprint.taxonomy.discovery_rarity_tier,
                    blueprint.combat_budget.total_pts,
                    bp_blob.sha256,
                    bp_json_str,
                    now_iso,
                    now_iso,
                ),
            )
            conn.execute(
                """
                INSERT INTO cost_ledger (
                    entry_id, scan_id, day_utc, created_utc, provider_name, model_id,
                    is_mock, input_tokens, output_tokens, cache_read_tokens,
                    cache_creation_tokens, cost_micro_usd
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    generate_uuidv7(),
                    ir.scan_id,
                    day_str,
                    now_iso,
                    meta.provider_name,
                    meta.model_id,
                    1 if meta.is_mock else 0,
                    meta.input_tokens,
                    meta.output_tokens,
                    meta.cache_read_tokens,
                    meta.cache_creation_tokens,
                    meta.cost_micro_usd,
                ),
            )

    def save_rejected_scan(
        self,
        *,
        player_id: str,
        ir: PhysicalIR,
        aspect_bucket: str,
        dominant_lab_bucket: str,
        scale_band: str,
        meta: ProviderMeta,
        now: datetime | None = None,
    ) -> None:
        ts = now or utc_now()
        now_iso = utc_now_iso(ts)
        day_str = utc_day_str(ts)

        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO players (player_id, created_utc, opt_in_h3_location)
                VALUES (?, ?, 0)
                ON CONFLICT(player_id) DO NOTHING
                """,
                (player_id, now_iso),
            )
            conn.execute(
                """
                INSERT INTO scans (
                    scan_id, player_id, created_utc, scan_day_utc,
                    pdq_hash_hex, aspect_bucket, dominant_lab_bucket, scale_band,
                    safety_verdict, ip_risk_level, origin_h3_cell,
                    cache_hit, encounter_mode, provider_name, ir_blob_sha256
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 0, 'REJECTED', ?, NULL)
                """,
                (
                    ir.scan_id,
                    player_id,
                    now_iso,
                    day_str,
                    ir.integrity_attestation.pdq_hash_hex,
                    aspect_bucket,
                    dominant_lab_bucket,
                    scale_band,
                    ir.integrity_attestation.safety_verdict,
                    ir.integrity_attestation.ip_risk_level,
                    meta.provider_name,
                ),
            )
            conn.execute(
                """
                INSERT INTO cost_ledger (
                    entry_id, scan_id, day_utc, created_utc, provider_name, model_id,
                    is_mock, input_tokens, output_tokens, cache_read_tokens,
                    cache_creation_tokens, cost_micro_usd
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    generate_uuidv7(),
                    ir.scan_id,
                    day_str,
                    now_iso,
                    meta.provider_name,
                    meta.model_id,
                    1 if meta.is_mock else 0,
                    meta.input_tokens,
                    meta.output_tokens,
                    meta.cache_read_tokens,
                    meta.cache_creation_tokens,
                    meta.cost_micro_usd,
                ),
            )

    def species_id_for_scan(self, scan_id: str) -> str | None:
        """The species the creature made from this scan belongs to, if one was made."""
        with self._connect() as conn:
            row = conn.execute(
                "SELECT species_id FROM creature_specimens WHERE scan_id = ? LIMIT 1",
                (scan_id,),
            ).fetchone()
            return None if row is None else str(row["species_id"])

    def get_specimen_blueprint(self, specimen_id: str) -> CreatureBlueprint | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT blueprint_json FROM creature_specimens WHERE specimen_id = ?",
                (specimen_id,),
            ).fetchone()
            if row is None:
                return None
            return CreatureBlueprint.model_validate_json(row["blueprint_json"])

    def save_species_enrichment(
        self,
        enrichment: SpeciesEnrichment,
        *,
        meta: ProviderMeta | None = None,
        now: datetime | None = None,
    ) -> StoredBlob:
        """Persist validated SpeciesEnrichment in SQLite + SHA-256 JSON blob store."""
        ts = now or utc_now()
        now_iso = utc_now_iso(ts)
        enr_dict = enrichment.model_dump(mode="json")
        blob = self._blob_store.put_json(enr_dict, media_type="application/json")
        enr_json_str = json.dumps(enr_dict, sort_keys=True, separators=(",", ":"))

        with self._connect() as conn:
            self._upsert_asset(
                conn,
                sha256=blob.sha256,
                media_type=blob.media_type,
                byte_size=blob.byte_size,
                rel_path=blob.rel_path,
                created_utc=now_iso,
            )
            conn.execute(
                """
                INSERT INTO species_enrichments (
                    species_id, model_id, prompt_version, enrichment_blob_sha256,
                    enrichment_json, created_utc, updated_utc
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(species_id) DO UPDATE SET
                    model_id = excluded.model_id,
                    prompt_version = excluded.prompt_version,
                    enrichment_blob_sha256 = excluded.enrichment_blob_sha256,
                    enrichment_json = excluded.enrichment_json,
                    updated_utc = excluded.updated_utc
                """,
                (
                    enrichment.species_id,
                    enrichment.model_id,
                    enrichment.prompt_version,
                    blob.sha256,
                    enr_json_str,
                    now_iso,
                    now_iso,
                ),
            )
            if meta is not None and meta.cost_micro_usd > 0:
                conn.execute(
                    """
                    INSERT INTO cost_ledger (
                        entry_id, scan_id, day_utc, created_utc, provider_name, model_id,
                        is_mock, input_tokens, output_tokens, cache_read_tokens,
                        cache_creation_tokens, cost_micro_usd
                    ) VALUES (?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        generate_uuidv7(),
                        utc_day_str(ts),
                        now_iso,
                        meta.provider_name,
                        meta.model_id,
                        1 if meta.is_mock else 0,
                        meta.input_tokens,
                        meta.output_tokens,
                        meta.cache_read_tokens,
                        meta.cache_creation_tokens,
                        meta.cost_micro_usd,
                    ),
                )
        return blob

    def get_species_enrichment(self, species_id: str) -> SpeciesEnrichment | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT enrichment_json FROM species_enrichments WHERE species_id = ?",
                (species_id,),
            ).fetchone()
            if row is None:
                return None
            return SpeciesEnrichment.model_validate_json(row["enrichment_json"])

    def list_species_enrichments(self) -> dict[str, SpeciesEnrichment]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT species_id, enrichment_json FROM species_enrichments ORDER BY species_id"
            ).fetchall()
        return {
            row["species_id"]: SpeciesEnrichment.model_validate_json(row["enrichment_json"])
            for row in rows
        }

    def record_cost_entry(
        self,
        *,
        meta: ProviderMeta,
        scan_id: str | None = None,
        now: datetime | None = None,
    ) -> None:
        """Directly append a ledger record (useful for spend accounting / testing)."""
        ts = now or utc_now()
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO cost_ledger (
                    entry_id, scan_id, day_utc, created_utc, provider_name, model_id,
                    is_mock, input_tokens, output_tokens, cache_read_tokens,
                    cache_creation_tokens, cost_micro_usd
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    generate_uuidv7(),
                    scan_id,
                    utc_day_str(ts),
                    utc_now_iso(ts),
                    meta.provider_name,
                    meta.model_id,
                    1 if meta.is_mock else 0,
                    meta.input_tokens,
                    meta.output_tokens,
                    meta.cache_read_tokens,
                    meta.cache_creation_tokens,
                    meta.cost_micro_usd,
                ),
            )

    def get_daily_spend_micro_usd(self, *, now: datetime | None = None) -> int:
        day_str = utc_day_str(now)
        with self._connect() as conn:
            row = conn.execute(
                "SELECT COALESCE(SUM(cost_micro_usd), 0) AS total FROM cost_ledger WHERE day_utc = ?",
                (day_str,),
            ).fetchone()
            return int(row["total"]) if row else 0

    def get_cost_metrics(
        self, *, daily_budget_micro_usd: int, now: datetime | None = None
    ) -> dict[str, Any]:
        day_str = utc_day_str(now)
        with self._connect() as conn:
            today_row = conn.execute(
                """
                SELECT
                    COUNT(*) AS calls,
                    COALESCE(SUM(input_tokens), 0) AS input_tokens,
                    COALESCE(SUM(output_tokens), 0) AS output_tokens,
                    COALESCE(SUM(cache_read_tokens), 0) AS cache_read_tokens,
                    COALESCE(SUM(cache_creation_tokens), 0) AS cache_creation_tokens,
                    COALESCE(SUM(cost_micro_usd), 0) AS cost_micro_usd
                FROM cost_ledger
                WHERE day_utc = ?
                """,
                (day_str,),
            ).fetchone()

            by_provider = conn.execute(
                """
                SELECT
                    provider_name,
                    model_id,
                    is_mock,
                    COUNT(*) AS calls,
                    COALESCE(SUM(cost_micro_usd), 0) AS cost_micro_usd
                FROM cost_ledger
                GROUP BY provider_name, model_id, is_mock
                ORDER BY provider_name, model_id
                """
            ).fetchall()

            scan_stats = conn.execute(
                """
                SELECT
                    COUNT(*) AS total_scans,
                    COALESCE(SUM(CASE WHEN encounter_mode = 'NOVEL_HATCH' THEN 1 ELSE 0 END), 0) AS novel_hatches,
                    COALESCE(SUM(CASE WHEN encounter_mode = 'RE_ENCOUNTER' THEN 1 ELSE 0 END), 0) AS re_encounters,
                    COALESCE(SUM(CASE WHEN cache_hit = 1 THEN 1 ELSE 0 END), 0) AS cache_hits
                FROM scans
                """
            ).fetchone()

        today_micro = int(today_row["cost_micro_usd"]) if today_row else 0
        remaining_micro = max(0, daily_budget_micro_usd - today_micro)

        return {
            "day_utc": day_str,
            "daily_budget_usd": round(daily_budget_micro_usd / 1_000_000, 6),
            "today_spend_micro_usd": today_micro,
            "today_spend_usd": round(today_micro / 1_000_000, 6),
            "remaining_daily_budget_usd": round(remaining_micro / 1_000_000, 6),
            "kill_switch_tripped": today_micro >= daily_budget_micro_usd,
            "today_tokens": {
                "calls": int(today_row["calls"]) if today_row else 0,
                "input_tokens": int(today_row["input_tokens"]) if today_row else 0,
                "output_tokens": int(today_row["output_tokens"]) if today_row else 0,
                "cache_read_tokens": int(today_row["cache_read_tokens"]) if today_row else 0,
                "cache_creation_tokens": int(today_row["cache_creation_tokens"]) if today_row else 0,
            },
            "scan_counts": {
                "total_scans": int(scan_stats["total_scans"]) if scan_stats else 0,
                "novel_hatches": int(scan_stats["novel_hatches"]) if scan_stats else 0,
                "re_encounters": int(scan_stats["re_encounters"]) if scan_stats else 0,
                "cache_hits": int(scan_stats["cache_hits"]) if scan_stats else 0,
            },
            "by_provider": [
                {
                    "provider_name": r["provider_name"],
                    "model_id": r["model_id"],
                    "is_mock": bool(r["is_mock"]),
                    "calls": int(r["calls"]),
                    "cost_micro_usd": int(r["cost_micro_usd"]),
                }
                for r in by_provider
            ],
        }
