"""Comprehensive tests for Scanmon Same-Room LAN Party & Phone Web Companion.

Covers:
  1. GET /join and GET /join/{room_code} HTML5 companion delivery, strict nonce CSP,
     Cache-Control: no-store, zero external CDN/font references, zero innerHTML,
     and XSS room-code injection rejection with safe NYC1 fallback.
  2. GET /v1/party/info LAN Bearer auth enforcement (401 without/wrong token
     when allow_lan=True; 200 with valid Bearer token; loopback mode without auth)
     plus live room listing and zero secret leakage.
  3. Full Simulated Phone Web Companion E2E Flow:
     Host Godot WS client + Phone A uploading a real 784x784 WebP mug via POST /v1/scans
     -> WS join /v1/rooms/NYC1/ws -> blueprint_update -> state_update -> emote_event
     -> ability_event (using Phone A's actual compiled ability) -> Host receives
     peer_joined, peer_blueprint_changed, peer_state, peer_emote, peer_ability_event
     in real time -> zero raw photos persisted anywhere on disk.
  4. tools/start_lan_room.sh --dry-run execution, QR rendering, custom token honor,
     and strict non-leakage of ANTHROPIC_API_KEY.
"""

from __future__ import annotations

import os
import re
import subprocess
from pathlib import Path

from fastapi.testclient import TestClient

from scanmon_gateway import __version__
from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.join_web import (
    DEFAULT_ROOM_CODE,
    create_join_web_router,
    sanitize_room_code,
)
from scanmon_gateway.api.rooms import MAX_PLAYERS_PER_ROOM
from scanmon_gateway.config import GatewaySettings
from tests.conftest import make_test_webp

REPO_ROOT = Path(__file__).resolve().parents[3]
START_LAN_SCRIPT = REPO_ROOT / "tools" / "start_lan_room.sh"


def _create_wired_app(
    tmp_path: Path,
    *,
    allow_lan: bool = False,
    lan_bearer_token: str | None = None,
):
    settings = GatewaySettings(
        vision_provider="fixture",
        db_path=tmp_path / "party_test.sqlite3",
        blob_dir=tmp_path / "blobs",
        daily_budget_usd=5.0,
        allow_lan=allow_lan,
        lan_bearer_token=lan_bearer_token,
    )
    app = create_app(settings=settings)
    # Mount join_web router idempotently (works whether or not create_app already mounted it)
    mounted_paths = {getattr(r, "path", "") for r in app.routes}
    if "/join" not in mounted_paths:
        app.include_router(create_join_web_router(settings))
    return app, settings


# ---------------------------------------------------------------------------
# 1. HTML5 Companion Security Headers, CSP & Room-Code Injection Protection
# ---------------------------------------------------------------------------


def test_join_endpoints_headers_csp_and_xss_room_code_protection(tmp_path: Path) -> None:
    app, _ = _create_wired_app(tmp_path, allow_lan=False)
    with TestClient(app) as client:
        for path, expected_code in (
            ("/join", DEFAULT_ROOM_CODE),
            ("/join/NYC1", "NYC1"),
            ("/join/ab23", "AB23"),
        ):
            res = client.get(path)
            assert res.status_code == 200
            assert res.headers["content-type"].startswith("text/html")
            assert "charset=utf-8" in res.headers["content-type"].lower()
            assert res.headers["cache-control"] == "no-store"
            assert res.headers["x-content-type-options"] == "nosniff"
            assert res.headers["x-frame-options"] == "DENY"
            assert res.headers["referrer-policy"] == "no-referrer"

            csp = res.headers["content-security-policy"]
            assert "default-src 'none'" in csp
            assert "object-src 'none'" in csp
            assert "frame-ancestors 'none'" in csp
            assert "base-uri 'none'" in csp
            assert "'unsafe-inline'" not in csp
            assert "'unsafe-eval'" not in csp
            nonce_match = re.search(r"script-src 'nonce-([A-Za-z0-9_\-]+)'", csp)
            assert nonce_match is not None, f"Missing script nonce in CSP: {csp}"
            nonce = nonce_match.group(1)
            assert f"style-src 'nonce-{nonce}'" in csp

            html = res.text
            assert f'data-default-room="{expected_code}"' in html
            assert f'<script nonce="{nonce}">' in html
            assert f'<style nonce="{nonce}">' in html
            # Privacy & XSS invariants on self-contained mobile app
            assert "innerHTML" not in html
            assert "https://" not in html  # Zero external CDN or Google Fonts URLs
            assert 'capture="environment"' in html
            assert "history.replaceState" in html
            assert "#808080" in html
            assert "SNAP REAL OBJECT" in html
            assert "QUICK-HATCH DEMO SPECIMEN" in html
            assert "RESCAN NEW OBJECT" in html

        # XSS / script-tag injection in room_code must NEVER reflect untrusted input
        xss_payloads = [
            "/join/<script>alert(1)</script>",
            "/join/%3Cscript%3Ealert(1)%3C%2Fscript%3E",
            "/join/NYC1%22%3E%3Cimg%20src=x%20onerror=alert(1)%3E",
            "/join/TOO-LONG-BAD!",
        ]
        for bad_path in xss_payloads:
            res_bad = client.get(bad_path)
            assert res_bad.status_code == 200
            assert res_bad.headers["cache-control"] == "no-store"
            assert 'data-default-room="NYC1"' in res_bad.text
            assert 'data-room-fallback="true"' in res_bad.text
            assert "alert(1)" not in res_bad.text
            assert "onerror=" not in res_bad.text
            assert "<img" not in res_bad.text
            assert "TOO-LONG-BAD" not in res_bad.text


