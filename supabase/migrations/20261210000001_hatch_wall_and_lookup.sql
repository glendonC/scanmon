-- SCANMON Supabase migration: public read-only hatch wall table and Realtime publication.
-- Safe to run more than once on Supabase or plain PostgreSQL 16+.
--
-- Privacy boundary:
--   - Public rows carry display text only (creature name, species id, rarity, display name,
--     plain object label, first discovery flag, timestamp).
--   - Raw photos, photo hashes, player IDs, scan IDs, room codes and device data are never stored.

CREATE TABLE IF NOT EXISTS public.hatch_wall (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    hatched_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    creature_name TEXT NOT NULL CHECK (char_length(creature_name) BETWEEN 1 AND 48),
    species_id TEXT NOT NULL DEFAULT '' CHECK (char_length(species_id) <= 96),
    rarity TEXT NOT NULL CHECK (rarity IN ('common', 'uncommon', 'rare', 'epic', 'mythic')),
    finder_name TEXT NOT NULL DEFAULT ''
        CHECK (char_length(finder_name) <= 32 AND finder_name !~* '^pl[yr]_[0-9a-f]{6,}$'),
    object_label TEXT NOT NULL DEFAULT '' CHECK (char_length(object_label) <= 80),
    first_discovery BOOLEAN NOT NULL DEFAULT FALSE
);

COMMENT ON TABLE public.hatch_wall IS
    'Public read-only feed of hatched creatures for projector walls and live dashboards.';

CREATE INDEX IF NOT EXISTS hatch_wall_hatched_at_idx
    ON public.hatch_wall (hatched_at DESC);

ALTER TABLE public.hatch_wall ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.hatch_wall FROM PUBLIC;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON TABLE public.hatch_wall FROM authenticated;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON TABLE public.hatch_wall FROM anon;
        DROP POLICY IF EXISTS hatch_wall_public_read ON public.hatch_wall;
        CREATE POLICY hatch_wall_public_read
            ON public.hatch_wall
            FOR SELECT
            TO anon
            USING (true);
        GRANT SELECT ON TABLE public.hatch_wall TO anon;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
        AND NOT EXISTS (
            SELECT 1
            FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'public'
              AND tablename = 'hatch_wall'
        )
    THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.hatch_wall;
    END IF;
END
$$;
