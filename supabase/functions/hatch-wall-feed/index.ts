import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { corsHeaders, jsonResponse } from "../_shared/cors.ts";

interface HatchRow {
  id: string;
  hatched_at: string;
  creature_name: string;
  species_id: string;
  rarity: string;
  finder_name: string;
  object_label: string;
  first_discovery: boolean;
}

const VALID_RARITIES = ["common", "uncommon", "rare", "epic", "mythic"] as const;

function clampLimit(raw: string | null, fallback = 30): number {
  const n = Number(raw);
  if (!Number.isFinite(n) || n <= 0) return fallback;
  return Math.min(Math.floor(n), 100);
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "GET") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseKey =
    Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!supabaseUrl || !supabaseKey) {
    return jsonResponse({ error: "Supabase environment is not configured" }, 500);
  }

  const url = new URL(req.url);
  const limit = clampLimit(url.searchParams.get("limit"), 30);
  const since = (url.searchParams.get("since") ?? "").trim();
  const rarityFilter = (url.searchParams.get("rarity") ?? "").trim().toLowerCase();

  const supabase = createClient(supabaseUrl, supabaseKey, {
    auth: { persistSession: false },
  });

  let query = supabase
    .from("hatch_wall")
    .select(
      "id, hatched_at, creature_name, species_id, rarity, finder_name, object_label, first_discovery",
    )
    .order("hatched_at", { ascending: false })
    .limit(limit);

  if (since) {
    const parsed = Date.parse(since);
    if (Number.isNaN(parsed)) {
      return jsonResponse({ error: "Invalid since timestamp" }, 400);
    }
    query = query.gt("hatched_at", new Date(parsed).toISOString());
  }

  if (rarityFilter) {
    if (!VALID_RARITIES.includes(rarityFilter as (typeof VALID_RARITIES)[number])) {
      return jsonResponse({ error: "Invalid rarity filter" }, 400);
    }
    query = query.eq("rarity", rarityFilter);
  }

  const { data, error } = await query;
  if (error) {
    return jsonResponse({ error: "Hatch wall query failed", detail: error.message }, 502);
  }

  const hatches = (data ?? []) as HatchRow[];
  const rarityCounts: Record<string, number> = {
    common: 0,
    uncommon: 0,
    rare: 0,
    epic: 0,
    mythic: 0,
  };
  let firstDiscoveries = 0;

  for (const row of hatches) {
    if (row.rarity in rarityCounts) {
      rarityCounts[row.rarity] += 1;
    }
    if (row.first_discovery) {
      firstDiscoveries += 1;
    }
  }

  return jsonResponse({
    count: hatches.length,
    first_discoveries: firstDiscoveries,
    rarity_counts: rarityCounts,
    hatches,
  });
});