def test_sanitize_room_code_helper() -> None:
    assert sanitize_room_code(None) == ("NYC1", False)
    assert sanitize_room_code("") == ("NYC1", False)
    assert sanitize_room_code("nyc1") == ("NYC1", False)
    assert sanitize_room_code("k9z2") == ("K9Z2", False)
    assert sanitize_room_code("<script>") == ("NYC1", True)
    assert sanitize_room_code("ABCDE") == ("NYC1", True)


# ---------------------------------------------------------------------------
# 2. GET /v1/party/info LAN Bearer Auth & Schema
# ---------------------------------------------------------------------------


def test_party_info_enforces_adr006_lan_auth_and_lists_rooms(tmp_path: Path) -> None:
    # Auto-generated CSPRNG token when allow_lan=True and lan_bearer_token=None
    app, _ = _create_wired_app(tmp_path, allow_lan=True, lan_bearer_token=None)
    token = app.state.lan_token
    assert isinstance(token, str) and len(token) >= 24

    with TestClient(app) as client:
        # Missing Bearer -> 401
        r_no_auth = client.get("/v1/party/info")
        assert r_no_auth.status_code == 401

        # Wrong Bearer -> 401
        r_bad_auth = client.get(
            "/v1/party/info",
            headers={"Authorization": "Bearer wrong-token-value"},
        )
        assert r_bad_auth.status_code == 401

        # Valid Bearer -> 200 with exact contract
        headers = {"Authorization": f"Bearer {token}"}
        assert (
            client.post(
                "/v1/rooms",
                json={"room_code": "NYC1", "district": "manhattan_pilot"},
                headers=headers,
            ).status_code
            == 200
        )

        r_ok = client.get("/v1/party/info", headers=headers)
        assert r_ok.status_code == 200
        body = r_ok.json()
        assert body["default_room"] == "NYC1"
        assert body["allow_lan"] is True
        assert body["max_players_per_room"] == MAX_PLAYERS_PER_ROOM == 16
        assert body["gateway_version"] == __version__
        assert isinstance(body["active_rooms"], list)
        assert len(body["active_rooms"]) == 1
        assert body["active_rooms"][0]["room_code"] == "NYC1"
        # Never leak bearer token in payload
        assert token not in r_ok.text


def test_party_info_loopback_mode_without_auth(tmp_path: Path) -> None:
    app, _ = _create_wired_app(tmp_path, allow_lan=False)
    with TestClient(app) as client:
        res = client.get("/v1/party/info")
        assert res.status_code == 200
        body = res.json()
        assert body["default_room"] == "NYC1"
        assert body["allow_lan"] is False
        assert body["max_players_per_room"] == MAX_PLAYERS_PER_ROOM
        assert body["gateway_version"] == __version__
        assert body["active_rooms"] == []


# ---------------------------------------------------------------------------
# 3. Full Simulated Phone Web Companion E2E Flow (Scan -> Live 3D Room Sync)
# ---------------------------------------------------------------------------


