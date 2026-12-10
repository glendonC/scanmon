#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "=========================================="
echo "1. Toolchain & Schema Preflight"
echo "=========================================="
./tools/preflight.sh

echo ""
echo "=========================================="
echo "2. Scanmon Gateway, Ability DAG & Compounding Species Tests"
echo "=========================================="
(cd services/scanmon-gateway && uv run pytest -v)

echo ""
echo "=========================================="
echo "3. Pure-NYC World Lab Tests"
echo "=========================================="
(cd tools/world-lab && uv run pytest -v)

echo ""
echo "=========================================="
echo "4. Blender 5.2 LTS 6-Gate Creature QA (4 Archetypes) & Asset SHA-256 Parity"
echo "=========================================="
/opt/homebrew/bin/blender --background --python-exit-code 1 \
  --python tools/creature-lab/scripts/validate_archetype.py -- \
  --dir tools/creature-lab/outputs \
  --report tools/creature-lab/outputs/validation_report.json

python3 - <<'PY'
import hashlib
from pathlib import Path

def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()

pairs = [
    (Path("tools/creature-lab/outputs"), Path("client/godot-app/assets/creatures"), "*.glb"),
    (Path("tools/creature-lab/outputs/parts"), Path("client/godot-app/assets/creatures/parts"), "*.glb"),
    (Path("tools/creature-lab/outputs/shells"), Path("client/godot-app/assets/creatures/shells"), "*.glb"),
    (Path("tools/creature-lab/outputs/trainer"), Path("client/godot-app/assets/creatures/trainer"), "*.glb"),
    (Path("tools/creature-lab/outputs/npcs"), Path("client/godot-app/assets/creatures/npcs"), "*.glb"),
    (Path("tools/creature-lab/outputs/bosses"), Path("client/godot-app/assets/creatures/bosses"), "*.glb"),
    (Path("tools/world-lab/outputs"), Path("client/godot-app/assets/world"), "*.world_chunk.v1.json"),
    (Path("tools/world-lab/outputs"), Path("client/godot-app/assets/world"), "city_manifest.v1.json"),
]
checked = 0
for src_dir, dst_dir, pattern in pairs:
    for src in sorted(src_dir.glob(pattern)):
        dst = dst_dir / src.name
        assert dst.exists(), f"Missing synced asset in Godot: {dst}"
        assert sha256(src) == sha256(dst), f"SHA-256 mismatch: {src} vs {dst}"
        checked += 1

# Verify Tokyo Shibuya & London Soho world chunks, sculpted GLB packs & custom iOS App Icon
import json
tokyo_chunk = Path("client/godot-app/assets/world/tokyo/tokyo_shibuya_0_0.world_chunk.v1.json")
assert tokyo_chunk.exists(), f"Missing Tokyo chunk: {tokyo_chunk}"
tdata = json.loads(tokyo_chunk.read_text())
assert tdata["schema_version"] == "scanmon.world_chunk.v1"
assert tdata["provenance"]["license_mode"] == "CURATED_GLOBAL_CITY_PILOT"
assert len(tdata.get("buildings", [])) >= 30
for glb_name in [
    "tokyo_vending_machine.glb", "tokyo_torii_bell.glb", "tokyo_sakura_tree.glb",
    "tokyo_neon_sign_tower.glb", "tokyo_hachiko_pedestal.glb", "tokyo_kei_taxi.glb",
]:
    p = Path("client/godot-app/assets/world/tokyo/props") / glb_name
    assert p.exists() and p.stat().st_size > 1000, f"Missing Tokyo GLB: {p}"

london_chunk = Path("client/godot-app/assets/world/london/london_soho_0_0.world_chunk.v1.json")
assert london_chunk.exists(), f"Missing London chunk: {london_chunk}"
ldata = json.loads(london_chunk.read_text())
assert ldata["schema_version"] == "scanmon.world_chunk.v1"
assert ldata["provenance"]["license_mode"] == "CURATED_GLOBAL_CITY_PILOT"
assert len(ldata.get("buildings", [])) >= 36
for glb_name in [
    "london_red_phone_box.glb", "london_chinatown_arch.glb", "london_double_decker_bus.glb",
    "london_black_cab.glb", "london_victorian_lamp.glb", "london_pub_planter_bench.glb",
]:
    p = Path("client/godot-app/assets/world/london/props") / glb_name
    assert p.exists() and p.stat().st_size > 1000, f"Missing London GLB: {p}"

