"""End-to-End Verification: 2-Client WebSocket Fireteam, Live PvP Duel, Phone Companion Scan Broadcast & Cloud Readiness.

Verifies every requirement of
  1. Real 2-client WebSocket multiplayer (room creation, join snapshot, movement/trainer sync)
  2. Full server-authoritative Live PvP Duel over 2 live WebSockets
     (pvp_challenge_send -> pvp_challenge_respond -> pvp_match_started -> pvp_attack_event -> KO -> pvp_match_ended)
  3. Phone Companion `/join/{code}` route (strict CSP + HTML) + live 784x784 WebP scan via `/v1/scans`
     followed by live blueprint broadcast received by BOTH desktop WebSocket clients!
  4. Cloud / Supabase / Fly.io deployment readiness:
     - Repository Protocol boundary (`storage/repository.py`) preserves SQLite default & validates Postgres config
     - `migrations/001_postgres_supabase.sql` DDL + zero-raw-image privacy invariants
     - `Dockerfile` non-root + healthcheck + WebSocket uvicorn startup
     - `fly.toml` valid TOML + WebSocket /health check config
"""

from __future__ import annotations

import io
import tomllib
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from PIL import Image, ImageDraw

from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import GATEWAY_ROOT, GatewaySettings
from scanmon_gateway.storage.blob_store import ContentAddressedBlobStore
from scanmon_gateway.storage.repository import (
    DomainRepository,
    GrowthRepositoryProtocol,
    build_repositories,
)


def _synthesize_784_webp(fill_rgb: tuple[int, int, int] = (52, 86, 148)) -> bytes:
    img = Image.new("RGB", (784, 784), (128, 128, 128))
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle((210, 170, 574, 630), radius=48, fill=fill_rgb)
    draw.ellipse((248, 155, 536, 220), fill=(238, 232, 218))
    buf = io.BytesIO()
    img.save(buf, format="WEBP", quality=82)
    return buf.getvalue()


def _recv_until_type(ws, expected_type: str, max_msgs: int = 16) -> dict:
    seen: list[str] = []
    for _ in range(max_msgs):
        msg = ws.receive_json()
        mtype = str(msg.get("type", ""))
        seen.append(mtype)
        if mtype == expected_type:
            return msg
    raise AssertionError(f"Did not receive {expected_type!r} within {max_msgs} messages; saw {seen}")


