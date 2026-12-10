# SCANMON Setup Guide

This guide covers local development, same-room LAN play, gateway configuration, and deploying the hosted Supabase database and Edge Functions.

## Prerequisites

- **Godot 4.7**: installed at `/opt/homebrew/bin/godot` on macOS.
- **Python 3.12 and `uv`**: manages virtual environments and dependencies in `services/scanmon-gateway` and `tools/world-lab`.
- **Blender 5.2 LTS** (optional for runtime play, required for `./tools/verify_all.sh` and dynamic 3D shell synthesis): installed at `/opt/homebrew/bin/blender`.
- **Supabase CLI** (optional, for local Supabase stack or deploying Edge Functions).

Verify your local toolchain at any time:

```bash
./tools/preflight.sh
```

## Local play

### 1. Start the gateway (offline fixture mode)

By default, when `ANTHROPIC_API_KEY` is unset, the gateway uses the offline deterministic fixture provider and local SQLite storage (`services/scanmon-gateway/data/scanmon.sqlite3`):

```bash
cd services/scanmon-gateway
uv run scanmon-gateway
```

### 2. Enable live vision scanning (optional)

Never commit `.env` files or API keys to Git. To store an Anthropic API key locally in the git-ignored `services/scanmon-gateway/.env`:

```bash
./tools/configure_anthropic_key.sh
```

Or copy `services/scanmon-gateway/.env.example` to `services/scanmon-gateway/.env` and set `ANTHROPIC_API_KEY`. When `ANTHROPIC_API_KEY` is present and `SCANMON_VISION_PROVIDER` is unset, the gateway selects `anthropic` automatically.

### 3. Launch the game

```bash
/opt/homebrew/bin/godot --path client/godot-app
```

## Same-room LAN play

To host a shared room on the local network so nearby laptops and phones can join and scan objects together:

```bash
./tools/start_lan_room.sh
```

The launcher detects your LAN IP, generates an ephemeral bearer token (`SCANMON_LAN_TOKEN`), starts the gateway bound to `0.0.0.0`, and prints a scannable terminal QR code for the phone web companion at `http://<lan-ip>:<port>/join/<ROOM_CODE>`.

To point another Godot client at a running gateway on your LAN or in the cloud, export these environment variables before launching Godot:

```bash
export SCANMON_GATEWAY_URL="http://<host>:<port>"
export SCANMON_LAN_TOKEN="<room-token>"
/opt/homebrew/bin/godot --path client/godot-app
```

## Gateway settings

All server settings are loaded from environment variables in `services/scanmon-gateway/src/scanmon_gateway/config.py`.

| Variable | Default | Purpose |
| --- | --- | --- |
| `SCANMON_VISION_PROVIDER` | `fixture` (or `anthropic` if key set) | Vision backend (`fixture` or `anthropic`). |
| `ANTHROPIC_API_KEY` | unset | Anthropic API key for live vision and species genesis. |
| `ANTHROPIC_MODEL` | `claude-haiku-5-5` | Model used for photo vision readings. |
| `SCANMON_VISION_EFFORT` | `low` | Effort setting for vision calls. |
| `SCANMON_VISION_THINKING` | `disabled` | Controls vision thinking mode (`disabled` avoids pre-output stalls). |
| `SCANMON_VISION_CACHE_TTL` | `1h` | Prompt cache lifetime for vision calls (`5m` or `1h`). |
| `SCANMON_GENESIS` | `on` | Set to `off` to disable paid new-species design calls and compile by rules. |
| `SCANMON_GENESIS_MODEL` | `claude-opus-5-5` | Model used for first-discovery species design. |
| `SCANMON_GENESIS_EFFORT` | empty (model default) | Optional effort override (`low`, `medium`, `high`, `xhigh`, `max`). |
| `SCANMON_GENESIS_SPEED` | empty | Optional speed mode (`fast` for lower latency at higher token price). |
| `SCANMON_GENESIS_CACHE_TTL` | `5m` | Prompt cache lifetime for genesis calls (`5m` or `1h`). |
| `SCANMON_EARLY_BODY` | `off` | Start Blender shell synthesis as soon as the body spec streams. |
| `SCANMON_SEEDING` | `off` | Enable typed seed readings on `POST /v1/scans` for pre-event catalog seeding. Keep `off` during public events. |
| `SCANMON_GENESIS_ATTEMPT_TIMEOUT_S` | `90` | Per-attempt timeout in seconds for a species design call. |
| `SCANMON_GENESIS_MIN_ATTEMPT_S` | `45` | Minimum remaining scan budget required to start a design attempt. |
| `SCANMON_SCAN_JOB_TIMEOUT_S` | `180` | Overall wall-clock timeout in seconds for a scan job. |
| `SCANMON_DAILY_BUDGET_USD` | `2.50` | Daily spend ceiling in USD enforced by the cost ledger. |
| `SCANMON_DAILY_NOVEL_SCAN_CAP` | `12` | Per-player daily cap on novel species scans. |
| `SCANMON_DB_BACKEND` | `sqlite` | Storage backend (`sqlite` or `postgres`). |
| `SCANMON_DATABASE_URL` | unset | PostgreSQL connection string when `SCANMON_DB_BACKEND=postgres`. |
| `SCANMON_DB_PATH` | `data/scanmon.sqlite3` | Local SQLite path when `SCANMON_DB_BACKEND=sqlite`. |
| `SCANMON_BLOB_BACKEND` | `local` | Asset blob backend (`local` or `s3`). |
| `SCANMON_BLOB_DIR` | `data/blobs` | Local content-addressed JSON blob directory. |
| `SCANMON_S3_BUCKET` | unset | Bucket name when `SCANMON_BLOB_BACKEND=s3` (compatible with Supabase Storage S3 and Cloudflare R2). |
| `SCANMON_S3_PREFIX` | `scanmon` | Key prefix for S3 blob storage. |
| `SCANMON_S3_ENDPOINT_URL` | unset | Custom S3 endpoint URL. |
| `SCANMON_S3_REGION` | `auto` | S3 region name. |
| `SCANMON_SHELLS_DIR` | `services/scanmon-gateway/data/shells` | Directory for runtime-synthesized `.glb` species shells. |
| `SCANMON_ASYNC_SHELL_SYNTHESIS` | `1` | Enable background Blender shell synthesis worker (`0` disables). |
| `SCANMON_HOST` | `127.0.0.1` | Server bind address. |
| `SCANMON_PORT` | `8787` | Server listen port. |
| `SCANMON_ALLOW_LAN` | `0` | Set to `1` with `SCANMON_LAN_TOKEN` to accept LAN requests. |
| `SCANMON_LAN_TOKEN` | unset | Bearer token required when `SCANMON_ALLOW_LAN=1`. |
| `SCANMON_REQUIRE_EXACT_784` | `1` | Require `784x784` uploads (`0` relaxes check for custom clients). |