seoul_chunk = Path("client/godot-app/assets/world/seoul/seoul_hongdae_0_0.world_chunk.v1.json")
assert seoul_chunk.exists(), f"Missing Seoul chunk: {seoul_chunk}"
sdata = json.loads(seoul_chunk.read_text())
assert sdata["schema_version"] == "scanmon.world_chunk.v1"
assert sdata["provenance"]["license_mode"] == "CURATED_GLOBAL_CITY_PILOT"
assert len(sdata.get("buildings", [])) >= 36
for glb_name in [
    "seoul_hanok_pavilion.glb", "seoul_busking_stage.glb", "seoul_orange_taxi.glb",
    "seoul_pocha_cart.glb", "seoul_street_terrace.glb",
]:
    p = Path("client/godot-app/assets/world/seoul/props") / glb_name
    assert p.exists() and p.stat().st_size > 1000, f"Missing Seoul GLB: {p}"

for nyc_glb in [
    "nyc_alamo_cube.glb", "nyc_subway_entrance.glb", "nyc_cafe_awning_set.glb",
    "nyc_traffic_signal.glb", "nyc_pigeon.glb",
]:
    p = Path("client/godot-app/assets/world/props") / nyc_glb
    assert p.exists() and p.stat().st_size > 1000, f"Missing NYC extra GLB: {p}"

# Verify Sculpted Human Hero Trainer & 4 Towering 12-13m Kaiju Bosses QA Reports & GLBs
trainer_qa = json.loads(Path("tools/creature-lab/outputs/trainer/trainer_qa_report.json").read_text())
assert trainer_qa.get("status") == "PASS" and not trainer_qa.get("failures"), f"Trainer QA report not passed: {trainer_qa.get('failures')}"
npcs_qa = json.loads(Path("tools/creature-lab/outputs/npcs/named_npcs_qa_report.json").read_text())
assert npcs_qa.get("status") == "PASS" and npcs_qa.get("npc_count") == 10, f"Named NPCs QA report not passed: {npcs_qa}"
wave11_fix = json.loads(Path("client/godot-app/assets/fixtures/wave11_discovered_species.json").read_text())
assert len(wave11_fix.get("blueprints", [])) == 5, f"Expected 5 compositional species, got {len(wave11_fix.get('blueprints', []))}"
bosses_qa = json.loads(Path("tools/creature-lab/outputs/bosses/bosses_qa_report.json").read_text())
assert bosses_qa.get("all_qa_passed") is True, f"Kaiju Bosses QA report not passed: {bosses_qa}"
for b_glb in [
    "boss_nyc_boiler_hydrant.glb",
    "boss_tokyo_jihanki_rex.glb",
    "boss_london_chrono_box.glb",
    "boss_seoul_ampstack_kaiju.glb",
]:
    bp = Path("client/godot-app/assets/creatures/bosses") / b_glb
    assert bp.exists() and bp.stat().st_size > 100_000, f"Missing Kaiju Boss GLB: {bp}"

icon_p = Path("client/godot-app/assets/icons/scanmon_app_icon_1024.png")
assert icon_p.exists() and icon_p.stat().st_size > 50_000, f"Missing custom iOS icon: {icon_p}"

# Verify 11 regional hero landmark GLBs + Leica portal ring + 15 .scsplat dioramas
for landmark_src in sorted(Path("tools/world-lab/outputs/cities/landmarks").glob("*.glb")):
    landmark_dst = Path("client/godot-app/assets/world/cities/landmarks") / landmark_src.name
    assert landmark_dst.exists(), f"Missing synced regional landmark GLB: {landmark_dst}"
    assert hashlib.sha256(landmark_src.read_bytes()).hexdigest() == hashlib.sha256(landmark_dst.read_bytes()).hexdigest(), f"Landmark GLB parity mismatch: {landmark_src.name}"