def test_e2e_two_client_ws_pvp_duel_and_phone_companion_scan_broadcast(tmp_path: Path) -> None:
    settings = GatewaySettings(
        vision_provider="fixture",
        db_path=tmp_path / "fireteam_e2e.db",
        blob_dir=tmp_path / "blobs",
        daily_budget_usd=5.0,
        async_shell_synthesis=False,
    )
    app = create_app(settings=settings)

    with TestClient(app) as client:
        # 0. Verify both /health and /v1/health work cleanly for Fly.io & local clients
        r_h = client.get("/health")
        assert r_h.status_code == 200 and r_h.json()["status"] == "ok"
        assert r_h.json()["db_backend"] == "sqlite"

        # 1. Create a 4-letter Fireteam room (`FRT1`)
        r_room = client.post("/v1/rooms", json={"district": "nyc_wash_sq", "room_code": "FRT1"})
        assert r_room.status_code in (200, 201), r_room.text
        room_code = r_room.json()["room_code"]
        assert room_code == "FRT1"

        # 2. Connect TWO live WebSocket clients (Host & Friend)
        with client.websocket_connect(
            f"/v1/rooms/{room_code}/ws?player_id=ply_host&player_name=Glendon"
        ) as ws_host:
            snap_host = ws_host.receive_json()
            assert snap_host["type"] == "room_snapshot"
            assert snap_host["room_code"] == "FRT1"

            with client.websocket_connect(
                f"/v1/rooms/{room_code}/ws?player_id=ply_friend&player_name=Maya"
            ) as ws_friend:
                snap_friend = ws_friend.receive_json()
                assert snap_friend["type"] == "room_snapshot"
                assert len(snap_friend["peers"]) == 1
                assert snap_friend["peers"][0]["player_id"] == "ply_host"

                # Host sees Maya join
                joined = _recv_until_type(ws_host, "peer_joined")
                assert joined["peer"]["player_id"] == "ply_friend"
                assert joined["peer"]["player_name"] == "Maya"

                # Movement sync from Friend -> Host
                ws_friend.send_json(
                    {"type": "state_update", "pos": [4.5, 0.05, -6.2], "yaw": 1.25, "anim": "walk"}
                )
                peer_st = _recv_until_type(ws_host, "peer_state")
                assert peer_st["player_id"] == "ply_friend"
                assert abs(peer_st["pos"][0] - 4.5) < 0.01

                # 3. Full Live Server-Authoritative PvP Duel over both WebSockets
                ws_host.send_json(
                    {
                        "type": "pvp_challenge_send",
                        "target_player_id": "ply_friend",
                        "city_id": "nyc_manhattan_lower",
                        "court_center": [0.0, 0.0, 12.0],
                        "court_radius_m": 9.5,
                    }
                )
                ch_host = _recv_until_type(ws_host, "pvp_challenge_received")
                ch_friend = _recv_until_type(ws_friend, "pvp_challenge_received")
                challenge_id = ch_friend["challenge_id"]
                assert ch_host["challenge_id"] == challenge_id

                # Friend accepts challenge -> match starts on both clients
                ws_friend.send_json(
                    {
                        "type": "pvp_challenge_respond",
                        "challenge_id": challenge_id,
                        "accept": True,
                    }
                )
                started_host = _recv_until_type(ws_host, "pvp_match_started")
                started_friend = _recv_until_type(ws_friend, "pvp_match_started")
                match_id = started_host["match"]["match_id"]
                assert started_friend["match"]["match_id"] == match_id

                # Exchange authoritative PvP strikes until KO (4 hits @ 38 dmg >= 120 HP, fits natural 4/s burst)
                match_ended = None
                for turn in range(8):
                    attacker_ws = ws_host if (turn % 2 == 0) else ws_friend
                    attacker_ws.send_json(
                        {
                            "type": "pvp_attack_event",
                            "match_id": match_id,
                            "damage": 38,
                            "poise_damage": 34,
                            "channel": "Thermal" if (turn % 2 == 0) else "Electric",
                            "ability_name": "Kiln Surge" if (turn % 2 == 0) else "Arc Lance",
                            "primitive": "Impulse",
                        }
                    )
                    st_h = _recv_until_type(ws_host, "pvp_match_state")
                    st_f = _recv_until_type(ws_friend, "pvp_match_state")
                    assert st_h["match"]["match_id"] == match_id
                    assert st_f["match"]["match_id"] == match_id

                    fa_hp = st_h["match"]["fighter_a"]["hp"]
                    fb_hp = st_h["match"]["fighter_b"]["hp"]
                    if fa_hp <= 0 or fb_hp <= 0:
                        end_h = _recv_until_type(ws_host, "pvp_match_ended")
                        end_f = _recv_until_type(ws_friend, "pvp_match_ended")
                        assert end_h["winner_id"] == end_f["winner_id"]
                        assert len(end_h["leaderboard"]) >= 2
                        match_ended = end_h
                        break

                assert match_ended is not None, "Expected live PvP match to reach authoritative KO"

                # 4. Phone Companion `/join/FRT1` Web Page + Live Object Scan Broadcast!
                r_join = client.get(f"/join/{room_code}")
                assert r_join.status_code == 200
                assert "Content-Security-Policy" in r_join.headers
                assert "FRT1" in r_join.text

                # Phone uploads a real 784x784 WebP object photo to /v1/scans
                webp_bytes = _synthesize_784_webp((192, 88, 56))
                r_scan = client.post(
                    "/v1/scans",
                    data={"player_id": "ply_phone_cam", "scale_cm_hint": "12.0"},
                    files={"file": ("ceramic_mug.webp", webp_bytes, "image/webp")},
                )
                assert r_scan.status_code == 200, r_scan.text
                hatched_bp = r_scan.json()["blueprint"]
                assert hatched_bp["schema_version"] == "scanmon.blueprint.v1"

                # Phone companion connects to room WS and broadcasts newly hatched creature!
                with client.websocket_connect(
                    f"/v1/rooms/{room_code}/ws?player_id=ply_phone_cam&player_name=PhoneCam"
                ) as ws_phone:
                    snap_phone = ws_phone.receive_json()
                    assert snap_phone["type"] == "room_snapshot"
                    _recv_until_type(ws_host, "peer_joined")
                    _recv_until_type(ws_friend, "peer_joined")

                    ws_phone.send_json({"type": "blueprint_update", "blueprint": hatched_bp})

                    bp_host = _recv_until_type(ws_host, "peer_blueprint_changed")
                    bp_friend = _recv_until_type(ws_friend, "peer_blueprint_changed")
                    assert bp_host["player_id"] == "ply_phone_cam"
                    assert bp_friend["player_id"] == "ply_phone_cam"
                    assert bp_host["blueprint"]["specimen_id"] == hatched_bp["specimen_id"]
                    assert bp_friend["blueprint"]["specimen_id"] == hatched_bp["specimen_id"]


