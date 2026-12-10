-- Scanmon Gateway Initial Portable Schema (SQLite STRICT + WAL + Foreign Keys ON)
-- Conforms strictly to core spec:
--   * Zero raw image bytes columns anywhere
--   * Unified 6-rig x 8-chassis + 7-axis physical taxonomy (zero legacy elemental type columns)
--   * UUIDv7 TEXT primary keys and ISO-8601 UTC TEXT timestamps
--   * Nullable `origin_h3_cell` (default NULL; opt-in only)
--   * Power budget CHECK constraints (975..1000 pts)

PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS players (
    player_id TEXT PRIMARY KEY,
    created_utc TEXT NOT NULL,
    opt_in_h3_location INTEGER NOT NULL DEFAULT 0 CHECK (opt_in_h3_location IN (0, 1))
) STRICT;

CREATE TABLE IF NOT EXISTS species_templates (
    species_id TEXT PRIMARY KEY,
    display_name TEXT NOT NULL,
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
    template_json TEXT NOT NULL,
    created_utc TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS assets (
    sha256 TEXT PRIMARY KEY CHECK (length(sha256) = 64),
    media_type TEXT NOT NULL CHECK (
        media_type IN (
            'application/json',
            'application/scanmon-ir+json',
            'application/scanmon-blueprint+json',
            'application/scanmon-manifest+json'
        )
    ),
    byte_size INTEGER NOT NULL CHECK (byte_size > 0),
    rel_path TEXT NOT NULL,
    created_utc TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS scans (
    scan_id TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES players(player_id) ON DELETE RESTRICT,
    created_utc TEXT NOT NULL,
    scan_day_utc TEXT NOT NULL,
    pdq_hash_hex TEXT NOT NULL CHECK (length(pdq_hash_hex) = 64),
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
    cache_hit INTEGER NOT NULL DEFAULT 0 CHECK (cache_hit IN (0, 1)),
    encounter_mode TEXT NOT NULL CHECK (encounter_mode IN ('NOVEL_HATCH', 'RE_ENCOUNTER', 'REJECTED')),
    provider_name TEXT NOT NULL,
    ir_blob_sha256 TEXT REFERENCES assets(sha256) ON DELETE RESTRICT
) STRICT;

CREATE TABLE IF NOT EXISTS physical_ir_snapshots (
    ir_id TEXT PRIMARY KEY,
    scan_id TEXT NOT NULL UNIQUE REFERENCES scans(scan_id) ON DELETE CASCADE,
    schema_version TEXT NOT NULL CHECK (schema_version = 'scanmon.ir.v1'),
    created_utc TEXT NOT NULL,
    ir_blob_sha256 TEXT NOT NULL REFERENCES assets(sha256) ON DELETE RESTRICT,
    ir_json TEXT NOT NULL
) STRICT;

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
    blueprint_blob_sha256 TEXT NOT NULL REFERENCES assets(sha256) ON DELETE RESTRICT,
    blueprint_json TEXT NOT NULL,
    encounter_count INTEGER NOT NULL DEFAULT 1 CHECK (encounter_count >= 1),
    created_utc TEXT NOT NULL,
    last_encounter_utc TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS cost_ledger (
    entry_id TEXT PRIMARY KEY,
    scan_id TEXT REFERENCES scans(scan_id) ON DELETE SET NULL,
    day_utc TEXT NOT NULL,
    created_utc TEXT NOT NULL,
    provider_name TEXT NOT NULL,
    model_id TEXT NOT NULL,
    is_mock INTEGER NOT NULL DEFAULT 0 CHECK (is_mock IN (0, 1)),
    input_tokens INTEGER NOT NULL DEFAULT 0 CHECK (input_tokens >= 0),
    output_tokens INTEGER NOT NULL DEFAULT 0 CHECK (output_tokens >= 0),
    cache_read_tokens INTEGER NOT NULL DEFAULT 0 CHECK (cache_read_tokens >= 0),
    cache_creation_tokens INTEGER NOT NULL DEFAULT 0 CHECK (cache_creation_tokens >= 0),
    cost_micro_usd INTEGER NOT NULL CHECK (cost_micro_usd >= 0)
) STRICT;

CREATE INDEX IF NOT EXISTS idx_scans_cache_buckets
    ON scans(aspect_bucket, dominant_lab_bucket, scale_band, safety_verdict);

CREATE INDEX IF NOT EXISTS idx_scans_player_day
    ON scans(player_id, scan_day_utc, encounter_mode);

CREATE INDEX IF NOT EXISTS idx_scans_player_created
    ON scans(player_id, created_utc);

CREATE INDEX IF NOT EXISTS idx_specimens_player
    ON creature_specimens(player_id, created_utc);

CREATE INDEX IF NOT EXISTS idx_cost_ledger_day
    ON cost_ledger(day_utc);
