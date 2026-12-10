"""A room is told when a scan has just hatched, and is not told so for a plain creature switch."""

from __future__ import annotations

import re
from pathlib import Path

from fastapi.testclient import TestClient

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.rooms_models import ALLOWED_BLUEPRINT_TOP_KEYS
from scanmon_gateway.config import GatewaySettings
from tests.conftest import make_test_webp


def _client(tmp_path: Path) -> TestClient:
    settings = GatewaySettings(
        vision_provider="fixture",
        db_path=tmp_path / "hatch_test.sqlite3",
        blob_dir=tmp_path / "blobs",
        daily_budget_usd=5.0,
    )
    return TestClient(create_app(settings=settings))


def _scan_blueprint(client: TestClient) -> dict:
    photo = make_test_webp(
        bg_rgb=(128, 128, 128),
        fg_rgb=(196, 92, 58),
        accent_rgb=(235, 228, 214),
        size=(784, 784),
        fmt="WEBP",
    )
    resp = client.post(
        "/v1/scans",
        data={"player_id": "ply_scanner", "scale_cm_hint": "11.5"},
        files={"file": ("mug.webp", photo, "image/webp")},
    )
    assert resp.status_code == 200, resp.text
    return resp.json()["blueprint"]


def _next_of_type(ws, wanted: str) -> dict:
    for _ in range(20):
        msg = ws.receive_json()
        if msg.get("type") == wanted:
            return msg
    raise AssertionError(f"no {wanted} message arrived")


def test_hatch_is_announced_to_the_room_and_a_switch_is_not(tmp_path: Path) -> None:
    with _client(tmp_path) as client:
        assert client.post("/v1/rooms", json={"room_code": "HTC1", "district": "manhattan_pilot"}).status_code == 200
        blueprint = _scan_blueprint(client)

        with client.websocket_connect("/v1/rooms/HTC1/ws?player_id=ply_watcher&player_name=WATCHER") as watcher:
            assert watcher.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/HTC1/ws?player_id=ply_scanner&player_name=ADA") as scanner:
                assert scanner.receive_json()["type"] == "room_snapshot"
                assert _next_of_type(watcher, "peer_joined")["player_id"] == "ply_scanner"

                # The scan has just hatched: everyone else learns who hatched what.
                scanner.send_json({"type": "blueprint_update", "blueprint": blueprint, "hatched": True})
                hatched = _next_of_type(watcher, "peer_blueprint_changed")
                assert hatched["hatched"] is True
                assert hatched["player_id"] == "ply_scanner"
                assert hatched["player_name"] == "ADA"
                assert hatched["species_name"] == blueprint["display_name"]
                assert hatched["blueprint"]["specimen_id"] == blueprint["specimen_id"]
                assert hatched["blueprint"]["taxonomy"]["rarity_tier"] == blueprint["taxonomy"]["rarity_tier"]

                # Switching to a creature the player already had is not a hatch.
                scanner.send_json({"type": "blueprint_update", "blueprint": blueprint})
                assert _next_of_type(watcher, "peer_blueprint_changed")["hatched"] is False

                # Only a real true counts: a truthy string does not announce a hatch.
                scanner.send_json({"type": "blueprint_update", "blueprint": blueprint, "hatched": "yes"})
                assert _next_of_type(watcher, "peer_blueprint_changed")["hatched"] is False


def test_first_discovery_hatch_carries_the_pioneer_mark(tmp_path: Path) -> None:
    with _client(tmp_path) as client:
        assert client.post("/v1/rooms", json={"room_code": "HTC2", "district": "manhattan_pilot"}).status_code == 200
        blueprint = _scan_blueprint(client)
        blueprint["taxonomy"]["is_first_discovery"] = True

        with client.websocket_connect("/v1/rooms/HTC2/ws?player_id=ply_watcher&player_name=WATCHER") as watcher:
            assert watcher.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/HTC2/ws?player_id=ply_scanner&player_name=ADA") as scanner:
                assert scanner.receive_json()["type"] == "room_snapshot"
                _next_of_type(watcher, "peer_joined")

                scanner.send_json({"type": "blueprint_update", "blueprint": blueprint, "hatched": True})
                heard = _next_of_type(watcher, "peer_blueprint_changed")
                assert heard["hatched"] is True
                assert heard["pioneer_badge"] is True
                assert heard["blueprint"]["taxonomy"]["is_first_discovery"] is True

                # A field the room does not know refuses the whole update, so nobody hears it.
                noted = dict(blueprint, encounter_mode="FIRST_DISCOVERY_GENESIS")
                scanner.send_json({"type": "blueprint_update", "blueprint": noted, "hatched": True})
                refused = _next_of_type(scanner, "error")
                assert refused["code"] == "invalid_blueprint"
                assert "encounter_mode" in refused["detail"]


def test_game_sends_the_room_exactly_the_fields_the_room_accepts() -> None:
    """The game filters a creature down to this list before sending it. The two must not drift."""
    source = (Path(__file__).resolve().parents[3] / "client/godot-app/net/room_sync_client.gd").read_text()
    found = re.search(r"const ROOM_BLUEPRINT_KEYS: Array\[String\] = \[(.*?)\]", source, re.S)
    assert found is not None
    client_keys = set(re.findall(r'"([a-z_]+)"', found.group(1)))
    assert client_keys == set(ALLOWED_BLUEPRINT_TOP_KEYS)
