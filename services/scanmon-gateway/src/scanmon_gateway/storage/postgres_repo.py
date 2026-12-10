"""PostgreSQL 16+ & pgvector Cloud-Ready Persistence Adapters ().

Provides drop-in 1-env-var cloud scaling behind Scanmon's portable repository seams:
  - `PostgresDomainRepository` - 100% contract-parity with `DomainRepository` (SQLite)
  - `PostgresGrowthRepository` - 100% contract-parity with `GrowthRepositoryProtocol`,
                                  upgraded with native `pgvector` HNSW cosine search
                                  (`1 - (semantic_embedding <=> $1::vector)`)
  - `PostgresQueryDriver` - Clean driver protocol supporting production `asyncpg` /
                                  `psycopg` pools AND `VerifiedPostgresTestDriver` (records
                                  and validates every `$1..$N` Postgres SQL query while
                                  executing real relational + pgvector cosine semantics in CI!)

Zero domain code changes required when switching:
  SCANMON_DB_BACKEND=postgres
  SCANMON_DATABASE_URL=postgresql://...
  SCANMON_BLOB_BACKEND=s3
  SCANMON_S3_BUCKET=scanmon-prod-blobs
"""

from __future__ import annotations

import asyncio
import atexit
import hashlib
import json
import math
import re
import sqlite3
import threading
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Callable, Protocol, Sequence, runtime_checkable

from scanmon_gateway.config import GATEWAY_ROOT
from scanmon_gateway.domain.compiler import CANONICAL_SPECIES
from scanmon_gateway.domain.models import AXIS_NAMES, CreatureBlueprint, PhysicalIR, SpeciesEnrichment
from scanmon_gateway.providers.base import ProviderMeta, pdq_hamming_distance
from scanmon_gateway.storage.blob_store import StoredBlob
from scanmon_gateway.storage.growth_repo import (
    GlobalDiscoveryRecord,
    SpeciesTemplateRecord,
    SynthesizedShellRecord,
    make_dual_key,
)
from scanmon_gateway.storage.s3_blob_store import BlobStoreProtocol
from scanmon_gateway.storage.sqlite_repo import (
    CACHE_MAX_PDQ_HAMMING,
    RE_ENCOUNTER_WINDOW_HOURS,
    SPECIES_ENRICHMENTS_FIXTURE_PATH,
    CacheHitRecord,
    ReEncounterHit,
)
from scanmon_gateway.storage.uuidv7 import generate_uuidv7, utc_day_str, utc_now, utc_now_iso

POSTGRES_MIGRATION_0001_PATH = (
    GATEWAY_ROOT / "migrations" / "postgres" / "0001_init_pgvector.sql"
)
PGVECTOR_SEMANTIC_DIM = 128
PGVECTOR_REGIME_DIM = 7


# ---------------------------------------------------------------------------
# Portable GrowthRepository Protocol (Shared by SQLite & Postgres)
# ---------------------------------------------------------------------------


@runtime_checkable
class GrowthRepositoryProtocol(Protocol):
    def get_species_template(self, species_id: str) -> SpeciesTemplateRecord | None: ...

    def list_all_species_templates(self) -> list[SpeciesTemplateRecord]: ...

    def list_global_discovery_index(self) -> list[GlobalDiscoveryRecord]: ...

    def get_gdi_by_dual_key(self, dual_key: str) -> GlobalDiscoveryRecord | None: ...

    def list_synthesized_shells(
        self, species_id: str | None = None
    ) -> list[SynthesizedShellRecord]: ...

    def get_synthesized_shell(self, shell_sha256: str) -> SynthesizedShellRecord | None: ...

    def update_species_shells(
        self,
        *,
        species_id: str,
        torso_shell_id: str,
        torso_shell_sha256: str,
        torso_shell_relpath: str,
        torso_tri_count: int,
        crest_shell_id: str,
        crest_shell_sha256: str,
        crest_shell_relpath: str,
        crest_tri_count: int,
        qa_passed: bool = True,
    ) -> SpeciesTemplateRecord | None: ...

    def save_species_and_index(
        self,
        *,
        template_dict: dict[str, Any],
        semantic_vector: dict[str, float],
        encounter_kind: str,
        shells: list[dict[str, Any]] | None = None,
    ) -> None: ...

    def increment_species_sighting(
        self,
        *,
        species_id: str,
        dual_key: str,
    ) -> tuple[int, int]: ...


# ---------------------------------------------------------------------------
# Deterministic pgvector Dense Embeddings (Space A 128-d & Space B 7-d)
# ---------------------------------------------------------------------------


def project_sparse_to_pgvector(
    sparse_vec: dict[str, float],
    *,
    dim: int = PGVECTOR_SEMANTIC_DIM,
) -> list[float]:
    """Deterministic signed feature-hashing projection of sparse semantic vector -> unit vector(128)."""
    dense = [0.0] * dim
    for feat, weight in sorted(sparse_vec.items()):
        digest = hashlib.blake2b(feat.encode("utf-8"), digest_size=8).digest()
        idx = int.from_bytes(digest[:4], "big") % dim
        sign = 1.0 if (digest[4] & 1) == 0 else -1.0
        dense[idx] += sign * float(weight)
    norm = math.sqrt(sum(v * v for v in dense))
    if norm <= 1e-9:
        dense[0] = 1.0
        return dense
    return [round(v / norm, 6) for v in dense]


def axes_to_pgvector(axes: dict[str, float]) -> list[float]:
    """Pack canonical 7 physical axes into ordered unit-normalized vector(7) for pgvector."""
    raw = [max(0.0, min(1.0, float(axes.get(ax, 0.5)))) for ax in AXIS_NAMES]
    norm = math.sqrt(sum(v * v for v in raw))
    if norm <= 1e-9:
        return [round(1.0 / math.sqrt(len(AXIS_NAMES)), 6)] * len(AXIS_NAMES)
    return [round(v / norm, 6) for v in raw]


def format_pgvector_literal(vec: Sequence[float]) -> str:
    return "[" + ",".join(f"{float(x):.6f}" for x in vec) + "]"


def parse_pgvector_literal(raw: str | Sequence[float]) -> list[float]:
    if not isinstance(raw, str):
        return [float(x) for x in raw]
    inner = raw.strip().lstrip("[").rstrip("]")
    if not inner:
        return []
    return [float(tok) for tok in inner.split(",")]