## Hosted database and Supabase setup

### 1. Provision Postgres 16 + pgvector

1. Create a Supabase project in the Supabase dashboard.
2. Apply the core schema migration in the SQL Editor or via `psql`:
   - `services/scanmon-gateway/migrations/001_postgres_supabase.sql`
   - Enables `pgcrypto` and `vector`, creates all core domain, discovery index, shell, room, and match tables with HNSW vector indexes, and enables Row Level Security on every table.
3. Apply the public hatch wall migration:
   - `supabase/migrations/20261210000001_hatch_wall_and_lookup.sql`
   - Creates `public.hatch_wall`, enforces display-text-only columns, enables RLS with a `SELECT`-only policy for `anon`, revokes all write and `TRUNCATE` privileges from `PUBLIC`, `anon`, and `authenticated`, and adds `hatch_wall` to the `supabase_realtime` publication.
4. Set the gateway environment variables (never commit credentials):

```bash
export SCANMON_DB_BACKEND="postgres"
export SCANMON_DATABASE_URL="postgresql://postgres.<project-ref>:<password>@<host>:5432/postgres"
```

### 2. Deploy the Supabase Edge Functions

Link your project and deploy both Edge Functions with the Supabase CLI:

```bash
supabase login
supabase link --project-ref <your-project-ref>
supabase functions deploy species-lookup --no-verify-jwt
supabase functions deploy hatch-wall-feed --no-verify-jwt
```

Endpoints once deployed:

- `GET` or `POST` `https://<project-ref>.supabase.co/functions/v1/species-lookup`: Query the shared species catalog by `species_id`, `object_archetype_key`, `material`, or `q`.
- `GET` `https://<project-ref>.supabase.co/functions/v1/hatch-wall-feed?limit=30`: Fetch recent public hatches with rarity and first-discovery counts.

### 3. Deploy the gateway to Fly.io (optional)

The gateway includes `services/scanmon-gateway/Dockerfile` and `services/scanmon-gateway/fly.toml` configured with `min_machines_running = 1` and `auto_stop_machines = "off"` so active WebSocket Fireteam rooms stay warm:

```bash
fly auth login
fly apps create scanmon-gateway
fly secrets set \
  SCANMON_DB_BACKEND="postgres" \
  SCANMON_DATABASE_URL="postgresql://..." \
  SCANMON_LAN_TOKEN="$(openssl rand -hex 24)" \
  ANTHROPIC_API_KEY="sk-ant-..." \
  SCANMON_VISION_PROVIDER="anthropic"
fly deploy \
  --config services/scanmon-gateway/fly.toml \
  --dockerfile services/scanmon-gateway/Dockerfile
```

Verify the deployment:

```bash
curl -fsS https://scanmon-gateway.fly.dev/health
```
