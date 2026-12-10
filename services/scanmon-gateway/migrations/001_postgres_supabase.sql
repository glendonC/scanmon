-- =============================================================================
-- SCANMON Production Cloud Schema - PostgreSQL 16+ / Supabase (Migration 001)
-- =============================================================================
-- Safe to run directly in the Supabase SQL Editor or via `psql "$SCANMON_DATABASE_URL"`.
--
-- Privacy & Fairness Invariants:
--   1. ZERO raw camera photo bytea/blob columns anywhere in the database.
--   2. Strict `assets.media_type` allowlist (JSON + glTF `.glb` shells only; zero image/*).
--   3. Strict combat fairness power budget bounds (840..1560 pts).
--   4. Optional location (`origin_h3_cell`) defaults to NULL (opt-in only).
--   5. Row Level Security (RLS) enabled on all tables with service-role gateway access.
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS vector;

-- 1. Players
CREATE TABLE IF NOT EXISTS public.players (
    player_id TEXT PRIMARY KEY,
    display_name TEXT NOT NULL DEFAULT 'Scout',
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    opt_in_h3_location BOOLEAN NOT NULL DEFAULT FALSE
);

-- 2. Canonical & Discovered Species Templates
CREATE TABLE IF NOT EXISTS public.species_templates (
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
    parent_species_id TEXT REFERENCES public.species_templates(species_id) ON DELETE SET NULL,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Content-Addressed JSON & glTF Shell Assets (ZERO raw image/* allowed!)
CREATE TABLE IF NOT EXISTS public.assets (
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

-- 4. Scan Events & 24h Per-Player Dedup Cache
CREATE TABLE IF NOT EXISTS public.scans (
    scan_id TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES public.players(player_id) ON DELETE RESTRICT,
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
    ir_blob_sha256 CHAR(64) REFERENCES public.assets(sha256) ON DELETE RESTRICT
);

-- 5. Physical IR Snapshots
CREATE TABLE IF NOT EXISTS public.physical_ir_snapshots (
    ir_id TEXT PRIMARY KEY,
    scan_id TEXT NOT NULL UNIQUE REFERENCES public.scans(scan_id) ON DELETE CASCADE,
    schema_version TEXT NOT NULL CHECK (schema_version = 'scanmon.ir.v1'),
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ir_blob_sha256 CHAR(64) NOT NULL REFERENCES public.assets(sha256) ON DELETE RESTRICT,
    ir_json JSONB NOT NULL
);

-- 6. Compiled Creature Specimens
CREATE TABLE IF NOT EXISTS public.creature_specimens (
    specimen_id TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES public.players(player_id) ON DELETE RESTRICT,
    scan_id TEXT NOT NULL REFERENCES public.scans(scan_id) ON DELETE RESTRICT,
    species_id TEXT NOT NULL REFERENCES public.species_templates(species_id) ON DELETE RESTRICT,
    display_name TEXT NOT NULL,
    rig_archetype TEXT NOT NULL,
    chassis_form TEXT NOT NULL,
    taxonomic_order TEXT NOT NULL,
    dominant_material TEXT NOT NULL,
    discovery_rarity_tier TEXT NOT NULL CHECK (
        discovery_rarity_tier IN ('raw', 'tempered', 'artisanal', 'iconic')
    ),
    power_budget_pts INTEGER NOT NULL CHECK (power_budget_pts BETWEEN 840 AND 1560),
    blueprint_blob_sha256 CHAR(64) NOT NULL REFERENCES public.assets(sha256) ON DELETE RESTRICT,
    blueprint_json JSONB NOT NULL,
    encounter_count INTEGER NOT NULL DEFAULT 1 CHECK (encounter_count >= 1),
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_encounter_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 7. AI Cost Ledger & Daily Spend Kill-Switch
CREATE TABLE IF NOT EXISTS public.cost_ledger (
    entry_id TEXT PRIMARY KEY,
    scan_id TEXT REFERENCES public.scans(scan_id) ON DELETE SET NULL,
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

-- 8. Species Bestiary Enrichments
CREATE TABLE IF NOT EXISTS public.species_enrichments (
    species_id TEXT PRIMARY KEY REFERENCES public.species_templates(species_id) ON DELETE RESTRICT,
    model_id TEXT NOT NULL,
    prompt_version TEXT NOT NULL,
    enrichment_blob_sha256 CHAR(64) NOT NULL REFERENCES public.assets(sha256) ON DELETE RESTRICT,
    enrichment_json JSONB NOT NULL,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 9. Global Discovery Index (Dual-Space pgvector Retrieval)
CREATE TABLE IF NOT EXISTS public.global_discovery_index (
    dual_key TEXT PRIMARY KEY,
    object_archetype_key TEXT NOT NULL,
    dominant_material TEXT NOT NULL,
    semantic_vector_json JSONB NOT NULL,
    semantic_embedding vector(128) NOT NULL,
    physical_regime_json JSONB NOT NULL,
    physical_regime_vec vector(7) NOT NULL,
    topology_tags_json JSONB NOT NULL,
    species_id TEXT NOT NULL REFERENCES public.species_templates(species_id) ON DELETE CASCADE,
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

-- 10. Synthesized Modular 3D Shells
CREATE TABLE IF NOT EXISTS public.synthesized_shells (
    shell_sha256 CHAR(64) PRIMARY KEY CHECK (char_length(shell_sha256) = 64),
    species_id TEXT NOT NULL REFERENCES public.species_templates(species_id) ON DELETE CASCADE,
    socket_slot TEXT NOT NULL CHECK (socket_slot IN ('torso', 'crest')),
    file_relpath TEXT NOT NULL,
    tri_count INTEGER NOT NULL CHECK (tri_count > 0 AND tri_count <= 3500),
    qa_passed BOOLEAN NOT NULL DEFAULT FALSE,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 11. Multiplayer Fireteam Rooms & Live PvP Match History (Cloud Persistence Ready)
CREATE TABLE IF NOT EXISTS public.multiplayer_rooms (
    room_code CHAR(4) PRIMARY KEY CHECK (room_code ~ '^[A-Z0-9]{4}$'),
    host_player_id TEXT REFERENCES public.players(player_id) ON DELETE SET NULL,
    city_id TEXT NOT NULL DEFAULT 'nyc_manhattan_lower',
    is_public BOOLEAN NOT NULL DEFAULT FALSE,
    created_utc TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_active_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.pvp_match_history (
    match_id TEXT PRIMARY KEY,
    room_code CHAR(4) REFERENCES public.multiplayer_rooms(room_code) ON DELETE SET NULL,
    city_id TEXT NOT NULL DEFAULT 'nyc_manhattan_lower',
    winner_player_id TEXT NOT NULL,
    loser_player_id TEXT NOT NULL,
    winner_species_id TEXT NOT NULL,
    loser_species_id TEXT NOT NULL,
    duration_sec REAL NOT NULL DEFAULT 0.0 CHECK (duration_sec >= 0.0),
    ended_reason TEXT NOT NULL DEFAULT 'ko',
    finished_utc TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =============================================================================
-- Relational & pgvector HNSW Indexes
-- =============================================================================
CREATE INDEX IF NOT EXISTS idx_scans_cache_buckets
    ON public.scans(aspect_bucket, dominant_lab_bucket, scale_band, safety_verdict);

CREATE INDEX IF NOT EXISTS idx_scans_player_day
    ON public.scans(player_id, scan_day_utc, encounter_mode);

CREATE INDEX IF NOT EXISTS idx_scans_player_created
    ON public.scans(player_id, created_utc DESC);

CREATE INDEX IF NOT EXISTS idx_specimens_player
    ON public.creature_specimens(player_id, created_utc DESC);

CREATE INDEX IF NOT EXISTS idx_cost_ledger_day
    ON public.cost_ledger(day_utc);

CREATE INDEX IF NOT EXISTS idx_species_templates_archetype
    ON public.species_templates(object_archetype_key, dominant_material);

CREATE INDEX IF NOT EXISTS idx_gdi_archetype
    ON public.global_discovery_index(object_archetype_key);

CREATE INDEX IF NOT EXISTS idx_gdi_species
    ON public.global_discovery_index(species_id);

CREATE INDEX IF NOT EXISTS idx_shells_species
    ON public.synthesized_shells(species_id, socket_slot);

CREATE INDEX IF NOT EXISTS idx_pvp_history_finished
    ON public.pvp_match_history(finished_utc DESC);

CREATE INDEX IF NOT EXISTS idx_gdi_semantic_vec_hnsw
    ON public.global_discovery_index USING hnsw (semantic_embedding vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

CREATE INDEX IF NOT EXISTS idx_gdi_regime_vec_hnsw
    ON public.global_discovery_index USING hnsw (physical_regime_vec vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

-- =============================================================================
-- Supabase Row Level Security (Gateway runs with service_role / server credentials)
-- =============================================================================
ALTER TABLE public.players ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.species_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.physical_ir_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.creature_specimens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cost_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.species_enrichments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.global_discovery_index ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.synthesized_shells ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.multiplayer_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pvp_match_history ENABLE ROW LEVEL SECURITY;