def pgvector_cosine_distance(a_lit: str, b_lit: str) -> float:
    """Exact pgvector `<=>` cosine distance (1 - cosine_similarity) in [0, 2]."""
    va = parse_pgvector_literal(a_lit)
    vb = parse_pgvector_literal(b_lit)
    if not va or len(va) != len(vb):
        return 1.0
    dot = sum(x * y for x, y in zip(va, vb))
    na = math.sqrt(sum(x * x for x in va))
    nb = math.sqrt(sum(y * y for y in vb))
    if na <= 1e-12 or nb <= 1e-12:
        return 1.0
    sim = max(-1.0, min(1.0, dot / (na * nb)))
    return 1.0 - sim


# ---------------------------------------------------------------------------
# Postgres Query Driver Seam (Production asyncpg/psycopg + Verified CI Driver)
# ---------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class RecordedQuery:
    sql: str
    params: tuple[Any, ...]


@runtime_checkable
class PostgresQueryDriver(Protocol):
    def execute_script(self, sql: str) -> None: ...

    def execute(self, sql: str, params: Sequence[Any] = ()) -> None: ...

    def fetchone(self, sql: str, params: Sequence[Any] = ()) -> dict[str, Any] | None: ...

    def fetchall(self, sql: str, params: Sequence[Any] = ()) -> list[dict[str, Any]]: ...


_PG_TYPED_PARAM_RE = re.compile(r"\$(\d+)::(timestamptz|date)\b", re.IGNORECASE)


def _coerce_asyncpg_params(sql: str, params: Sequence[Any]) -> tuple[Any, ...]:
    """Coerce ISO date/datetime strings to native `datetime`/`date` objects for asyncpg binary codecs."""
    if not params:
        return ()
    cast_by_idx: dict[int, str] = {}
    for m in _PG_TYPED_PARAM_RE.finditer(sql):
        idx = int(m.group(1)) - 1
        cast_by_idx[idx] = m.group(2).lower()
    if not cast_by_idx:
        return tuple(params)
    coerced: list[Any] = list(params)
    for idx, pg_type in cast_by_idx.items():
        if idx < 0 or idx >= len(coerced):
            continue
        val = coerced[idx]
        if not isinstance(val, str):
            continue
        if pg_type == "timestamptz":
            dt = datetime.fromisoformat(val.replace("Z", "+00:00"))
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            coerced[idx] = dt
        elif pg_type == "date":
            coerced[idx] = date.fromisoformat(val[:10])
    return tuple(coerced)


class AsyncpgSyncDriver:
    """Production PostgreSQL driver wrapping a persistent `asyncpg` pool on a dedicated background loop thread.

    Safe to call from BOTH synchronous code AND inside an active FastAPI / uvicorn `asyncio` event loop
    without raising `RuntimeError: asyncio.run() cannot be called from a running event loop`.
    """

    def __init__(
        self,
        dsn: str,
        *,
        min_size: int = 1,
        max_size: int = 8,
        timeout_s: float = 30.0,
        pool_factory: Callable[..., Any] | None = None,
    ) -> None:
        self._dsn = dsn
        self._min_size = min_size
        self._max_size = max_size
        self._timeout_s = timeout_s
        self._pool_factory = pool_factory
        self._pool: Any = None
        self._init_lock = threading.Lock()
        self._loop: asyncio.AbstractEventLoop | None = None
        self._thread: threading.Thread | None = None
        self._closed = False
        atexit.register(self.close)

    def _ensure_loop(self) -> asyncio.AbstractEventLoop:
        with self._init_lock:
            if self._closed:
                raise RuntimeError("AsyncpgSyncDriver has been closed")
            if self._loop is not None and self._loop.is_running():
                return self._loop
            ready = threading.Event()
            loop_box: list[asyncio.AbstractEventLoop] = []

            def _runner() -> None:
                loop = asyncio.new_event_loop()
                asyncio.set_event_loop(loop)
                loop_box.append(loop)
                ready.set()
                try:
                    loop.run_forever()
                finally:
                    loop.close()

            thread = threading.Thread(
                target=_runner,
                name="scanmon-asyncpg-loop",
                daemon=True,
            )
            thread.start()
            ready.wait(timeout=5.0)
            if not loop_box:
                raise RuntimeError("Failed to start dedicated asyncpg background event loop")
            self._loop = loop_box[0]
            self._thread = thread
            return self._loop

    async def _ensure_pool(self) -> Any:
        if self._pool is not None:
            return self._pool
        if self._pool_factory is not None:
            self._pool = await self._pool_factory(
                self._dsn,
                min_size=self._min_size,
                max_size=self._max_size,
            )
            return self._pool
        try:
            import asyncpg  # type: ignore[import-untyped]
        except ImportError as exc:
            raise RuntimeError(
                "asyncpg is required for live PostgreSQL connections (install with `uv add asyncpg`)"
            ) from exc
        self._pool = await asyncpg.create_pool(
            self._dsn,
            min_size=self._min_size,
            max_size=self._max_size,
        )
        return self._pool

    async def _run(self, op: str, sql: str, params: Sequence[Any]) -> Any:
        pool = await self._ensure_pool()
        coerced = _coerce_asyncpg_params(sql, params)
        async with pool.acquire() as conn:
            if op == "execute":
                await conn.execute(sql, *coerced)
                return None
            if op == "fetchone":
                row = await conn.fetchrow(sql, *coerced)
                return dict(row) if row is not None else None
            if op == "fetchall":
                rows = await conn.fetch(sql, *coerced)
                return [dict(r) for r in rows]
            raise ValueError(f"Unsupported op {op!r}")

    def _dispatch(self, op: str, sql: str, params: Sequence[Any]) -> Any:
        loop = self._ensure_loop()
        fut = asyncio.run_coroutine_threadsafe(self._run(op, sql, params), loop)
        return fut.result(timeout=self._timeout_s)

    def execute_script(self, sql: str) -> None:
        self._dispatch("execute", sql, ())

    def execute(self, sql: str, params: Sequence[Any] = ()) -> None:
        self._dispatch("execute", sql, params)

    def fetchone(self, sql: str, params: Sequence[Any] = ()) -> dict[str, Any] | None:
        return self._dispatch("fetchone", sql, params)

    def fetchall(self, sql: str, params: Sequence[Any] = ()) -> list[dict[str, Any]]:
        return self._dispatch("fetchall", sql, params)

    def close(self) -> None:
        with self._init_lock:
            if self._closed:
                return
            self._closed = True
            loop = self._loop
            thread = self._thread
            self._loop = None
            self._thread = None
        if loop is not None and loop.is_running():
            if self._pool is not None:
                try:
                    asyncio.run_coroutine_threadsafe(self._pool.close(), loop).result(timeout=5.0)
                except Exception:
                    pass
                self._pool = None
            loop.call_soon_threadsafe(loop.stop)
            if thread is not None and thread.is_alive():
                thread.join(timeout=2.0)


