# SCANMON Architecture

SCANMON is split into a real-time Godot 4.7 game client (`client/godot-app`), a Python FastAPI gateway (`services/scanmon-gateway`), shared JSON contracts (`schemas/`), and an optional Supabase cloud layer (`supabase/`).

## End-to-end scan path

1. **Camera capture (`client/godot-app/ui/scan_screen.gd`, `platform/platform_bridge.gd`)**: The game monitors the live camera feed for a steady, lit object, transitions through `SEARCHING -> FOUND -> LOCKING -> CAPTURED -> HANDOFF`, resizes the frame to `784x784` WebP (capped at `256 KiB`), and hands the frozen photo into the emergence screen while uploading to the gateway.
2. **Polled scan job (`services/scanmon-gateway/src/scanmon_gateway/api/app.py`)**: `POST /v1/scans` validates the image, checks per-player daily scan caps and the daily spend ceiling, and runs the scan pipeline while exposing live stage progress, streamed object facts, and early species previews through `GET /v1/scans/{job_id}`. Raw photos are held in memory only during analysis and are never written to disk or stored in the database.
3. **Vision reading (`providers/anthropic_claude.py`, `providers/deterministic_fixture.py`)**: The vision provider reads the photo into a structured `physical_ir.v1` record (material family, silhouette, color palette, craftsmanship/rarity axes, safety verdict, and known-species candidate). Offline and test runs use the deterministic fixture provider with zero network calls.
4. **Species matching and growth (`domain/species_growth.py`, `providers/opus_genesis.py`, `domain/shell_worker.py`)**: Known objects match directly against the in-memory and persisted species index (`global_discovery_index` and `species_templates`) for fast hatches. Unseen object archetypes enter first-discovery genesis, designing a new species template and queueing asynchronous Blender 3D shell synthesis (`GET /v1/shells/{sha256}.glb`) so the player gets a playable creature immediately and receives its bespoke shell hot-swapped in the world.
5. **Deterministic blueprint compilation (`domain/compiler.py`, `domain/ability_validator.py`, `domain/reaction_graph.py`)**: The compiler turns the physical reading and matched species into a validated `creature_blueprint.v1` with bounded integer combat budgets (`840` to `1560` points across rarity tiers) and approved integer ability DAGs.
6. **Reveal and 3D world assembly (`ui/emergence_screen.gd`, `ui/scan_reveal_stage.gd`, `creatures/pipeline3b_assembler.gd`)**: The client paces the reveal by rarity, assembles the creature's object-chassis mesh, face archetype, limb kit, shader uniforms, and synthesized voice timbre, saves the specimen to `sim_core/progression_store.gd`, notifies the shared room, and places the player in the 3D city with the new creature leading.

## Server components (`services/scanmon-gateway`)

- **`api/`**:
  - `app.py` and `main.py`: FastAPI application factory, `/health`, `/v1/scans`, `/v1/scans/{job_id}`, `/v1/creatures/{specimen_id}`, `/v1/discovery/index`, `/v1/species`, `/v1/shells/{sha256}.glb`, `/v1/world/quests`, and `/dev/metrics/costs`.
  - `rooms.py`, `rooms_models.py`, `rooms_boss.py`, `rooms_pvp.py`: Room-authoritative multiplayer state over REST and WebSocket (`/v1/rooms/{code}/ws`), syncing peer transforms, hatched creatures, co-op kaiju boss weakpoints and milestones, 1v1 PvP matches, and Plaza Ball physics.
  - `join_web.py` and `static/companion/`: Zero-external-dependency phone web companion served at `/join/{code}` with strict Content-Security-Policy nonces so players in the same room can scan objects from a phone browser and push creatures into the shared city.