def test_full_phone_web_companion_e2e_scan_and_live_room_sync(tmp_path: Path) -> None:
    lan_secret = "test_lan_party_token_0123456789abcdef"
    app, settings = _create_wired_app(
        tmp_path,
        allow_lan=True,
        lan_bearer_token=lan_secret,
    )
    auth_headers = {"Authorization": f"Bearer {lan_secret}"}

    with TestClient(app) as client:
        # 1. Host boots Room NYC1 and verifies phone landing page + party info
        assert (
            client.post(
                "/v1/rooms",
                json={"room_code": "NYC1", "district": "manhattan_pilot"},
                headers=auth_headers,
            ).status_code
            == 200
        )
        assert client.get("/join/NYC1").status_code == 200
        info_resp = client.get("/v1/party/info", headers=auth_headers)
        assert info_resp.status_code == 200
        assert info_resp.json()["active_rooms"][0]["room_code"] == "NYC1"

        # 2. Phone A snaps & sanitizes a 784x784 neutral-#808080-matted WebP ceramic mug
        mug_webp = make_test_webp(
            bg_rgb=(128, 128, 128),
            fg_rgb=(196, 92, 58),
            accent_rgb=(235, 228, 214),
            size=(784, 784),
            fmt="WEBP",
        )
        assert len(mug_webp) <= 220 * 1024

        scan_resp = client.post(
            "/v1/scans",
            headers=auth_headers,
            data={"player_id": "ply_phone_a", "scale_cm_hint": "11.5"},
            files={"file": ("mug.webp", mug_webp, "image/webp")},
        )
        assert scan_resp.status_code == 200, scan_resp.text
        scan_body = scan_resp.json()
        blueprint = scan_body["blueprint"]
        assert blueprint["schema_version"] == "scanmon.blueprint.v1"
        assert 840 <= blueprint["combat_budget"]["total_pts"] <= 1560
        assert len(blueprint["abilities"]) == 4
        assert len(blueprint["origin_swatch_card"]["swatch_hex_colors"]) >= 1

        # Pick Phone A's actual compiled ability #0 to trigger in room
        first_ability = blueprint["abilities"][0]
        ability_name = first_ability["display_name"]
        ability_channel = first_ability["channel_tags"][0]

        # 3. Host Godot WS client connects to NYC1, then Phone A joins and streams live!
        with client.websocket_connect(
            f"/v1/rooms/NYC1/ws?player_id=host_mac&player_name=MAC_HOST&token={lan_secret}"
        ) as ws_host:
            host_snap = ws_host.receive_json()
            assert host_snap["type"] == "room_snapshot"
            assert host_snap["room_code"] == "NYC1"
            assert host_snap["player_count"] == 1

            with client.websocket_connect(
                f"/v1/rooms/NYC1/ws?player_id=ply_phone_a&player_name=MAYA&name=MAYA&token={lan_secret}"
            ) as ws_phone:
                phone_snap = ws_phone.receive_json()
                assert phone_snap["type"] == "room_snapshot"
                assert phone_snap["player_count"] == 2
                assert len(phone_snap["peers"]) == 1
                assert phone_snap["peers"][0]["player_id"] == "host_mac"

                # Host receives peer_joined for Phone A
                joined = ws_host.receive_json()
                assert joined["type"] == "peer_joined"
                assert joined["player_id"] == "ply_phone_a"
                assert joined["peer"]["player_name"] == "MAYA"
                assert joined["player_count"] == 2

                # Phone A sends blueprint_update -> Host receives peer_blueprint_changed
                ws_phone.send_json(
                    {
                        "type": "blueprint_update",
                        "blueprint": blueprint,
                        "pioneer_badge": bool(scan_body.get("first_discovery", False)),
                    }
                )
                bp_ev = ws_host.receive_json()
                assert bp_ev["type"] == "peer_blueprint_changed"
                assert bp_ev["player_id"] == "ply_phone_a"
                assert bp_ev["species_id"] == blueprint["species_id"]
                assert bp_ev["species_name"] == blueprint["display_name"]
                assert bp_ev["blueprint"]["specimen_id"] == blueprint["specimen_id"]

                # Phone A steers via virtual thumbstick -> Host receives peer_state
                ws_phone.send_json(
                    {
                        "type": "state_update",
                        "pos": [11.2, 0.05, -7.4],
                        "yaw": 0.85,
                        "vel": [3.8, 2.5],
                        "anim_state": "Walk_Cycle",
                        "coherence": float(blueprint["combat_budget"]["stats"]["coherence_max"]),
                        "poise": float(blueprint["combat_budget"]["stats"]["poise_max"]),
                        "district": "manhattan_pilot",
                    }
                )
                st_ev = ws_host.receive_json()
                assert st_ev["type"] == "peer_state"
                assert st_ev["player_id"] == "ply_phone_a"
                assert st_ev["pos"] == [11.2, 0.05, -7.4]
                assert st_ev["yaw"] == 0.85
                assert st_ev["vel"] == [3.8, 2.5]
                assert st_ev["anim_state"] == "Walk_Cycle"

                # Phone A taps Emote buttons (wave + First Discovery Flex -> challenge)
                ws_phone.send_json({"type": "emote_event", "kind": "wave"})
                em_wave = ws_host.receive_json()
                assert em_wave["type"] == "peer_emote"
                assert em_wave["player_id"] == "ply_phone_a"
                assert em_wave["kind"] == "wave"

                ws_phone.send_json({"type": "emote_event", "kind": "challenge"})
                em_flex = ws_host.receive_json()
                assert em_flex["type"] == "peer_emote"
                assert em_flex["player_id"] == "ply_phone_a"
                assert em_flex["kind"] == "challenge"

                # Phone A taps its actual compiled ability -> Host receives peer_ability_event
                ws_phone.send_json(
                    {
                        "type": "ability_event",
                        "channel": ability_channel,
                        "origin": [11.2, 0.05, -7.4],
                        "forward": [0.751, 0.0, 0.66],
                        "display_name": ability_name,
                        "radius_m": 2.4,
                        "magnitude_milli": 2400,
                    }
                )
                ab_ev = ws_host.receive_json()
                assert ab_ev["type"] == "peer_ability_event"
                assert ab_ev["player_id"] == "ply_phone_a"
                assert ab_ev["channel"] == ability_channel
                assert ab_ev["display_name"] == ability_name
                assert ab_ev["origin"] == [11.2, 0.05, -7.4]

                # Verify party info reflects 2 live players in NYC1
                live_info = client.get("/v1/party/info", headers=auth_headers).json()
                assert live_info["active_rooms"][0]["player_count"] == 2

            # After Phone A disconnects, Host receives peer_left cleanly
            left_ev = ws_host.receive_json()
            assert left_ev["type"] == "peer_left"
            assert left_ev["player_id"] == "ply_phone_a"
            assert left_ev["player_count"] == 1

    # 4. Privacy Invariant: ZERO raw photos persisted anywhere on disk!
    persisted_files = [p for p in settings.blob_dir.rglob("*") if p.is_file()]
    assert len(persisted_files) >= 1
    for blob_file in persisted_files:
        assert blob_file.suffix == ".json", f"Unexpected non-JSON blob persisted: {blob_file}"
    raw_images = [
        p
        for p in tmp_path.rglob("*")
        if p.is_file() and p.suffix.lower() in {".webp", ".jpg", ".jpeg", ".png", ".heic"}
    ]
    assert raw_images == [], f"Raw image files found on disk: {raw_images}"