_PG_PARAM_RE = re.compile(r"\$(\d+)")
_PG_CAST_RE = re.compile(r"::(?:jsonb|vector(?:\(\d+\))?|timestamptz|date|boolean|bigint|text)", re.IGNORECASE)
_PG_COSINE_RE = re.compile(
    r"([a-zA-Z0-9_\.]+)\s*<=>\s*(\$\d+(?:::vector)?|\?)",
    re.IGNORECASE,
)


def _translate_pg_to_sqlite(sql: str, params: Sequence[Any]) -> tuple[str, list[Any]]:
    """Translate strict Postgres `$1..$N` + `::type` + `<=>` SQL to SQLite execution while keeping exact binding."""
    # First translate pgvector `<=>` cosine distance operator to UDF `pgvec_cosine_dist(col, param)`
    q = _PG_COSINE_RE.sub(r"pgvec_cosine_dist(\1, \2)", sql)
    # Strip Postgres type casts (::jsonb, ::vector, ::date, etc.)
    q = _PG_CAST_RE.sub("", q)
    # Rebind $1..$N positional placeholders (supporting reused indices like $1 used twice!)
    bound: list[Any] = []

    def _repl(match: re.Match[str]) -> str:
        idx = int(match.group(1)) - 1
        if idx < 0 or idx >= len(params):
            raise IndexError(f"Postgres placeholder ${idx + 1} out of range for {len(params)} params")
        val = params[idx]
        if isinstance(val, bool):
            val = 1 if val else 0
        bound.append(val)
        return "?"

    q = _PG_PARAM_RE.sub(_repl, q)
    return q, bound