- **`domain/`**: Pydantic models, CIELAB color math, rarity and 3-stage evolution taxonomy, deterministic blueprint compiler, integer ability validator and executor, elemental reaction graph, species growth engine, world quest content, and async shell worker.
- **`storage/`**: Repository boundary supporting local SQLite (`sqlite_repo.py`, `growth_repo.py`, `blob_store.py`) as the zero-config default, plus PostgreSQL with `pgvector` (`postgres_repo.py`) and S3-compatible object storage (`s3_blob_store.py`).
- **`providers/`**: Vision provider interface (`base.py`), offline fixture provider (`deterministic_fixture.py`), streaming Claude vision and enrichment client (`anthropic_claude.py`), and streaming first-discovery species designer (`opus_genesis.py`).

## Cloud data and Edge Functions (`supabase/`)

- **Schema and Row Level Security**: `services/scanmon-gateway/migrations/001_postgres_supabase.sql` provisions the core Postgres 16 + `pgvector` schema with HNSW indexes and RLS enabled on all tables. `supabase/migrations/20261210000001_hatch_wall_and_lookup.sql` adds the public read-only `hatch_wall` table (strictly display text only, no photos or player IDs), grants `SELECT` only to `anon`, and registers it on `supabase_realtime`.
- **Edge Functions**:
  - `supabase/functions/species-lookup/index.ts`: Public catalog and archetype lookup endpoint querying `species_templates` directly at the edge by `species_id`, `object_archetype_key`, `material`, or search query.
  - `supabase/functions/hatch-wall-feed/index.ts`: Public read-only live hatch feed and rarity/first-discovery summary endpoint querying `hatch_wall` for projector displays and companion pages alongside Supabase Realtime subscriptions.

## Game client components (`client/godot-app`)

- **`platform/` and `ios-plugin/`**: Platform capture bridge (`platform_bridge.gd`) and native Swift 6 / Objective-C++ Godot GDExtension (`ScanmonCapturePlugin.xcframework`) for iOS camera capture and haptics.
- **`sim_core/`**: Client-side parity implementations of the integer ability executor (`ability_dag_executor.gd`) and elemental reaction graph (`reaction_graph.gd`), plus persistent progression (`progression_store.gd`) and field quests (`quest_store.gd`).
- **`creatures/`**: Modular `object_chassis` assembly (`pipeline3b_assembler.gd`), procedural locomotion and expression driver (`creature_rig_driver.gd`), materialization shader driver, 3D evolution stage meshes, portrait renderer, and Lumi companion.
- **`world/`**: Multi-city chunk loaders and builders (NYC, Tokyo Shibuya, London Soho, Seoul Hongdae, and regional cities), 3D Gaussian splat portal renderer (`gaussian_splat_renderer.gd`), floating world disc atlas, painterly sky and caustic water shaders, NPC trainers, reactive pedestrian crowds, battle courts, and pooled combat VFX.
- **`combat/`**: Third-person creature and trainer controllers, wild/rival and 3-creature squad AI, 1v1 to 3v3 trainer duels, co-op kaiju boss raids, community events, and room PvP coordination.
- **`net/`**: WebSocket room client (`room_sync_client.gd`) and remote peer avatars (`remote_peer_avatar.gd`).
- **`ui/`**: Unified `ScanmonDS` design system (`design_system.gd`), 5-zone Play HUD (`hud.gd`), scan and emergence flow (`scan_screen.gd`, `emergence_screen.gd`, `scan_reveal_stage.gd`, `scan_capture_handoff.gd`), 3D creature studio, species tree overlay, tactical map, photo mode, NPC dialogue, and fireteam lobby.
- **`scenes/`**: Main scene (`main.tscn`) and scene coordinators (`main_controller.gd`, `combat_encounter_coordinator.gd`, `room_multiplayer_coordinator.gd`, `world_city_coordinator.gd`).

## Shared rooms and multiplayer flow

Live room traffic stays on the gateway's WebSocket server (`RoomManager`) for sub-second movement, combat, raid weakpoint, and Plaza Ball updates. Each client install generates and persists its own player ID so multiple laptops and phone companions can join the same 4-character room code (`NYC1`, etc.). When configured with Supabase Postgres, multiple gateways share one species collection while public projector walls read from `hatch_wall` via Supabase Realtime and `hatch-wall-feed`.
