import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { corsHeaders, jsonResponse } from "../_shared/cors.ts";

interface LookupBody {
  species_id?: string;
  object_archetype_key?: string;
  material?: string;
  query?: string;
  limit?: number;
}

function clampLimit(raw: unknown, fallback = 25): number {
  const n = Number(raw);
  if (!Number.isFinite(n) || n <= 0) return fallback;
  return Math.min(Math.floor(n), 100);
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "GET" && req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseKey =
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY");

  if (!supabaseUrl || !supabaseKey) {
    return jsonResponse({ error: "Supabase environment is not configured" }, 500);
  }

  let speciesId = "";
  let archetypeKey = "";
  let material = "";
  let queryText = "";
  let limit = 25;

  if (req.method === "GET") {
    const url = new URL(req.url);
    speciesId = (url.searchParams.get("species_id") ?? "").trim();
    archetypeKey = (url.searchParams.get("object_archetype_key") ?? "").trim().toLowerCase();
    material = (url.searchParams.get("material") ?? "").trim().toLowerCase();
    queryText = (url.searchParams.get("q") ?? "").trim();
    limit = clampLimit(url.searchParams.get("limit"), 25);
  } else {
    try {
      const payload = (await req.json()) as LookupBody;
      speciesId = (payload.species_id ?? "").trim();
      archetypeKey = (payload.object_archetype_key ?? "").trim().toLowerCase();
      material = (payload.material ?? "").trim().toLowerCase();
      queryText = (payload.query ?? "").trim();
      limit = clampLimit(payload.limit, 25);
    } catch {
      return jsonResponse({ error: "Invalid JSON request body" }, 400);
    }
  }

  const supabase = createClient(supabaseUrl, supabaseKey, {
    auth: { persistSession: false },
  });

  let query = supabase
    .from("species_templates")
    .select(
      [
        "species_id",
        "display_name",
        "object_archetype_key",
        "rig_archetype",
        "chassis_form",
        "taxonomic_order",
        "dominant_material",
        "power_budget_pts",
        "shell_torso_sha256",
        "shell_crest_sha256",
        "is_canonical",
        "discovery_count",
        "discovered_utc",
      ].join(", "),
    )
    .order("discovery_count", { ascending: false })
    .limit(limit);

  if (speciesId) {
    query = query.eq("species_id", speciesId);
  }
  if (archetypeKey) {
    query = query.eq("object_archetype_key", archetypeKey);
  }
  if (material) {
    query = query.eq("dominant_material", material);
  }
  if (queryText) {
    const safe = queryText.replace(/[%_,()]/g, "").slice(0, 64);
    if (safe) {
      query = query.or(
        `display_name.ilike.%${safe}%,object_archetype_key.ilike.%${safe}%,taxonomic_order.ilike.%${safe}%`,
      );
    }
  }

  const { data, error } = await query;
  if (error) {
    return jsonResponse({ error: "Species lookup failed", detail: error.message }, 502);
  }

  const species = data ?? [];
  return jsonResponse({
    species_count: species.length,
    species,
  });
});