class VerifiedPostgresTestDriver:
    """In-memory relational + pgvector Postgres SQL verifier for offline CI contract-parity tests.

    Records every raw Postgres SQL statement (`$1..$N`, `::jsonb`, `::vector`, `<=>`) so tests
    can verify real Postgres dialect compliance, AND executes full relational constraints +
    `pgvec_cosine_dist` so `PostgresDomainRepository` and `PostgresGrowthRepository` run live!
    """

    def __init__(self) -> None:
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(":memory:", check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._conn.execute("PRAGMA foreign_keys = ON;")
        self._conn.create_function("pgvec_cosine_dist", 2, pgvector_cosine_distance)
        self.recorded_queries: list[RecordedQuery] = []
        self.recorded_scripts: list[str] = []

    def close(self) -> None:
        with self._lock:
            self._conn.close()

    @property
    def executed_queries(self) -> list[str]:
        with self._lock:
            return [q.sql for q in self.recorded_queries]

    def execute_script(self, sql: str) -> None:
        with self._lock:
            self.recorded_scripts.append(sql)
            # Translate Postgres 0001_init_pgvector.sql DDL cleanly to SQLite-compatible DDL
            lines: list[str] = []
            for raw_line in sql.splitlines():
                stripped = raw_line.strip()
                if stripped.upper().startswith("CREATE EXTENSION"):
                    continue
                if "USING hnsw" in stripped or stripped.startswith("WITH (m ="):
                    continue
                lines.append(raw_line)
            cleaned = "\n".join(lines)
            # Remove trailing CREATE INDEX lines that lost their USING hnsw clause
            cleaned = re.sub(
                r"CREATE\s+INDEX\s+IF\s+NOT\s+EXISTS\s+idx_gdi_(?:semantic|regime)_vec_hnsw\s*;?",
                "",
                cleaned,
                flags=re.IGNORECASE,
            )
            # Strip Postgres ::type casts FIRST before rewriting type names!
            cleaned = re.sub(r"::[a-z0-9_()]+", "", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bTIMESTAMPTZ\b", "TEXT", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bJSONB\b", "TEXT", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bBOOLEAN\b", "INTEGER", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bBIGINT\b", "INTEGER", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bDATE\b", "TEXT", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bCHAR\(\d+\)", "TEXT", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bvector\(\d+\)", "TEXT", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bchar_length\(", "length(", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bDEFAULT\s+NOW\(\)", "DEFAULT ''", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bDEFAULT\s+FALSE\b", "DEFAULT 0", cleaned, flags=re.IGNORECASE)
            cleaned = re.sub(r"\bDEFAULT\s+TRUE\b", "DEFAULT 1", cleaned, flags=re.IGNORECASE)
            self._conn.executescript(cleaned)
            self._conn.commit()

    def execute(self, sql: str, params: Sequence[Any] = ()) -> None:
        with self._lock:
            self.recorded_queries.append(RecordedQuery(sql=sql, params=tuple(params)))
            q, bound = _translate_pg_to_sqlite(sql, params)
            self._conn.execute(q, bound)
            self._conn.commit()

    def fetchone(self, sql: str, params: Sequence[Any] = ()) -> dict[str, Any] | None:
        with self._lock:
            self.recorded_queries.append(RecordedQuery(sql=sql, params=tuple(params)))
            q, bound = _translate_pg_to_sqlite(sql, params)
            row = self._conn.execute(q, bound).fetchone()
            return dict(row) if row is not None else None

    def fetchall(self, sql: str, params: Sequence[Any] = ()) -> list[dict[str, Any]]:
        with self._lock:
            self.recorded_queries.append(RecordedQuery(sql=sql, params=tuple(params)))
            q, bound = _translate_pg_to_sqlite(sql, params)
            rows = self._conn.execute(q, bound).fetchall()
            return [dict(r) for r in rows]


def _decode_json_field(val: Any) -> Any:
    if isinstance(val, str):
        return json.loads(val)
    return val


# ---------------------------------------------------------------------------
# PostgresDomainRepository (100% Contract Parity with DomainRepository)
# ---------------------------------------------------------------------------


class PostgresDomainRepository:
    """PostgreSQL 16+ implementation of `DomainRepository` with zero domain coupling."""

    def __init__(
        self,
        driver: PostgresQueryDriver,
        blob_store: BlobStoreProtocol,
        *,
        run_migrations: bool = True,
    ) -> None:
        self._driver = driver
        self._blob_store = blob_store
        if run_migrations:
            self._init_schema()
        self._seed_canonical_species()
        self._seed_species_enrichments_from_fixture()

    @property
    def driver(self) -> PostgresQueryDriver:
        return self._driver

    def _init_schema(self) -> None:
        sql = POSTGRES_MIGRATION_0001_PATH.read_text(encoding="utf-8")
        self._driver.execute_script(sql)

    def _seed_canonical_species(self) -> None:
        now_iso = utc_now_iso()
        for sid, tpl in CANONICAL_SPECIES.items():
            ability_sum = sum(a.budget_audit.computed_cost_pts for a in tpl.abilities_primary)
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
            self._driver.execute(
                """
                INSERT INTO species_templates (
                    species_id, display_name, object_archetype_key,
                    semantic_tokens_json, topology_signature_json,
                    rig_archetype, chassis_form, taxonomic_order, dominant_material,
                    power_budget_pts, centroid_axes_json, template_json,
                    first_discoverer_player_id, discovered_utc, is_canonical,
                    discovery_count, created_utc
                ) VALUES (
                    $1, $2, $3,
                    '[]'::jsonb, '[]'::jsonb,
                    $4, $5, $6, $7,
                    $8, '{}'::jsonb, $9::jsonb,
                    'system_canonical', $10::timestamptz, TRUE,
                    1, $10::timestamptz
                )
                ON CONFLICT (species_id) DO NOTHING
                """,
                (
                    sid,
                    tpl.display_name,
                    sid.removeprefix("species_"),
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
        if not SPECIES_ENRICHMENTS_FIXTURE_PATH.is_file():
            return
        row = self._driver.fetchone("SELECT COUNT(*) AS cnt FROM species_enrichments;")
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
            if entry.get("species_id") not in CANONICAL_SPECIES:
                continue
            self.save_species_enrichment(SpeciesEnrichment.model_validate(entry), meta=None)

    def _upsert_asset(
        self,
        *,
        sha256: str,
        media_type: str,
        byte_size: int,
        rel_path: str,
        created_utc: str,
    ) -> None:
        self._driver.execute(
            """
            INSERT INTO assets (sha256, media_type, byte_size, rel_path, created_utc)
            VALUES ($1, $2, $3, $4, $5::timestamptz)
            ON CONFLICT (sha256) DO NOTHING
            """,
            (sha256, media_type, byte_size, rel_path, created_utc),
        )

    def is_player_h3_opt_in(self, player_id: str) -> bool:
        row = self._driver.fetchone(
            "SELECT opt_in_h3_location FROM players WHERE player_id = $1;",
            (player_id,),
        )
        return bool(row and bool(row["opt_in_h3_location"]))

    def ensure_player(self, player_id: str, *, opt_in_h3_location: bool = False) -> None:
        now_iso = utc_now_iso()
        self._driver.execute(
            """
            INSERT INTO players (player_id, created_utc, opt_in_h3_location)
            VALUES ($1, $2::timestamptz, $3::boolean)
            ON CONFLICT (player_id) DO NOTHING
            """,
            (player_id, now_iso, opt_in_h3_location),
        )

    def count_player_novel_scans_today(
        self, player_id: str, *, now: datetime | None = None
    ) -> int:
        day_str = utc_day_str(now)
        row = self._driver.fetchone(
            """
            SELECT COUNT(*) AS cnt
            FROM scans
            WHERE player_id = $1
              AND scan_day_utc = $2::date
              AND encounter_mode = 'NOVEL_HATCH'
            """,
            (player_id, day_str),
        )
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
        rows = self._driver.fetchall(
            """
            SELECT s.scan_id, s.pdq_hash_hex, c.specimen_id, c.encounter_count, c.blueprint_json
            FROM scans s
            JOIN creature_specimens c ON c.scan_id = s.scan_id
            WHERE s.player_id = $1
              AND s.created_utc >= $2::timestamptz
              AND s.safety_verdict = 'safe'
              AND s.encounter_mode = 'NOVEL_HATCH'
              AND s.aspect_bucket = $3
              AND s.dominant_lab_bucket = $4
              AND s.scale_band = $5
            ORDER BY s.created_utc DESC
            LIMIT 64
            """,
            (player_id, cutoff_iso, aspect_bucket, dominant_lab_bucket, scale_band),
        )
        best: tuple[int, dict[str, Any]] | None = None
        for row in rows:
            dist = pdq_hamming_distance(pdq_hash_hex, str(row["pdq_hash_hex"]).strip())
            if dist <= CACHE_MAX_PDQ_HAMMING:
                if best is None or dist < best[0]:
                    best = (dist, row)
        if best is None:
            return None
        dist, row = best
        bp_data = _decode_json_field(row["blueprint_json"])
        bp = CreatureBlueprint.model_validate(bp_data)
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
        rows = self._driver.fetchall(
            """
            SELECT s.scan_id, s.pdq_hash_hex, p.ir_json, p.ir_blob_sha256
            FROM scans s
            JOIN physical_ir_snapshots p ON p.scan_id = s.scan_id
            WHERE s.safety_verdict = 'safe'
              AND s.ip_risk_level != 'protected_character'
              AND s.aspect_bucket = $1
              AND s.dominant_lab_bucket = $2
              AND s.scale_band = $3
            ORDER BY s.created_utc DESC
            LIMIT 128
            """,
            (aspect_bucket, dominant_lab_bucket, scale_band),
        )
        best: tuple[int, dict[str, Any]] | None = None
        for row in rows:
            dist = pdq_hamming_distance(pdq_hash_hex, str(row["pdq_hash_hex"]).strip())
            if dist <= CACHE_MAX_PDQ_HAMMING:
                if best is None or dist < best[0]:
                    best = (dist, row)
        if best is None:
            return None
        dist, row = best
        ir = PhysicalIR.model_validate(_decode_json_field(row["ir_json"]))
        return CacheHitRecord(
            source_scan_id=row["scan_id"],
            hamming_distance=dist,
            ir=ir,
            ir_blob_sha256=str(row["ir_blob_sha256"]).strip(),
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
        self._driver.execute(
            """
            INSERT INTO scans (
                scan_id, player_id, created_utc, scan_day_utc,
                pdq_hash_hex, aspect_bucket, dominant_lab_bucket, scale_band,
                safety_verdict, ip_risk_level, origin_h3_cell,
                cache_hit, encounter_mode, provider_name, ir_blob_sha256
            ) VALUES (
                $1, $2, $3::timestamptz, $4::date,
                $5, $6, $7, $8,
                'safe', 'none', $9,
                TRUE, 'RE_ENCOUNTER', 'cache_re_encounter', NULL
            )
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
        self._driver.execute(
            """
            UPDATE creature_specimens
            SET encounter_count = encounter_count + 1,
                last_encounter_utc = $1::timestamptz
            WHERE specimen_id = $2
            """,
            (now_iso, specimen_id),
        )
        row = self._driver.fetchone(
            """
            SELECT specimen_id, scan_id, encounter_count, blueprint_json
            FROM creature_specimens
            WHERE specimen_id = $1
            """,
            (specimen_id,),
        )
        assert row is not None
        bp = CreatureBlueprint.model_validate(_decode_json_field(row["blueprint_json"]))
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
        ir_blob = self._blob_store.put_json(ir_dict, media_type="application/scanmon-ir+json")
        bp_blob = self._blob_store.put_json(
            bp_dict, media_type="application/scanmon-blueprint+json"
        )
        ir_json_str = json.dumps(ir_dict, sort_keys=True, separators=(",", ":"))
        bp_json_str = json.dumps(bp_dict, sort_keys=True, separators=(",", ":"))

        self.ensure_player(player_id)
        self._upsert_asset(
            sha256=ir_blob.sha256,
            media_type=ir_blob.media_type,
            byte_size=ir_blob.byte_size,
            rel_path=ir_blob.rel_path,
            created_utc=now_iso,
        )
        self._upsert_asset(
            sha256=bp_blob.sha256,
            media_type=bp_blob.media_type,
            byte_size=bp_blob.byte_size,
            rel_path=bp_blob.rel_path,
            created_utc=now_iso,
        )
        self._driver.execute(
            """
            INSERT INTO scans (
                scan_id, player_id, created_utc, scan_day_utc,
                pdq_hash_hex, aspect_bucket, dominant_lab_bucket, scale_band,
                safety_verdict, ip_risk_level, origin_h3_cell,
                cache_hit, encounter_mode, provider_name, ir_blob_sha256
            ) VALUES (
                $1, $2, $3::timestamptz, $4::date,
                $5, $6, $7, $8,
                $9, $10, $11,
                $12::boolean, 'NOVEL_HATCH', $13, $14
            )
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
                cache_hit,
                meta.provider_name,
                ir_blob.sha256,
            ),
        )
        self._driver.execute(
            """
            INSERT INTO physical_ir_snapshots (
                ir_id, scan_id, schema_version, created_utc, ir_blob_sha256, ir_json
            ) VALUES ($1, $2, $3, $4::timestamptz, $5, $6::jsonb)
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
        self._driver.execute(
            """
            INSERT INTO creature_specimens (
                specimen_id, player_id, scan_id, species_id, display_name,
                rig_archetype, chassis_form, taxonomic_order, dominant_material,
                discovery_rarity_tier, power_budget_pts, blueprint_blob_sha256,
                blueprint_json, encounter_count, created_utc, last_encounter_utc
            ) VALUES (
                $1, $2, $3, $4, $5,
                $6, $7, $8, $9,
                $10, $11, $12,
                $13::jsonb, 1, $14::timestamptz, $14::timestamptz
            )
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
            ),
        )
        self.record_cost_entry(meta=meta, scan_id=ir.scan_id, now=ts)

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
        self.ensure_player(player_id)
        self._driver.execute(
            """
            INSERT INTO scans (
                scan_id, player_id, created_utc, scan_day_utc,
                pdq_hash_hex, aspect_bucket, dominant_lab_bucket, scale_band,
                safety_verdict, ip_risk_level, origin_h3_cell,
                cache_hit, encounter_mode, provider_name, ir_blob_sha256
            ) VALUES (
                $1, $2, $3::timestamptz, $4::date,
                $5, $6, $7, $8,
                $9, $10, NULL,
                FALSE, 'REJECTED', $11, NULL
            )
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
        self.record_cost_entry(meta=meta, scan_id=ir.scan_id, now=ts)

    def species_id_for_scan(self, scan_id: str) -> str | None:
        """The species the creature made from this scan belongs to, if one was made."""
        row = self._driver.fetchone(
            "SELECT species_id FROM creature_specimens WHERE scan_id = $1 LIMIT 1;",
            (scan_id,),
        )
        return None if row is None else str(row["species_id"])

    def get_specimen_blueprint(self, specimen_id: str) -> CreatureBlueprint | None:
        row = self._driver.fetchone(
            "SELECT blueprint_json FROM creature_specimens WHERE specimen_id = $1;",
            (specimen_id,),
        )
        if row is None:
            return None
        return CreatureBlueprint.model_validate(_decode_json_field(row["blueprint_json"]))

    def save_species_enrichment(
        self,
        enrichment: SpeciesEnrichment,
        *,
        meta: ProviderMeta | None = None,
        now: datetime | None = None,
    ) -> StoredBlob:
        ts = now or utc_now()
        now_iso = utc_now_iso(ts)
        enr_dict = enrichment.model_dump(mode="json")
        blob = self._blob_store.put_json(enr_dict, media_type="application/json")
        enr_json_str = json.dumps(enr_dict, sort_keys=True, separators=(",", ":"))
        self._upsert_asset(
            sha256=blob.sha256,
            media_type=blob.media_type,
            byte_size=blob.byte_size,
            rel_path=blob.rel_path,
            created_utc=now_iso,
        )
        self._driver.execute(
            """
            INSERT INTO species_enrichments (
                species_id, model_id, prompt_version, enrichment_blob_sha256,
                enrichment_json, created_utc, updated_utc
            ) VALUES ($1, $2, $3, $4, $5::jsonb, $6::timestamptz, $6::timestamptz)
            ON CONFLICT (species_id) DO UPDATE SET
                model_id = EXCLUDED.model_id,
                prompt_version = EXCLUDED.prompt_version,
                enrichment_blob_sha256 = EXCLUDED.enrichment_blob_sha256,
                enrichment_json = EXCLUDED.enrichment_json,
                updated_utc = EXCLUDED.updated_utc
            """,
            (
                enrichment.species_id,
                enrichment.model_id,
                enrichment.prompt_version,
                blob.sha256,
                enr_json_str,
                now_iso,
            ),
        )
        if meta is not None and meta.cost_micro_usd > 0:
            self.record_cost_entry(meta=meta, scan_id=None, now=ts)
        return blob

    def get_species_enrichment(self, species_id: str) -> SpeciesEnrichment | None:
        row = self._driver.fetchone(
            "SELECT enrichment_json FROM species_enrichments WHERE species_id = $1;",
            (species_id,),
        )
        if row is None:
            return None
        return SpeciesEnrichment.model_validate(_decode_json_field(row["enrichment_json"]))

    def list_species_enrichments(self) -> dict[str, SpeciesEnrichment]:
        rows = self._driver.fetchall(
            "SELECT species_id, enrichment_json FROM species_enrichments ORDER BY species_id;"
        )
        return {
            row["species_id"]: SpeciesEnrichment.model_validate(
                _decode_json_field(row["enrichment_json"])
            )
            for row in rows
        }

    def record_cost_entry(
        self,
        *,
        meta: ProviderMeta,
        scan_id: str | None = None,
        now: datetime | None = None,
    ) -> None:
        ts = now or utc_now()
        self._driver.execute(
            """
            INSERT INTO cost_ledger (
                entry_id, scan_id, day_utc, created_utc, provider_name, model_id,
                is_mock, input_tokens, output_tokens, cache_read_tokens,
                cache_creation_tokens, cost_micro_usd
            ) VALUES (
                $1, $2, $3::date, $4::timestamptz, $5, $6,
                $7::boolean, $8, $9, $10, $11, $12
            )
            """,
            (
                generate_uuidv7(),
                scan_id,
                utc_day_str(ts),
                utc_now_iso(ts),
                meta.provider_name,
                meta.model_id,
                meta.is_mock,
                meta.input_tokens,
                meta.output_tokens,
                meta.cache_read_tokens,
                meta.cache_creation_tokens,
                meta.cost_micro_usd,
            ),
        )

    def get_daily_spend_micro_usd(self, *, now: datetime | None = None) -> int:
        day_str = utc_day_str(now)
        row = self._driver.fetchone(
            "SELECT COALESCE(SUM(cost_micro_usd), 0) AS total FROM cost_ledger WHERE day_utc = $1::date;",
            (day_str,),
        )
        return int(row["total"]) if row else 0

    def get_cost_metrics(
        self, *, daily_budget_micro_usd: int, now: datetime | None = None
    ) -> dict[str, Any]:
        day_str = utc_day_str(now)
        today_row = self._driver.fetchone(
            """
            SELECT
                COUNT(*) AS calls,
                COALESCE(SUM(input_tokens), 0) AS input_tokens,
                COALESCE(SUM(output_tokens), 0) AS output_tokens,
                COALESCE(SUM(cache_read_tokens), 0) AS cache_read_tokens,
                COALESCE(SUM(cache_creation_tokens), 0) AS cache_creation_tokens,
                COALESCE(SUM(cost_micro_usd), 0) AS cost_micro_usd
            FROM cost_ledger
            WHERE day_utc = $1::date
            """,
            (day_str,),
        )
        by_provider = self._driver.fetchall(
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
        )
        scan_stats = self._driver.fetchone(
            """
            SELECT
                COUNT(*) AS total_scans,
                COALESCE(SUM(CASE WHEN encounter_mode = 'NOVEL_HATCH' THEN 1 ELSE 0 END), 0) AS novel_hatches,
                COALESCE(SUM(CASE WHEN encounter_mode = 'RE_ENCOUNTER' THEN 1 ELSE 0 END), 0) AS re_encounters,
                COALESCE(SUM(CASE WHEN cache_hit THEN 1 ELSE 0 END), 0) AS cache_hits
            FROM scans
            """
        )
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


# ---------------------------------------------------------------------------
# PostgresGrowthRepository
# ---------------------------------------------------------------------------


class PostgresGrowthRepository:
    """PostgreSQL + pgvector implementation of `GrowthRepositoryProtocol`."""

    def __init__(
        self,
        driver: PostgresQueryDriver,
        *,
        run_migrations: bool = True,
        auto_seed: bool = True,
    ) -> None:
        self._driver = driver
        if run_migrations:
            self._init_schema()
        if auto_seed:
            self._seed_canonical_species()

    @property
    def driver(self) -> PostgresQueryDriver:
        return self._driver

    def _init_schema(self) -> None:
        sql = POSTGRES_MIGRATION_0001_PATH.read_text(encoding="utf-8")
        self._driver.execute_script(sql)

    def _seed_canonical_species(self) -> None:
        from scanmon_gateway.domain.species_growth import build_canonical_seed_bundles

        now_iso = utc_now_iso()
        bundles = build_canonical_seed_bundles(discovered_utc=now_iso)
        for bundle in bundles:
            tpl = bundle.template
            self.save_species_and_index(
                template_dict=tpl.model_dump(mode="json"),
                semantic_vector=bundle.semantic_vector,
                encounter_kind="CANONICAL_SEED",
                shells=[],
            )

    @staticmethod
    def _row_to_template(row: dict[str, Any]) -> SpeciesTemplateRecord:
        torso = row["shell_torso_sha256"]
        crest = row["shell_crest_sha256"]
        return SpeciesTemplateRecord(
            species_id=row["species_id"],
            object_archetype_key=row["object_archetype_key"],
            semantic_tokens=_decode_json_field(row["semantic_tokens_json"]),
            topology_signature=_decode_json_field(row["topology_signature_json"]),
            dominant_material=row["dominant_material"],
            rig_archetype=row["rig_archetype"],
            chassis_form=row["chassis_form"],
            centroid_axes=_decode_json_field(row["centroid_axes_json"]),
            template_dict=_decode_json_field(row["template_json"]),
            shell_torso_sha256=torso.strip() if isinstance(torso, str) else None,
            shell_crest_sha256=crest.strip() if isinstance(crest, str) else None,
            first_discoverer_player_id=row["first_discoverer_player_id"],
            discovered_utc=str(row["discovered_utc"]),
            is_canonical=bool(row["is_canonical"]),
            discovery_count=int(row["discovery_count"]),
            parent_species_id=row["parent_species_id"],
        )

    @staticmethod
    def _row_to_gdi(row: dict[str, Any]) -> GlobalDiscoveryRecord:
        return GlobalDiscoveryRecord(
            dual_key=row["dual_key"],
            object_archetype_key=row["object_archetype_key"],
            dominant_material=row["dominant_material"],
            semantic_vector=_decode_json_field(row["semantic_vector_json"]),
            physical_regime=_decode_json_field(row["physical_regime_json"]),
            topology_tags=_decode_json_field(row["topology_tags_json"]),
            species_id=row["species_id"],
            encounter_kind=row["encounter_kind"],
            pioneer_player_id=row["pioneer_player_id"],
            total_sightings=int(row["total_sightings"]),
            created_utc=str(row["created_utc"]),
            last_sighted_utc=str(row["last_sighted_utc"]),
        )

    def get_species_template(self, species_id: str) -> SpeciesTemplateRecord | None:
        row = self._driver.fetchone(
            "SELECT * FROM species_templates WHERE species_id = $1;",
            (species_id,),
        )
        return self._row_to_template(row) if row is not None else None

    def list_all_species_templates(self) -> list[SpeciesTemplateRecord]:
        rows = self._driver.fetchall(
            "SELECT * FROM species_templates ORDER BY is_canonical DESC, discovered_utc ASC, species_id ASC;"
        )
        return [self._row_to_template(r) for r in rows]

    def list_global_discovery_index(self) -> list[GlobalDiscoveryRecord]:
        rows = self._driver.fetchall(
            "SELECT * FROM global_discovery_index ORDER BY created_utc ASC, dual_key ASC;"
        )
        return [self._row_to_gdi(r) for r in rows]

    def get_gdi_by_dual_key(self, dual_key: str) -> GlobalDiscoveryRecord | None:
        row = self._driver.fetchone(
            "SELECT * FROM global_discovery_index WHERE dual_key = $1;",
            (dual_key,),
        )
        return self._row_to_gdi(row) if row is not None else None

    def query_nearest_semantic_matches(
        self,
        *,
        semantic_vector: dict[str, float],
        limit: int = 8,
    ) -> list[tuple[float, GlobalDiscoveryRecord]]:
        """Native pgvector HNSW cosine similarity query: `1 - (semantic_embedding <=> $1::vector)`."""
        vec_lit = format_pgvector_literal(project_sparse_to_pgvector(semantic_vector))
        rows = self._driver.fetchall(
            """
            SELECT *,
                   1.0 - (semantic_embedding <=> $1::vector) AS cosine_similarity
            FROM global_discovery_index
            ORDER BY semantic_embedding <=> $1::vector ASC
            LIMIT $2
            """,
            (vec_lit, max(1, min(64, int(limit)))),
        )
        return [
            (round(float(r["cosine_similarity"]), 6), self._row_to_gdi(r))
            for r in rows
        ]

    def list_synthesized_shells(
        self, species_id: str | None = None
    ) -> list[SynthesizedShellRecord]:
        if species_id is not None:
            rows = self._driver.fetchall(
                "SELECT * FROM synthesized_shells WHERE species_id = $1 ORDER BY socket_slot ASC;",
                (species_id,),
            )
        else:
            rows = self._driver.fetchall(
                "SELECT * FROM synthesized_shells ORDER BY created_utc ASC, shell_sha256 ASC;"
            )
        return [
            SynthesizedShellRecord(
                shell_sha256=str(r["shell_sha256"]).strip(),
                species_id=r["species_id"],
                socket_slot=r["socket_slot"],
                file_relpath=r["file_relpath"],
                tri_count=int(r["tri_count"]),
                qa_passed=bool(r["qa_passed"]),
                created_utc=str(r["created_utc"]),
            )
            for r in rows
        ]

    def get_synthesized_shell(self, shell_sha256: str) -> SynthesizedShellRecord | None:
        row = self._driver.fetchone(
            "SELECT * FROM synthesized_shells WHERE shell_sha256 = $1;",
            (shell_sha256,),
        )
        if row is None:
            return None
        return SynthesizedShellRecord(
            shell_sha256=str(row["shell_sha256"]).strip(),
            species_id=row["species_id"],
            socket_slot=row["socket_slot"],
            file_relpath=row["file_relpath"],
            tri_count=int(row["tri_count"]),
            qa_passed=bool(row["qa_passed"]),
            created_utc=str(row["created_utc"]),
        )

    def update_species_shells(
        self,
        *,
        species_id: str,
        torso_shell_id: str,
        torso_shell_sha256: str,
        torso_shell_relpath: str,
        torso_tri_count: int,
        crest_shell_id: str,
        crest_shell_sha256: str,
        crest_shell_relpath: str,
        crest_tri_count: int,
        qa_passed: bool = True,
    ) -> SpeciesTemplateRecord | None:
        now_iso = utc_now_iso()
        row = self._driver.fetchone(
            "SELECT template_json FROM species_templates WHERE species_id = $1;",
            (species_id,),
        )
        if row is None:
            return None
        tpl_data = _decode_json_field(row["template_json"])
        tpl_data["modular_parts"] = dict(tpl_data.get("modular_parts") or {})
        tpl_data["modular_parts"]["back_shell"] = torso_shell_id
        tpl_data["modular_parts"]["head_crest"] = crest_shell_id
        tpl_data["shell_assets"] = {
            "torso_shell_id": torso_shell_id,
            "torso_shell_sha256": torso_shell_sha256,
            "torso_shell_relpath": torso_shell_relpath,
            "crest_shell_id": crest_shell_id,
            "crest_shell_sha256": crest_shell_sha256,
            "crest_shell_relpath": crest_shell_relpath,
            "qa_passed": bool(qa_passed),
        }
        tpl_json = json.dumps(tpl_data, sort_keys=True, separators=(",", ":"))
        self._driver.execute(
            """
            UPDATE species_templates
            SET template_json = $1::jsonb,
                shell_torso_sha256 = $2,
                shell_crest_sha256 = $3
            WHERE species_id = $4
            """,
            (tpl_json, torso_shell_sha256, crest_shell_sha256, species_id),
        )
        for sha, slot, rel, tris in (
            (torso_shell_sha256, "torso", torso_shell_relpath, torso_tri_count),
            (crest_shell_sha256, "crest", crest_shell_relpath, crest_tri_count),
        ):
            self._driver.execute(
                """
                INSERT INTO synthesized_shells (
                    shell_sha256, species_id, socket_slot, file_relpath,
                    tri_count, qa_passed, created_utc
                ) VALUES ($1, $2, $3, $4, $5, $6::boolean, $7::timestamptz)
                ON CONFLICT (shell_sha256) DO UPDATE SET
                    file_relpath = EXCLUDED.file_relpath,
                    tri_count = EXCLUDED.tri_count,
                    qa_passed = EXCLUDED.qa_passed
                """,
                (sha, species_id, slot, rel, int(tris), bool(qa_passed), now_iso),
            )
        return self.get_species_template(species_id)

    def save_species_and_index(
        self,
        *,
        template_dict: dict[str, Any],
        semantic_vector: dict[str, float],
        encounter_kind: str,
        shells: list[dict[str, Any]] | None = None,
    ) -> None:
        species_id = str(template_dict["species_id"])
        archetype_key = str(template_dict["object_archetype_key"])
        dom_mat = str(template_dict["dominant_material"])
        prov = template_dict["provenance"]
        shell_assets = template_dict["shell_assets"]

        ability_sum = sum(
            int(a["budget_audit"]["computed_cost_pts"])
            for a in template_dict["abilities_primary"]
        )
        tpl_json = json.dumps(template_dict, sort_keys=True, separators=(",", ":"))
        sem_tokens_json = json.dumps(template_dict["semantic_tokens"], separators=(",", ":"))
        topo_json = json.dumps(template_dict["topology_signature"], separators=(",", ":"))
        axes_json = json.dumps(template_dict["centroid_axes"], sort_keys=True, separators=(",", ":"))
        sem_vec_json = json.dumps(semantic_vector, sort_keys=True, separators=(",", ":"))
        sem_pgvec = format_pgvector_literal(project_sparse_to_pgvector(semantic_vector))
        reg_pgvec = format_pgvector_literal(axes_to_pgvector(template_dict["centroid_axes"]))
        dual_key = make_dual_key(archetype_key, dom_mat)
        now_iso = str(prov.get("discovered_utc") or utc_now_iso())

        self._driver.execute(
            """
            INSERT INTO species_templates (
                species_id, display_name, object_archetype_key,
                semantic_tokens_json, topology_signature_json,
                rig_archetype, chassis_form, taxonomic_order, dominant_material,
                power_budget_pts, centroid_axes_json, template_json,
                shell_torso_sha256, shell_crest_sha256,
                first_discoverer_player_id, discovered_utc, is_canonical,
                discovery_count, parent_species_id, created_utc
            ) VALUES (
                $1, $2, $3,
                $4::jsonb, $5::jsonb,
                $6, $7, $8, $9,
                $10, $11::jsonb, $12::jsonb,
                $13, $14,
                $15, $16::timestamptz, $17::boolean,
                $18, $19, $16::timestamptz
            )
            ON CONFLICT (species_id) DO UPDATE SET
                object_archetype_key = EXCLUDED.object_archetype_key,
                semantic_tokens_json = EXCLUDED.semantic_tokens_json,
                topology_signature_json = EXCLUDED.topology_signature_json,
                centroid_axes_json = EXCLUDED.centroid_axes_json,
                template_json = EXCLUDED.template_json,
                shell_torso_sha256 = EXCLUDED.shell_torso_sha256,
                shell_crest_sha256 = EXCLUDED.shell_crest_sha256,
                discovery_count = EXCLUDED.discovery_count
            """,
            (
                species_id,
                template_dict["display_name"],
                archetype_key,
                sem_tokens_json,
                topo_json,
                template_dict["rig_archetype"],
                template_dict["chassis_form"],
                template_dict["taxonomic_order"],
                dom_mat,
                500 + ability_sum,
                axes_json,
                tpl_json,
                shell_assets.get("torso_shell_sha256"),
                shell_assets.get("crest_shell_sha256"),
                prov["first_discoverer_player_id"],
                now_iso,
                bool(prov.get("is_canonical", False)),
                int(prov.get("discovery_count", 1)),
                prov.get("parent_species_id"),
            ),
        )
        self._driver.execute(
            """
            INSERT INTO global_discovery_index (
                dual_key, object_archetype_key, dominant_material,
                semantic_vector_json, semantic_embedding,
                physical_regime_json, physical_regime_vec,
                topology_tags_json, species_id, encounter_kind,
                pioneer_player_id, total_sightings, created_utc, last_sighted_utc
            ) VALUES (
                $1, $2, $3,
                $4::jsonb, $5::vector,
                $6::jsonb, $7::vector,
                $8::jsonb, $9, $10,
                $11, 1, $12::timestamptz, $12::timestamptz
            )
            ON CONFLICT (dual_key) DO UPDATE SET
                total_sightings = global_discovery_index.total_sightings + 1,
                last_sighted_utc = EXCLUDED.last_sighted_utc
            """,
            (
                dual_key,
                archetype_key,
                dom_mat,
                sem_vec_json,
                sem_pgvec,
                axes_json,
                reg_pgvec,
                topo_json,
                species_id,
                encounter_kind,
                prov["first_discoverer_player_id"],
                now_iso,
            ),
        )
        for sh in shells or []:
            self._driver.execute(
                """
                INSERT INTO synthesized_shells (
                    shell_sha256, species_id, socket_slot, file_relpath,
                    tri_count, qa_passed, created_utc
                ) VALUES ($1, $2, $3, $4, $5, $6::boolean, $7::timestamptz)
                ON CONFLICT (shell_sha256) DO NOTHING
                """,
                (
                    sh["shell_sha256"],
                    species_id,
                    sh["socket_slot"],
                    sh["file_relpath"],
                    int(sh["tri_count"]),
                    bool(sh.get("qa_passed", False)),
                    now_iso,
                ),
            )

    def increment_species_sighting(
        self,
        *,
        species_id: str,
        dual_key: str,
    ) -> tuple[int, int]:
        now_iso = utc_now_iso()
        self._driver.execute(
            "UPDATE species_templates SET discovery_count = discovery_count + 1 WHERE species_id = $1;",
            (species_id,),
        )
        tpl_row = self._driver.fetchone(
            "SELECT discovery_count, template_json FROM species_templates WHERE species_id = $1;",
            (species_id,),
        )
        new_disc_count = int(tpl_row["discovery_count"]) if tpl_row else 1
        if tpl_row is not None:
            tpl_data = _decode_json_field(tpl_row["template_json"])
            if isinstance(tpl_data, dict) and isinstance(tpl_data.get("provenance"), dict):
                tpl_data["provenance"]["discovery_count"] = new_disc_count
                self._driver.execute(
                    "UPDATE species_templates SET template_json = $1::jsonb WHERE species_id = $2;",
                    (json.dumps(tpl_data, sort_keys=True, separators=(",", ":")), species_id),
                )

        self._driver.execute(
            """
            UPDATE global_discovery_index
            SET total_sightings = total_sightings + 1,
                last_sighted_utc = $1::timestamptz
            WHERE dual_key = $2
            """,
            (now_iso, dual_key),
        )
        gdi_row = self._driver.fetchone(
            "SELECT total_sightings FROM global_discovery_index WHERE dual_key = $1;",
            (dual_key,),
        )
        new_sightings = int(gdi_row["total_sightings"]) if gdi_row else 1
        return new_disc_count, new_sightings
