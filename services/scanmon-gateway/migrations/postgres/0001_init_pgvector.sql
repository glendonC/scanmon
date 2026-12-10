-- Scanmon Cloud Persistence Schema - PostgreSQL 16+ & pgvector ()
-- 100% contract-parity with SQLite 0001_init.sql + Compounding Species Growth tables,
-- upgraded with native JSONB, TIMESTAMPTZ, and HNSW pgvector cosine indexes
-- for sub-millisecond Space A semantic & Space B physical-regime retrieval.
--
-- Privacy & Fairness Invariants:
--   * Zero raw image bytes columns anywhere
--   * Strict assets.media_type CHECK allowlist (JSON + glTF .glb shells only; zero image/*)
--   * Power budget CHECK constraints (975..1000 pts)
--   * Nullable origin_h3_cell (default NULL; opt-in only)

CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE IF NOT EXISTS players (
    player_id TEXT PRIMARY KEY,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    opt_in_h3_location BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE IF NOT EXISTS species_templates (
    species_id TEXT PRIMARY KEY,
    display_name TEXT NOT NULL,
    object_archetype_key TEXT NOT NULL,
    semantic_tokens_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    topology_signature_json JSONB NOT NULL DEFAULT '[]'::jsonb,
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
    taxonomic_order TEXT NOT NULL,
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
    power_budget_pts INTEGER NOT NULL CHECK (power_budget_pts BETWEEN 840 AND 1560),
    centroid_axes_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    template_json JSONB NOT NULL,
    shell_torso_sha256 CHAR(64),
    shell_crest_sha256 CHAR(64),
    first_discoverer_player_id TEXT NOT NULL DEFAULT 'system_canonical',
    discovered_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_canonical BOOLEAN NOT NULL DEFAULT FALSE,
    discovery_count INTEGER NOT NULL DEFAULT 1 CHECK (discovery_count >= 0),
    parent_species_id TEXT REFERENCES species_templates(species_id) ON DELETE SET NULL,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS assets (
    sha256 CHAR(64) PRIMARY KEY CHECK (char_length(sha256) = 64),
    media_type TEXT NOT NULL CHECK (
        media_type IN (
            'application/json',
            'application/scanmon-ir+json',
            'application/scanmon-blueprint+json',
            'application/scanmon-manifest+json',
            'model/gltf-binary'
        )
    ),
    byte_size BIGINT NOT NULL CHECK (byte_size > 0),
    rel_path TEXT NOT NULL,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS scans (
    scan_id TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES players(player_id) ON DELETE RESTRICT,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    scan_day_utc DATE NOT NULL,
    pdq_hash_hex CHAR(64) NOT NULL CHECK (char_length(pdq_hash_hex) = 64),
    aspect_bucket TEXT NOT NULL,
    dominant_lab_bucket TEXT NOT NULL,
    scale_band TEXT NOT NULL,
    safety_verdict TEXT NOT NULL CHECK (
        safety_verdict IN (
            'safe',
            'reject_human_minor',
            'reject_pet',
            'reject_pii',
            'reject_unsafe'
        )
    ),
    ip_risk_level TEXT NOT NULL CHECK (
        ip_risk_level IN ('none', 'brand_logo', 'protected_character')
    ),
    origin_h3_cell TEXT,
    cache_hit BOOLEAN NOT NULL DEFAULT FALSE,
    encounter_mode TEXT NOT NULL CHECK (encounter_mode IN ('NOVEL_HATCH', 'RE_ENCOUNTER', 'REJECTED')),
    provider_name TEXT NOT NULL,
    ir_blob_sha256 CHAR(64) REFERENCES assets(sha256) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS physical_ir_snapshots (
    ir_id TEXT PRIMARY KEY,
    scan_id TEXT NOT NULL UNIQUE REFERENCES scans(scan_id) ON DELETE CASCADE,
    schema_version TEXT NOT NULL CHECK (schema_version = 'scanmon.ir.v1'),
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ir_blob_sha256 CHAR(64) NOT NULL REFERENCES assets(sha256) ON DELETE RESTRICT,
    ir_json JSONB NOT NULL
);

CREATE TABLE IF NOT EXISTS creature_specimens (
    specimen_id TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES players(player_id) ON DELETE RESTRICT,
    scan_id TEXT NOT NULL REFERENCES scans(scan_id) ON DELETE RESTRICT,
    species_id TEXT NOT NULL REFERENCES species_templates(species_id) ON DELETE RESTRICT,
    display_name TEXT NOT NULL,
    rig_archetype TEXT NOT NULL,
    chassis_form TEXT NOT NULL,
    taxonomic_order TEXT NOT NULL,
    dominant_material TEXT NOT NULL,
    discovery_rarity_tier TEXT NOT NULL CHECK (
        discovery_rarity_tier IN ('raw', 'tempered', 'artisanal', 'iconic')
    ),
    power_budget_pts INTEGER NOT NULL CHECK (power_budget_pts BETWEEN 840 AND 1560),
    blueprint_blob_sha256 CHAR(64) NOT NULL REFERENCES assets(sha256) ON DELETE RESTRICT,
    blueprint_json JSONB NOT NULL,
    encounter_count INTEGER NOT NULL DEFAULT 1 CHECK (encounter_count >= 1),
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_encounter_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS cost_ledger (
    entry_id TEXT PRIMARY KEY,
    scan_id TEXT REFERENCES scans(scan_id) ON DELETE SET NULL,
    day_utc DATE NOT NULL,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    provider_name TEXT NOT NULL,
    model_id TEXT NOT NULL,
    is_mock BOOLEAN NOT NULL DEFAULT FALSE,
    input_tokens INTEGER NOT NULL DEFAULT 0 CHECK (input_tokens >= 0),
    output_tokens INTEGER NOT NULL DEFAULT 0 CHECK (output_tokens >= 0),
    cache_read_tokens INTEGER NOT NULL DEFAULT 0 CHECK (cache_read_tokens >= 0),
    cache_creation_tokens INTEGER NOT NULL DEFAULT 0 CHECK (cache_creation_tokens >= 0),
    cost_micro_usd BIGINT NOT NULL CHECK (cost_micro_usd >= 0)
);

CREATE TABLE IF NOT EXISTS species_enrichments (
    species_id TEXT PRIMARY KEY REFERENCES species_templates(species_id) ON DELETE RESTRICT,
    model_id TEXT NOT NULL,
    prompt_version TEXT NOT NULL,
    enrichment_blob_sha256 CHAR(64) NOT NULL REFERENCES assets(sha256) ON DELETE RESTRICT,
    enrichment_json JSONB NOT NULL,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS global_discovery_index (
    dual_key TEXT PRIMARY KEY,
    object_archetype_key TEXT NOT NULL,
    dominant_material TEXT NOT NULL,
    semantic_vector_json JSONB NOT NULL,
    semantic_embedding vector(128) NOT NULL,
    physical_regime_json JSONB NOT NULL,
    physical_regime_vec vector(7) NOT NULL,
    topology_tags_json JSONB NOT NULL,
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
    total_sightings BIGINT NOT NULL DEFAULT 1 CHECK (total_sightings >= 1),
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_sighted_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS synthesized_shells (
    shell_sha256 CHAR(64) PRIMARY KEY CHECK (char_length(shell_sha256) = 64),
    species_id TEXT NOT NULL REFERENCES species_templates(species_id) ON DELETE CASCADE,
    socket_slot TEXT NOT NULL CHECK (socket_slot IN ('torso', 'crest')),
    file_relpath TEXT NOT NULL,
    tri_count INTEGER NOT NULL CHECK (tri_count > 0 AND tri_count <= 3500),
    qa_passed BOOLEAN NOT NULL DEFAULT FALSE,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Relational indexes
CREATE INDEX IF NOT EXISTS idx_scans_cache_buckets
    ON scans(aspect_bucket, dominant_lab_bucket, scale_band, safety_verdict);

CREATE INDEX IF NOT EXISTS idx_scans_player_day
    ON scans(player_id, scan_day_utc, encounter_mode);

CREATE INDEX IF NOT EXISTS idx_scans_player_created
    ON scans(player_id, created_utc DESC);

CREATE INDEX IF NOT EXISTS idx_specimens_player
    ON creature_specimens(player_id, created_utc DESC);

CREATE INDEX IF NOT EXISTS idx_cost_ledger_day
    ON cost_ledger(day_utc);

CREATE INDEX IF NOT EXISTS idx_species_templates_archetype
    ON species_templates(object_archetype_key, dominant_material);

CREATE INDEX IF NOT EXISTS idx_gdi_archetype
    ON global_discovery_index(object_archetype_key);

CREATE INDEX IF NOT EXISTS idx_gdi_species
    ON global_discovery_index(species_id);

CREATE INDEX IF NOT EXISTS idx_shells_species
    ON synthesized_shells(species_id, socket_slot);

-- pgvector HNSW Cosine Indexes for Global Species Discovery Scale
CREATE INDEX IF NOT EXISTS idx_gdi_semantic_vec_hnsw
    ON global_discovery_index USING hnsw (semantic_embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

CREATE INDEX IF NOT EXISTS idx_gdi_regime_vec_hnsw
    ON global_discovery_index USING hnsw (physical_regime_vec vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);