def test_cloud_supabase_and_fly_deployment_readiness(tmp_path: Path) -> None:
    # 1. Repository boundary preserves SQLite default and implements runtime Protocols
    cfg_sqlite = GatewaySettings(
        db_backend="sqlite",
        db_path=tmp_path / "repo_check.db",
        blob_dir=tmp_path / "blobs",
    )
    blob_store = ContentAddressedBlobStore(cfg_sqlite.blob_dir)
    bundle = build_repositories(cfg_sqlite, blob_store)
    assert bundle.backend == "sqlite"
    assert isinstance(bundle.domain, DomainRepository)
    assert isinstance(bundle.growth, GrowthRepositoryProtocol)

    # Postgres mode requires SCANMON_DATABASE_URL explicitly
    cfg_pg_missing = GatewaySettings(db_backend="postgres", database_url=None)
    with pytest.raises(ValueError, match="SCANMON_DATABASE_URL"):
        build_repositories(cfg_pg_missing, blob_store)

    # 2. Supabase Postgres DDL migration exists & enforces zero-raw-image + pgvector + RLS
    mig_path = GATEWAY_ROOT / "migrations" / "001_postgres_supabase.sql"
    assert mig_path.is_file(), f"Missing {mig_path}"
    sql = mig_path.read_text(encoding="utf-8")
    assert "CREATE EXTENSION IF NOT EXISTS vector" in sql
    assert "CREATE TABLE IF NOT EXISTS public.species_templates" in sql
    assert "CREATE TABLE IF NOT EXISTS public.multiplayer_rooms" in sql
    assert "CREATE TABLE IF NOT EXISTS public.pvp_match_history" in sql
    assert "ENABLE ROW LEVEL SECURITY" in sql
    sql_code = "\n".join(line for line in sql.splitlines() if not line.lstrip().startswith("--"))
    assert "bytea" not in sql_code.lower(), "Privacy invariant violated: raw bytea column detected"

    # 3. Dockerfile sanity (non-root, healthcheck, WebSocket uvicorn, zero secrets)
    dockerfile = GATEWAY_ROOT / "Dockerfile"
    assert dockerfile.is_file(), f"Missing {dockerfile}"
    df_txt = dockerfile.read_text(encoding="utf-8")
    assert "USER scanmon" in df_txt
    assert "HEALTHCHECK" in df_txt
    assert "--ws" in df_txt and "uvicorn" in df_txt
    assert "ANTHROPIC_API_KEY=" not in df_txt

    # 4. fly.toml valid TOML & WebSocket /health check
    fly_toml = GATEWAY_ROOT / "fly.toml"
    assert fly_toml.is_file(), f"Missing {fly_toml}"
    parsed = tomllib.loads(fly_toml.read_text(encoding="utf-8"))
    assert parsed["http_service"]["internal_port"] == 8080
    assert parsed["http_service"]["force_https"] is True
    checks = parsed["http_service"]["checks"]
    assert any(c.get("path") == "/health" for c in checks)