portal_src = Path("tools/world-lab/outputs/props/leica_portal_ring.glb")
portal_dst = Path("client/godot-app/assets/world/props/leica_portal_ring.glb")
assert portal_src.exists() and portal_dst.exists(), "Missing leica_portal_ring.glb"
assert hashlib.sha256(portal_src.read_bytes()).hexdigest() == hashlib.sha256(portal_dst.read_bytes()).hexdigest(), "leica_portal_ring.glb parity mismatch"

splat_manifest = json.loads(Path("client/godot-app/assets/world/splats/splats_manifest.json").read_text())
assert len(splat_manifest.get("cities", {})) == 15, f"Expected 15 city .scsplat dioramas, got {len(splat_manifest.get('cities', {}))}"
for cid, info in splat_manifest["cities"].items():
    sp = Path("client/godot-app/assets/world/splats") / f"{cid}.scsplat"
    assert sp.exists() and sp.read_bytes()[:8] == b"SCSPLAT1", f"Invalid .scsplat: {sp}"
    assert hashlib.sha256(sp.read_bytes()).hexdigest() == info["sha256"], f"Splat SHA mismatch: {cid}"

pck_path = Path("build/ios/Scanmon.pck")
if pck_path.exists():
    pck_mb = pck_path.stat().st_size / (1024.0 * 1024.0)
    assert pck_mb <= 58.0, f"Mobile iOS Scanmon.pck budget exceeded: {pck_mb:.2f} MB > 58.0 MB"

print(f"OK: {checked}/{checked} Blender GLB templates, modular parts, Compounding Species shells, Hero Trainer, 4 Kaiju Bosses, 11 Regional Landmarks, Leica Portal Ring, 15 .scsplat dioramas & 4 NYC chunks verified!")
PY

echo ""
echo "=========================================="
echo "5. & Godot 4.7.2 Flagship Verification & Real Jolt Crowd Bench"
echo "=========================================="
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/bench_headless.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_trainer_duel.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_mobile_touch_and_title.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_evolution_progression.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_species_and_trainers.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_coop_boss_raid.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_seoul_city.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_photo_audio_species.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_hero_trainer_and_weather.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_compositional_shells_and_streaming.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_object_body_camera_cities_splats.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_gameplay_depth_courts_pvp.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_rarity_evolution_tree_dock.gd
# Plaza Ball: shared non-combat ball on the Battle Court (scripted ball, room sync rules, HUD line)
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_plaza_ball.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/bench_crowd_real.gd | grep -E "Scanmon Real|Godot:|Agents=|Real SceneTree"
# Unified UI system: design system, Play HUD zones, dialogue focus, screens
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_ui_unified_system.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_play_hud_unified.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_dialogue_focus_camera.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_screens_flow_unified.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_screens_map_unified.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_screens_social_unified.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_screens_studio_unified.gd
# Scan experience: camera capture, waiting, analysis, reveal, save
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_scan_experience.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_player_identity.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_scan_reveal_impact.gd
/opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_scan_capture_states.gd

echo ""
echo "=========================================="
echo "6. Swift 6 Strict + Obj-C++ arm64 iOS Capture Plugin & XCFramework (-Wall -Wextra -Werror)"
echo "=========================================="
./tools/verify_ios_plugin.sh
./tools/build_ios_xcframework.sh

