"""SQLite WAL Dual-Space Global Species Registry & Content-Addressed Shell Store.

Implements the three compounding persistence tables:
  1. `species_templates` - Canonical + Material Variant + Opus-Genesis species catalog
  2. `global_discovery_index` - Dual-Space (`object_archetype_key::dominant_material`) index
                                storing Space A semantic vectors + Space B physical regimes
  3. `synthesized_shells` - Content-addressed SHA-256 rigid Object-DNA Shell ledger

Auto-seeds all 6 canonical launch species (`species_kilnmug`, `species_voltcoil`,
`species_lumenfacet`, `species_chimebell`, `species_plushdamper`, `species_stonebulwark`)
with their exact `object_archetype_key`s (`coffee_mug`, `tension_spring`, `glass_prism`,
`hand_bell`, `plush_cushion`, `stone_block`).
"""

from __future__ import annotations

import json
import sqlite3
from contextlib import closing, contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterator

from scanmon_gateway.storage.uuidv7 import utc_now_iso

GROWTH_DDL_SQL = """
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS species_templates (
    species_id TEXT PRIMARY KEY,
    object_archetype_key TEXT NOT NULL,
    semantic_tokens_json TEXT NOT NULL,
    topology_signature_json TEXT NOT NULL,
    dominant_material TEXT NOT NULL CHECK (
        dominant_material IN (
            'ceramic_mineral',
            'metal_alloy',
            'glass_crystalline',
            'polymer_plastic',
            'elastomer_rubber',
            'organic_fibrous',
            'composite_hybrid'
        )
    ),
    rig_archetype TEXT NOT NULL CHECK (
        rig_archetype IN (
            'biped_hopper',
            'quadruped',
            'avian_winged',
            'serpentine',
            'arachnid_multi',
            'floating_construct'
        )
    ),
    chassis_form TEXT NOT NULL CHECK (
        chassis_form IN (
            'VESSEL',
            'COIL',
            'PRISM',
            'RESONATOR',
            'VANE',
            'ARTICULON',
            'BULWARK',
            'DAMPER'
        )
    ),
    centroid_axes_json TEXT NOT NULL,
    template_json TEXT NOT NULL,
    shell_torso_sha256 TEXT,
    shell_crest_sha256 TEXT,
    first_discoverer_player_id TEXT NOT NULL,
    discovered_utc TEXT NOT NULL,
    is_canonical INTEGER NOT NULL DEFAULT 0 CHECK (is_canonical IN (0, 1)),
    discovery_count INTEGER NOT NULL DEFAULT 1 CHECK (discovery_count >= 0),
    parent_species_id TEXT REFERENCES species_templates(species_id) ON DELETE SET NULL
) STRICT;

CREATE TABLE IF NOT EXISTS global_discovery_index (
    dual_key TEXT PRIMARY KEY,
    object_archetype_key TEXT NOT NULL,
    dominant_material TEXT NOT NULL,
    semantic_vector_json TEXT NOT NULL,
    physical_regime_json TEXT NOT NULL,
    topology_tags_json TEXT NOT NULL,
    species_id TEXT NOT NULL REFERENCES species_templates(species_id) ON DELETE CASCADE,
    encounter_kind TEXT NOT NULL CHECK (
        encounter_kind IN (
            'CANONICAL_SEED',
            'CORE_SPECIES_MATCH',
            'MATERIAL_FORM_VARIANT',
            'FIRST_DISCOVERY_GENESIS'
        )
    ),
    pioneer_player_id TEXT NOT NULL,
    total_sightings INTEGER NOT NULL DEFAULT 1 CHECK (total_sightings >= 1),
    created_utc TEXT NOT NULL,
    last_sighted_utc TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS synthesized_shells (
    shell_sha256 TEXT PRIMARY KEY CHECK (length(shell_sha256) = 64),
    species_id TEXT NOT NULL REFERENCES species_templates(species_id) ON DELETE CASCADE,
    socket_slot TEXT NOT NULL CHECK (socket_slot IN ('torso', 'crest')),
    file_relpath TEXT NOT NULL,
    tri_count INTEGER NOT NULL CHECK (tri_count > 0),
    qa_passed INTEGER NOT NULL CHECK (qa_passed IN (0, 1)),
    created_utc TEXT NOT NULL
) STRICT;

CREATE INDEX IF NOT EXISTS idx_species_templates_archetype
    ON species_templates(object_archetype_key, dominant_material);

CREATE INDEX IF NOT EXISTS idx_gdi_archetype
    ON global_discovery_index(object_archetype_key);

CREATE INDEX IF NOT EXISTS idx_gdi_species
    ON global_discovery_index(species_id);

CREATE INDEX IF NOT EXISTS idx_shells_species
    ON synthesized_shells(species_id, socket_slot);
"""

