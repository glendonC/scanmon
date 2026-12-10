<img src="web/mascot.png" width="84" alt="SCANMON mascot" />

# SCANMON

**Scan anything into a Pokémon.**

Point your laptop or phone camera at anything on your desk (a ceramic mug, a skateboard, a pair of headphones, a desk lamp) and hatch it into a playable 3D creature whose shape, material, stats, and moves come straight from the object itself.

```text
[ Camera ] -> [ Vision + Blueprint ] -> [ 3D Creature Reveal ] -> [ Shared City World ]
```

## What you do

- **Scan anything, hatch a creature**: Every scanned object becomes a 3D creature built around the object as its actual body. Known kinds match fast; unseen objects design a brand-new species and synthesize a custom 3D shell.
- **Battle, evolve, and explore**: Deploy a 1 to 3 creature squad, chain elemental reactions, evolve creatures across three physical stages, and hop across 15 stylized global cities through walk-through 3D portals.
- **Play together in one room**: Spin up a shared room on LAN or the web, drop a scannable QR code on screen for friends on phones (`/join/{code}`), play Plaza Ball, duel 1v1, or rally against 12 m everyday-object Kaiju bosses.
- **Privacy first**: Raw photos are never saved to disk or the database.

## Quick start

### 1. Start the server

Runs offline out of the box with local SQLite and a deterministic fixture provider (no API keys needed):

```bash
cd services/scanmon-gateway
uv run scanmon-gateway
```

Want a shared room with a QR code for phones?

```bash
./tools/start_lan_room.sh
```

### 2. Launch the game

```bash
/opt/homebrew/bin/godot --path client/godot-app
```

**Controls**: `WASD` move, mouse or trackpad orbit, `1-3` squad slots, `LMB` / `J` attack, `Q` recall, `E` burst, `Space` dodge, `F` interact or duel, `B` Kaiju raid, `K` species tree, `M` world atlas, `G` switch city, `P` photo mode.

## Repo layout

- `client/godot-app`: Godot 4.7 game (3D creature assembly, 15 cities, combat, audio, UI, iOS capture plugin)
- `services/scanmon-gateway`: FastAPI server (photo scanning, species growth, WebSocket rooms, `/join/{code}` phone companion)
- `supabase`: Supabase config, public read-only hatch wall migration with RLS + Realtime, and Edge Functions (`species-lookup`, `hatch-wall-feed`)
- `web`: Single-viewport static landing and download page with gameplay reel and optional Supabase live feed
- `schemas`: Shared JSON contracts for readings, blueprints, abilities, species, and world chunks
- `tools`: Verification gate, LAN launcher, Blender creature and world builders, visual QA captures
- `docs`: [Architecture](docs/architecture.md) and [Setup guide](docs/setup.md)

## Checks

Run the full cross-system verification gate:

```bash
./tools/verify_all.sh
```

Or run the server tests on their own:

```bash
cd services/scanmon-gateway && uv run pytest -q
```