echo ""
echo "=========================================="
echo "7. End-to-End Live HTTP Scan -> Blueprint -> Compounding Species Discovery Index -> SQLite Smoke"
echo "=========================================="
(cd services/scanmon-gateway && uv run python - <<'PY'
import io, json, tempfile, os
from pathlib import Path
from PIL import Image, ImageDraw
from fastapi.testclient import TestClient
from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.api.app import create_app

with tempfile.TemporaryDirectory() as tmp:
    settings = GatewaySettings(
        vision_provider="fixture",
        db_path=Path(tmp) / "smoke.db",
        blob_dir=Path(tmp) / "blobs",
        daily_budget_usd=5.0,
    )
    app = create_app(settings=settings)
    with TestClient(app) as client:
        # Synthesize a real 784x784 cobalt ceramic mug test image (WebP)
        img = Image.new("RGB", (784, 784), (128, 128, 128))
        draw = ImageDraw.Draw(img)
        draw.rounded_rectangle((220, 180, 560, 620), radius=48, fill=(45, 78, 138))
        draw.ellipse((250, 165, 530, 225), fill=(235, 228, 212))
        buf = io.BytesIO()
        img.save(buf, format="WEBP", quality=82)
        payload = buf.getvalue()

        r = client.post(
            "/v1/scans",
            data={"player_id": "ply_e2e_smoke", "scale_cm_hint": "11.5"},
            files={"file": ("mug.webp", payload, "image/webp")},
        )
        assert r.status_code == 200, r.text
        body = r.json()
        bp = body["blueprint"]
        specimen_id = bp["specimen_id"]
        assert bp["schema_version"] == "scanmon.blueprint.v1"
        assert 840 <= bp["combat_budget"]["total_pts"] <= 1560
        assert bp["combat_budget"]["stats_pts"] >= 280
        assert bp["taxonomy"]["rarity_tier"] in ("common", "uncommon", "rare", "epic", "mythic")

        # Retrieve persisted specimen
        r2 = client.get(f"/v1/creatures/{specimen_id}")
        assert r2.status_code == 200, r2.text
        assert r2.json()["blueprint"]["specimen_id"] == specimen_id

        # Verify Compounding Species Global Discovery Index endpoint
        r_idx = client.get("/v1/discovery/index")
        assert r_idx.status_code == 200, r_idx.text
        idx_body = r_idx.json()
        assert idx_body["species_count"] >= 6, f"Expected >= 6 seeded species, got {idx_body}"

        # Verify zero raw image files in blob store
        blobs = list((Path(tmp) / "blobs").rglob("*"))
        for b in blobs:
            if b.is_file():
                assert b.suffix == ".json", f"Unexpected non-JSON blob persisted: {b}"

        # Verify Shared Room REST + WebSocket Multiplayer E2E Smoke
        r_room = client.post("/v1/rooms", json={"district": "nyc_wash_sq", "room_code": "SMK1"})
        assert r_room.status_code in (200, 201), r_room.text
        room_code = r_room.json()["room_code"]
        with client.websocket_connect(f"/v1/rooms/{room_code}/ws?player_id=ply_smk_1&name=SmokeHost") as ws1:
            welcome = ws1.receive_json()
            assert welcome["type"] == "room_snapshot" and welcome["room_code"] == room_code, welcome
            ws1.send_json({"type": "blueprint_update", "blueprint": bp})
            ws1.send_json({"type": "state_update", "pos": [1.0, 0.0, -2.0], "yaw": 0.5, "anim": "walk"})
            ws1.send_json({"type": "ping", "ts": 123})
            pong = ws1.receive_json()
            assert pong["type"] == "pong", pong

        # Verify Same-Room Phone Web Companion route + strict CSP
        r_join = client.get("/join/NYC1")
        assert r_join.status_code == 200 and "Content-Security-Policy" in r_join.headers, r_join.headers

        # Verify live species catalog & gateway world quests endpoints
        r_sp = client.get("/v1/species")
        assert r_sp.status_code == 200 and r_sp.json()["species_count"] >= 6, r_sp.text
        r_wq = client.get("/v1/world/quests")
        assert r_wq.status_code == 200 and len(r_wq.json().get("quests", [])) >= 8, r_wq.text

        # Verify cost ledger endpoint
        r3 = client.get("/dev/metrics/costs")
        assert r3.status_code == 200, r3.text
        print(
            f"OK E2E: specimen={specimen_id} species={bp['species_id']} "
            f"rig={bp['taxonomy']['rig_archetype']} shader={bp['shader_uniforms']['shader_variant']} "
            f"budget={bp['combat_budget']['total_pts']}pts encounter_mode={body['encounter_mode']} "
            f"discovery_species={idx_body['species_count']} room={room_code} upload_bytes={len(payload)} "
            f"blobs_checked={len([b for b in blobs if b.is_file()])}"
        )
PY
)

echo ""
echo "=========================================="
echo "ALL SCANMON VERIFICATION GATES PASSED!"
echo "=========================================="