# Column upgrade table if GrowthRepository opens a legacy 0001_init.sql database
_LEGACY_SPECIES_UPGRADE_COLUMNS: tuple[tuple[str, str], ...] = (
    ("object_archetype_key", "TEXT NOT NULL DEFAULT ''"),
    ("semantic_tokens_json", "TEXT NOT NULL DEFAULT '[]'"),
    ("topology_signature_json", "TEXT NOT NULL DEFAULT '[]'"),
    ("centroid_axes_json", "TEXT NOT NULL DEFAULT '{}'"),
    ("shell_torso_sha256", "TEXT"),
    ("shell_crest_sha256", "TEXT"),
    ("first_discoverer_player_id", "TEXT NOT NULL DEFAULT 'system_canonical'"),
    ("discovered_utc", "TEXT NOT NULL DEFAULT '2026-12-08T00:00:00.000Z'"),
    ("is_canonical", "INTEGER NOT NULL DEFAULT 0"),
    ("discovery_count", "INTEGER NOT NULL DEFAULT 1"),
    ("parent_species_id", "TEXT"),
)


@dataclass(frozen=True, slots=True)
class SpeciesTemplateRecord:
    species_id: str
    object_archetype_key: str
    semantic_tokens: list[str]
    topology_signature: list[str]
    dominant_material: str
    rig_archetype: str
    chassis_form: str
    centroid_axes: dict[str, float]
    template_dict: dict[str, Any]
    shell_torso_sha256: str | None
    shell_crest_sha256: str | None
    first_discoverer_player_id: str
    discovered_utc: str
    is_canonical: bool
    discovery_count: int
    parent_species_id: str | None


@dataclass(frozen=True, slots=True)
class GlobalDiscoveryRecord:
    dual_key: str
    object_archetype_key: str
    dominant_material: str
    semantic_vector: dict[str, float]
    physical_regime: dict[str, float]
    topology_tags: list[str]
    species_id: str
    encounter_kind: str
    pioneer_player_id: str
    total_sightings: int
    created_utc: str
    last_sighted_utc: str


@dataclass(frozen=True, slots=True)
class SynthesizedShellRecord:
    shell_sha256: str
    species_id: str
    socket_slot: str
    file_relpath: str
    tri_count: int
    qa_passed: bool
    created_utc: str


def make_dual_key(object_archetype_key: str, dominant_material: str) -> str:
    return f"{object_archetype_key}::{dominant_material}"