# ---------------------------------------------------------------------------
# 4. tools/start_lan_room.sh --dry-run Verification
# ---------------------------------------------------------------------------


def test_start_lan_room_script_dry_run_and_secret_safety() -> None:
    assert START_LAN_SCRIPT.exists()
    assert os.access(START_LAN_SCRIPT, os.X_OK), "tools/start_lan_room.sh must be executable"

    sentinel_api_key = "sk-ant-DO-NOT-PRINT-IN-LAN-LAUNCHER-9999"
    custom_lan_token = "TestLanRoomToken_0123456789abcde"
    env = os.environ.copy()
    env["ANTHROPIC_API_KEY"] = sentinel_api_key
    env["SCANMON_LAN_TOKEN"] = custom_lan_token

    proc = subprocess.run(
        [str(START_LAN_SCRIPT), "--dry-run", "--fixture"],
        cwd=str(REPO_ROOT),
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )
    assert proc.returncode == 0, f"stderr:\n{proc.stderr}\nstdout:\n{proc.stdout}"
    combined = proc.stdout + proc.stderr

    # Never leaks Anthropic key
    assert sentinel_api_key not in combined
    # Prints exact join URL with fragment token, room NYC1, and UTF-8 QR blocks
    assert f":8080/join/NYC1#token={custom_lan_token}" in proc.stdout
    assert "█▀▀▀▀▀█" in proc.stdout
    assert "[DRY-RUN]" in proc.stdout