class GrowthRepository:
    """SQLite WAL repository powering the Compounding Species Compounding Species Growth Engine."""

    def __init__(self, db_path: Path, *, auto_seed: bool = True) -> None:
        self._db_path = db_path.resolve()
        self._db_path.parent.mkdir(parents=True, exist_ok=True)
        self._init_schema()
        if auto_seed:
            self._seed_canonical_species()

    @property
    def db_path(self) -> Path:
        return self._db_path

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(self._db_path, timeout=15.0)
        with closing(conn):
            conn.row_factory = sqlite3.Row
            conn.execute("PRAGMA journal_mode = WAL;")
            conn.execute("PRAGMA foreign_keys = ON;")
            conn.execute("PRAGMA busy_timeout = 5000;")
            with conn:
                yield conn

    def _init_schema(self) -> None:
        with self._connect() as conn:
            # Check if a legacy 0001_init.sql species_templates table already exists
            existing_cols = {
                row["name"]
                for row in conn.execute("PRAGMA table_info(species_templates);").fetchall()
            }
            if existing_cols and "object_archetype_key" not in existing_cols:
                for col_name, col_def in _LEGACY_SPECIES_UPGRADE_COLUMNS:
                    if col_name not in existing_cols:
                        conn.execute(
                            f"ALTER TABLE species_templates ADD COLUMN {col_name} {col_def};"
                        )
            conn.executescript(GROWTH_DDL_SQL)

    def _seed_canonical_species(self) -> None:
        from scanmon_gateway.domain.species_growth import (
            build_canonical_seed_bundles,
        )

        now_iso = utc_now_iso()
        bundles = build_canonical_seed_bundles(discovered_utc=now_iso)
        with self._connect() as conn:
            existing_cols = {
                row["name"]
                for row in conn.execute("PRAGMA table_info(species_templates);").fetchall()
            }
            has_legacy_cols = "display_name" in existing_cols and "power_budget_pts" in existing_cols

            for bundle in bundles:
                tpl = bundle.template
                tpl_json = json.dumps(tpl.model_dump(mode="json"), sort_keys=True, separators=(",", ":"))
                sem_tokens_json = json.dumps(tpl.semantic_tokens, separators=(",", ":"))
                topo_json = json.dumps(tpl.topology_signature, separators=(",", ":"))
                axes_json = json.dumps(tpl.centroid_axes, sort_keys=True, separators=(",", ":"))

                row = conn.execute(
                    "SELECT species_id, object_archetype_key FROM species_templates WHERE species_id = ?;",
                    (tpl.species_id,),
                ).fetchone()
                if row is None:
                    if has_legacy_cols:
                        ability_sum = sum(
                            a.budget_audit.computed_cost_pts for a in tpl.abilities_primary
                        )
                        conn.execute(
                            """
                            INSERT INTO species_templates (
                                species_id, display_name, rig_archetype, chassis_form,
                                taxonomic_order, dominant_material, power_budget_pts,
                                template_json, created_utc,
                                object_archetype_key, semantic_tokens_json, topology_signature_json,
                                centroid_axes_json, shell_torso_sha256, shell_crest_sha256,
                                first_discoverer_player_id, discovered_utc, is_canonical,
                                discovery_count, parent_species_id
                            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, ?, ?, 1, 1, NULL)
                            """,
                            (
                                tpl.species_id,
                                tpl.display_name,
                                tpl.rig_archetype,
                                tpl.chassis_form,
                                tpl.taxonomic_order,
                                tpl.dominant_material,
                                500 + ability_sum,
                                tpl_json,
                                now_iso,
                                tpl.object_archetype_key,
                                sem_tokens_json,
                                topo_json,
                                axes_json,
                                tpl.provenance.first_discoverer_player_id,
                                tpl.provenance.discovered_utc,
                            ),
                        )
                    else:
                        conn.execute(
                            """
                            INSERT INTO species_templates (
                                species_id, object_archetype_key, semantic_tokens_json,
                                topology_signature_json, dominant_material, rig_archetype,
                                chassis_form, centroid_axes_json, template_json,
                                shell_torso_sha256, shell_crest_sha256,
                                first_discoverer_player_id, discovered_utc, is_canonical,
                                discovery_count, parent_species_id
                            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, ?, ?, 1, 1, NULL)
                            """,
                            (
                                tpl.species_id,
                                tpl.object_archetype_key,
                                sem_tokens_json,
                                topo_json,
                                tpl.dominant_material,
                                tpl.rig_archetype,
                                tpl.chassis_form,
                                axes_json,
                                tpl_json,
                                tpl.provenance.first_discoverer_player_id,
                                tpl.provenance.discovered_utc,
                            ),
                        )
                elif not row["object_archetype_key"]:
                    # Upgrade legacy canonical row with rich Compounding Species template metadata
                    conn.execute(
                        """
                        UPDATE species_templates
                        SET object_archetype_key = ?,
                            semantic_tokens_json = ?,
                            topology_signature_json = ?,
                            centroid_axes_json = ?,
                            template_json = ?,
                            first_discoverer_player_id = ?,
                            discovered_utc = ?,
                            is_canonical = 1
                        WHERE species_id = ?
                        """,
                        (
                            tpl.object_archetype_key,
                            sem_tokens_json,
                            topo_json,
                            axes_json,
                            tpl_json,
                            tpl.provenance.first_discoverer_player_id,
                            tpl.provenance.discovered_utc,
                            tpl.species_id,
                        ),
                    )

                dual_key = make_dual_key(tpl.object_archetype_key, tpl.dominant_material)
                conn.execute(
                    """
                    INSERT INTO global_discovery_index (
                        dual_key, object_archetype_key, dominant_material,
                        semantic_vector_json, physical_regime_json, topology_tags_json,
                        species_id, encounter_kind, pioneer_player_id,
                        total_sightings, created_utc, last_sighted_utc
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, 'CANONICAL_SEED', ?, 1, ?, ?)
                    ON CONFLICT(dual_key) DO NOTHING
                    """,
                    (
                        dual_key,
                        tpl.object_archetype_key,
                        tpl.dominant_material,
                        json.dumps(bundle.semantic_vector, sort_keys=True, separators=(",", ":")),
                        axes_json,
                        topo_json,
                        tpl.species_id,
                        tpl.provenance.first_discoverer_player_id,
                        tpl.provenance.discovered_utc,
                        tpl.provenance.discovered_utc,
                    ),
                )

    def _row_to_template_record(self, row: sqlite3.Row) -> SpeciesTemplateRecord:
        return SpeciesTemplateRecord(
            species_id=row["species_id"],
            object_archetype_key=row["object_archetype_key"],
            semantic_tokens=json.loads(row["semantic_tokens_json"]),
            topology_signature=json.loads(row["topology_signature_json"]),
            dominant_material=row["dominant_material"],
            rig_archetype=row["rig_archetype"],
            chassis_form=row["chassis_form"],
            centroid_axes=json.loads(row["centroid_axes_json"]),
            template_dict=json.loads(row["template_json"]),
            shell_torso_sha256=row["shell_torso_sha256"],
            shell_crest_sha256=row["shell_crest_sha256"],
            first_discoverer_player_id=row["first_discoverer_player_id"],
            discovered_utc=row["discovered_utc"],
            is_canonical=bool(row["is_canonical"]),
            discovery_count=int(row["discovery_count"]),
            parent_species_id=row["parent_species_id"],
        )

    def _row_to_gdi_record(self, row: sqlite3.Row) -> GlobalDiscoveryRecord:
        return GlobalDiscoveryRecord(
            dual_key=row["dual_key"],
            object_archetype_key=row["object_archetype_key"],
            dominant_material=row["dominant_material"],
            semantic_vector=json.loads(row["semantic_vector_json"]),
            physical_regime=json.loads(row["physical_regime_json"]),
            topology_tags=json.loads(row["topology_tags_json"]),
            species_id=row["species_id"],
            encounter_kind=row["encounter_kind"],
            pioneer_player_id=row["pioneer_player_id"],
            total_sightings=int(row["total_sightings"]),
            created_utc=row["created_utc"],
            last_sighted_utc=row["last_sighted_utc"],
        )

    def get_species_template(self, species_id: str) -> SpeciesTemplateRecord | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM species_templates WHERE species_id = ?;",
                (species_id,),
            ).fetchone()
            return self._row_to_template_record(row) if row is not None else None

    def list_all_species_templates(self) -> list[SpeciesTemplateRecord]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM species_templates ORDER BY is_canonical DESC, discovered_utc ASC, species_id ASC;"
            ).fetchall()
            return [self._row_to_template_record(r) for r in rows]

    def list_global_discovery_index(self) -> list[GlobalDiscoveryRecord]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM global_discovery_index ORDER BY created_utc ASC, dual_key ASC;"
            ).fetchall()
            return [self._row_to_gdi_record(r) for r in rows]

    def get_gdi_by_dual_key(self, dual_key: str) -> GlobalDiscoveryRecord | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM global_discovery_index WHERE dual_key = ?;",
                (dual_key,),
            ).fetchone()
            return self._row_to_gdi_record(row) if row is not None else None

    def list_synthesized_shells(self, species_id: str | None = None) -> list[SynthesizedShellRecord]:
        with self._connect() as conn:
            if species_id is not None:
                rows = conn.execute(
                    "SELECT * FROM synthesized_shells WHERE species_id = ? ORDER BY socket_slot ASC;",
                    (species_id,),
                ).fetchall()
            else:
                rows = conn.execute(
                    "SELECT * FROM synthesized_shells ORDER BY created_utc ASC, shell_sha256 ASC;"
                ).fetchall()
            return [
                SynthesizedShellRecord(
                    shell_sha256=r["shell_sha256"],
                    species_id=r["species_id"],
                    socket_slot=r["socket_slot"],
                    file_relpath=r["file_relpath"],
                    tri_count=int(r["tri_count"]),
                    qa_passed=bool(r["qa_passed"]),
                    created_utc=r["created_utc"],
                )
                for r in rows
            ]

    def get_synthesized_shell(self, shell_sha256: str) -> SynthesizedShellRecord | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM synthesized_shells WHERE shell_sha256 = ?;",
                (shell_sha256,),
            ).fetchone()
            if row is None:
                return None
            return SynthesizedShellRecord(
                shell_sha256=row["shell_sha256"],
                species_id=row["species_id"],
                socket_slot=row["socket_slot"],
                file_relpath=row["file_relpath"],
                tri_count=int(row["tri_count"]),
                qa_passed=bool(row["qa_passed"]),
                created_utc=row["created_utc"],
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
        """Atomically attach asynchronously synthesized & QA-verified shells to an existing species."""
        now_iso = utc_now_iso()
        with self._connect() as conn:
            row = conn.execute(
                "SELECT template_json FROM species_templates WHERE species_id = ?;",
                (species_id,),
            ).fetchone()
            if row is None:
                return None
            tpl_data = json.loads(row["template_json"])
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
            conn.execute(
                """
                UPDATE species_templates
                SET template_json = ?,
                    shell_torso_sha256 = ?,
                    shell_crest_sha256 = ?
                WHERE species_id = ?
                """,
                (tpl_json, torso_shell_sha256, crest_shell_sha256, species_id),
            )
            for sha, slot, rel, tris in (
                (torso_shell_sha256, "torso", torso_shell_relpath, torso_tri_count),
                (crest_shell_sha256, "crest", crest_shell_relpath, crest_tri_count),
            ):
                conn.execute(
                    """
                    INSERT INTO synthesized_shells (
                        shell_sha256, species_id, socket_slot, file_relpath,
                        tri_count, qa_passed, created_utc
                    ) VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(shell_sha256) DO UPDATE SET
                        file_relpath = excluded.file_relpath,
                        tri_count = excluded.tri_count,
                        qa_passed = excluded.qa_passed
                    """,
                    (sha, species_id, slot, rel, int(tris), 1 if qa_passed else 0, now_iso),
                )
            updated = conn.execute(
                "SELECT * FROM species_templates WHERE species_id = ?;",
                (species_id,),
            ).fetchone()
            return self._row_to_template_record(updated) if updated is not None else None

    def save_species_and_index(
        self,
        *,
        template_dict: dict[str, Any],
        semantic_vector: dict[str, float],
        encounter_kind: str,
        shells: list[dict[str, Any]] | None = None,
    ) -> None:
        """Atomically persist a newly minted species template, GDI row, and content-addressed shells."""
        species_id = str(template_dict["species_id"])
        archetype_key = str(template_dict["object_archetype_key"])
        dom_mat = str(template_dict["dominant_material"])
        prov = template_dict["provenance"]
        shell_assets = template_dict["shell_assets"]

        tpl_json = json.dumps(template_dict, sort_keys=True, separators=(",", ":"))
        sem_tokens_json = json.dumps(template_dict["semantic_tokens"], separators=(",", ":"))
        topo_json = json.dumps(template_dict["topology_signature"], separators=(",", ":"))
        axes_json = json.dumps(template_dict["centroid_axes"], sort_keys=True, separators=(",", ":"))
        sem_vec_json = json.dumps(semantic_vector, sort_keys=True, separators=(",", ":"))
        dual_key = make_dual_key(archetype_key, dom_mat)
        now_iso = str(prov.get("discovered_utc") or utc_now_iso())

        with self._connect() as conn:
            existing_cols = {
                row["name"]
                for row in conn.execute("PRAGMA table_info(species_templates);").fetchall()
            }
            has_legacy_cols = "display_name" in existing_cols and "power_budget_pts" in existing_cols

            if has_legacy_cols:
                ability_sum = sum(
                    int(a["budget_audit"]["computed_cost_pts"])
                    for a in template_dict["abilities_primary"]
                )
                conn.execute(
                    """
                    INSERT INTO species_templates (
                        species_id, display_name, rig_archetype, chassis_form,
                        taxonomic_order, dominant_material, power_budget_pts,
                        template_json, created_utc,
                        object_archetype_key, semantic_tokens_json, topology_signature_json,
                        centroid_axes_json, shell_torso_sha256, shell_crest_sha256,
                        first_discoverer_player_id, discovered_utc, is_canonical,
                        discovery_count, parent_species_id
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(species_id) DO UPDATE SET
                        template_json = excluded.template_json,
                        shell_torso_sha256 = excluded.shell_torso_sha256,
                        shell_crest_sha256 = excluded.shell_crest_sha256,
                        discovery_count = excluded.discovery_count
                    """,
                    (
                        species_id,
                        template_dict["display_name"],
                        template_dict["rig_archetype"],
                        template_dict["chassis_form"],
                        template_dict["taxonomic_order"],
                        dom_mat,
                        500 + ability_sum,
                        tpl_json,
                        now_iso,
                        archetype_key,
                        sem_tokens_json,
                        topo_json,
                        axes_json,
                        shell_assets.get("torso_shell_sha256"),
                        shell_assets.get("crest_shell_sha256"),
                        prov["first_discoverer_player_id"],
                        now_iso,
                        1 if prov.get("is_canonical") else 0,
                        int(prov.get("discovery_count", 1)),
                        prov.get("parent_species_id"),
                    ),
                )
            else:
                conn.execute(
                    """
                    INSERT INTO species_templates (
                        species_id, object_archetype_key, semantic_tokens_json,
                        topology_signature_json, dominant_material, rig_archetype,
                        chassis_form, centroid_axes_json, template_json,
                        shell_torso_sha256, shell_crest_sha256,
                        first_discoverer_player_id, discovered_utc, is_canonical,
                        discovery_count, parent_species_id
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(species_id) DO UPDATE SET
                        template_json = excluded.template_json,
                        shell_torso_sha256 = excluded.shell_torso_sha256,
                        shell_crest_sha256 = excluded.shell_crest_sha256,
                        discovery_count = excluded.discovery_count
                    """,
                    (
                        species_id,
                        archetype_key,
                        sem_tokens_json,
                        topo_json,
                        dom_mat,
                        template_dict["rig_archetype"],
                        template_dict["chassis_form"],
                        axes_json,
                        tpl_json,
                        shell_assets.get("torso_shell_sha256"),
                        shell_assets.get("crest_shell_sha256"),
                        prov["first_discoverer_player_id"],
                        now_iso,
                        1 if prov.get("is_canonical") else 0,
                        int(prov.get("discovery_count", 1)),
                        prov.get("parent_species_id"),
                    ),
                )

            conn.execute(
                """
                INSERT INTO global_discovery_index (
                    dual_key, object_archetype_key, dominant_material,
                    semantic_vector_json, physical_regime_json, topology_tags_json,
                    species_id, encounter_kind, pioneer_player_id,
                    total_sightings, created_utc, last_sighted_utc
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
                ON CONFLICT(dual_key) DO UPDATE SET
                    total_sightings = global_discovery_index.total_sightings + 1,
                    last_sighted_utc = excluded.last_sighted_utc
                """,
                (
                    dual_key,
                    archetype_key,
                    dom_mat,
                    sem_vec_json,
                    axes_json,
                    topo_json,
                    species_id,
                    encounter_kind,
                    prov["first_discoverer_player_id"],
                    now_iso,
                    now_iso,
                ),
            )

            for sh in shells or []:
                conn.execute(
                    """
                    INSERT INTO synthesized_shells (
                        shell_sha256, species_id, socket_slot, file_relpath,
                        tri_count, qa_passed, created_utc
                    ) VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(shell_sha256) DO NOTHING
                    """,
                    (
                        sh["shell_sha256"],
                        species_id,
                        sh["socket_slot"],
                        sh["file_relpath"],
                        int(sh["tri_count"]),
                        1 if sh.get("qa_passed", False) else 0,
                        now_iso,
                    ),
                )

    def increment_species_sighting(
        self,
        *,
        species_id: str,
        dual_key: str,
    ) -> tuple[int, int]:
        """Atomically increment discovery_count on species_templates and total_sightings in GDI."""
        now_iso = utc_now_iso()
        with self._connect() as conn:
            conn.execute(
                """
                UPDATE species_templates
                SET discovery_count = discovery_count + 1
                WHERE species_id = ?
                """,
                (species_id,),
            )
            tpl_row = conn.execute(
                "SELECT discovery_count, template_json FROM species_templates WHERE species_id = ?;",
                (species_id,),
            ).fetchone()
            new_disc_count = int(tpl_row["discovery_count"]) if tpl_row else 1
            if tpl_row is not None:
                tpl_data = json.loads(tpl_row["template_json"])
                if isinstance(tpl_data, dict) and isinstance(tpl_data.get("provenance"), dict):
                    tpl_data["provenance"]["discovery_count"] = new_disc_count
                    conn.execute(
                        "UPDATE species_templates SET template_json = ? WHERE species_id = ?;",
                        (json.dumps(tpl_data, sort_keys=True, separators=(",", ":")), species_id),
                    )

            conn.execute(
                """
                UPDATE global_discovery_index
                SET total_sightings = total_sightings + 1,
                    last_sighted_utc = ?
                WHERE dual_key = ?
                """,
                (now_iso, dual_key),
            )
            gdi_row = conn.execute(
                "SELECT total_sightings FROM global_discovery_index WHERE dual_key = ?;",
                (dual_key,),
            ).fetchone()
            new_sightings = int(gdi_row["total_sightings"]) if gdi_row else 1
            return new_disc_count, new_sightings
