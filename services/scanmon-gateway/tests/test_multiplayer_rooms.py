"""Comprehensive multi-client tests for Scanmon Real-Time Shared Room Multiplayer Hub.

Covers:
  1. Room REST lifecycle: POST /v1/rooms (CSPRNG + idempotent named codes), GET /v1/rooms,
     GET /v1/rooms/{code}, invalid room codes, and 404 handling.
  2. 3 Simultaneous Clients in Room `NYC1` (Kilnmug, Voltcoil, Compounding Species First-Discovery Shutterhop):
     room_snapshot, peer_joined, live blueprint_update -> peer_blueprint_changed with exact
     `species_shutterhop` dynamic shell sockets & pioneer badge, state_update -> peer_state,
     ability_event -> peer_ability_event, world_reaction_event -> shared prop overrides + late-join
     snapshot TTL sync, emote_event -> peer_emote, and ping -> pong latency.
  3. LAN Bearer / query token enforcement (401 on REST, 4401 close on WS).
  4. Hardening: >64 KB payload rejection, zero raw images / binary frames, invalid blueprint
     schema rejection, room capacity cap (MAX_PLAYERS_PER_ROOM = 16 / 4408), graceful peer_left
     delivery to survivors, and empty room expiry with clean `NYC1` reuse.
"""

from __future__ import annotations

import copy
import json
import time
from pathlib import Path
from typing import Any

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from scanmon_gateway.api.rooms import (
    MAX_INBOUND_MESSAGE_BYTES,
    MAX_PLAYERS_PER_ROOM,
    ROOM_CODE_ALPHABET,
    WS_CLOSE_MESSAGE_TOO_BIG,
    WS_CLOSE_ROOM_FULL,
    WS_CLOSE_UNAUTHORIZED,
    RoomManager,
    create_rooms_router,
)

REPO_ROOT = Path(__file__).resolve().parents[3]
GOLDEN_BLUEPRINTS_PATH = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "golden_blueprints.json"
DISCOVERED_SPECIES_PATH = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "discovered_species_v1.json"


def _load_fixture_blueprint(species_id: str) -> dict[str, Any]:
    for path in (GOLDEN_BLUEPRINTS_PATH, DISCOVERED_SPECIES_PATH):
        if path.exists():
            data = json.loads(path.read_text(encoding="utf-8"))
            for bp in data.get("blueprints", []):
                if bp.get("species_id") == species_id:
                    return copy.deepcopy(bp)
    raise AssertionError(f"Fixture blueprint not found for species_id={species_id!r}")


def _make_rooms_app(
    *,
    lan_token: str | None = None,
    room_manager: RoomManager | None = None,
) -> tuple[FastAPI, RoomManager]:
    app = FastAPI(title="Scanmon Rooms Test App")
    router = create_rooms_router(lan_token=lan_token, room_manager=room_manager)
    app.include_router(router)
    manager: RoomManager = getattr(router, "room_manager")
    return app, manager


# ---------------------------------------------------------------------------
# 1. Room REST Creation, Idempotency & Listing
# ---------------------------------------------------------------------------


def test_create_list_and_inspect_shared_rooms():
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        # 1. Auto-generated CSPRNG 4-char unambiguous code (omits O/0/I/1)
        r_auto = client.post("/v1/rooms")
        assert r_auto.status_code == 200
        body_auto = r_auto.json()
        auto_code = body_auto["room_code"]
        assert len(auto_code) == 4
        assert all(ch in ROOM_CODE_ALPHABET for ch in auto_code)
        for ambiguous in ("O", "0", "I", "1"):
            assert ambiguous not in auto_code
        assert body_auto["district"] == "manhattan_pilot"
        assert body_auto["player_count"] == 0
        assert body_auto["max_players"] == MAX_PLAYERS_PER_ROOM == 16
        assert body_auto["ws_path"] == f"/v1/rooms/{auto_code}/ws"
        assert body_auto["created"] is True

        # 2. Explicit room_code ("nyc1" -> normalized "NYC1") + idempotent creation
        r_nyc1 = client.post("/v1/rooms", json={"room_code": "nyc1", "district": "manhattan_pilot"})
        assert r_nyc1.status_code == 200
        b_nyc1 = r_nyc1.json()
        assert b_nyc1["room_code"] == "NYC1"
        assert b_nyc1["ws_path"] == "/v1/rooms/NYC1/ws"
        assert b_nyc1["created"] is True

        r_nyc1_again = client.post("/v1/rooms", json={"room_code": "NYC1"})
        assert r_nyc1_again.status_code == 200
        assert r_nyc1_again.json()["room_code"] == "NYC1"
        assert r_nyc1_again.json()["created"] is False

        # 3. Invalid room_code rejected with 422
        r_bad = client.post("/v1/rooms", json={"room_code": "TOO-LONG"})
        assert r_bad.status_code == 422

        # 4. GET /v1/rooms lists both active rooms
        r_list = client.get("/v1/rooms")
        assert r_list.status_code == 200
        list_body = r_list.json()
        assert list_body["room_count"] == 2
        listed_codes = {r["room_code"] for r in list_body["rooms"]}
        assert listed_codes == {auto_code, "NYC1"}
        for entry in list_body["rooms"]:
            assert "created_utc" in entry
            assert entry["shared_event_count"] == 0
            assert entry["players"] == []

        # 5. GET /v1/rooms/{code} returns detailed snapshot; unknown returns 404
        r_detail = client.get("/v1/rooms/nyc1")
        assert r_detail.status_code == 200
        detail = r_detail.json()
        assert detail["room_code"] == "NYC1"
        assert detail["players"] == []
        assert detail["active_blueprints"] == {}
        assert detail["world_prop_overrides"] == {}

        assert client.get("/v1/rooms/ZZZZ").status_code == 404


# ---------------------------------------------------------------------------
# 2. Three Simultaneous Clients in Room `NYC1` (Kilnmug, Voltcoil, Shutterhop)
# ---------------------------------------------------------------------------


def test_three_simultaneous_clients_in_nyc1_full_realtime_flow():
    app, _ = _make_rooms_app()

    bp_kilnmug = _load_fixture_blueprint("species_kilnmug")
    bp_voltcoil = _load_fixture_blueprint("species_voltcoil")
    bp_shutterhop = _load_fixture_blueprint("species_shutterhop")

    assert bp_shutterhop["morphology"]["modular_parts"]["back_shell"] == "shell:shutterhop_torso"
    assert bp_shutterhop["morphology"]["modular_parts"]["head_crest"] == "shell:shutterhop_crest"

    with TestClient(app) as client:
        # Pre-create room NYC1
        assert client.post("/v1/rooms", json={"room_code": "NYC1"}).status_code == 200

        with client.websocket_connect(
            "/v1/rooms/NYC1/ws?player_id=player_a&player_name=ALEX"
        ) as ws_a:
            snap_a = ws_a.receive_json()
            assert snap_a["type"] == "room_snapshot"
            assert snap_a["room_code"] == "NYC1"
            assert snap_a["self_player_id"] == "player_a"
            assert snap_a["player_count"] == 1
            assert snap_a["peers"] == []

            # Player A sets active blueprint = Kilnmug (ping barrier ensures server applied it before B joins)
            ws_a.send_json({"type": "blueprint_update", "blueprint": bp_kilnmug})
            ws_a.send_json({"type": "ping", "client_time_ms": 1})
            assert ws_a.receive_json()["type"] == "pong"

            with client.websocket_connect(
                "/v1/rooms/NYC1/ws?player_id=player_b&player_name=BEN"
            ) as ws_b:
                snap_b = ws_b.receive_json()
                assert snap_b["type"] == "room_snapshot"
                assert snap_b["player_count"] == 2
                assert len(snap_b["peers"]) == 1
                assert snap_b["peers"][0]["player_id"] == "player_a"
                assert snap_b["peers"][0]["blueprint"]["species_id"] == "species_kilnmug"

                joined_b_for_a = ws_a.receive_json()
                assert joined_b_for_a["type"] == "peer_joined"
                assert joined_b_for_a["player_id"] == "player_b"
                assert joined_b_for_a["peer"]["player_name"] == "BEN"

                # Player B sets active blueprint = Voltcoil
                ws_b.send_json({"type": "blueprint_update", "blueprint": bp_voltcoil})
                bp_b_for_a = ws_a.receive_json()
                assert bp_b_for_a["type"] == "peer_blueprint_changed"
                assert bp_b_for_a["player_id"] == "player_b"
                assert bp_b_for_a["species_id"] == "species_voltcoil"

                with client.websocket_connect(
                    "/v1/rooms/NYC1/ws?player_id=player_c&player_name=MAYA"
                ) as ws_c:
                    snap_c = ws_c.receive_json()
                    assert snap_c["type"] == "room_snapshot"
                    assert snap_c["player_count"] == 3
                    snap_c_ids = {p["player_id"] for p in snap_c["peers"]}
                    assert snap_c_ids == {"player_a", "player_b"}

                    # A and B both receive peer_joined for Player C
                    for ws_existing in (ws_a, ws_b):
                        j_msg = ws_existing.receive_json()
                        assert j_msg["type"] == "peer_joined"
                        assert j_msg["player_id"] == "player_c"
                        assert j_msg["peer"]["player_name"] == "MAYA"

                    # Player C broadcasts freshly scanned Compounding Species First-Discovery Shutterhop!
                    ws_c.send_json(
                        {
                            "type": "blueprint_update",
                            "blueprint": bp_shutterhop,
                            "pioneer_badge": True,
                        }
                    )

                    for ws_existing in (ws_a, ws_b):
                        bp_msg = ws_existing.receive_json()
                        assert bp_msg["type"] == "peer_blueprint_changed"
                        assert bp_msg["player_id"] == "player_c"
                        assert bp_msg["species_id"] == "species_shutterhop"
                        assert bp_msg["species_name"] == "Shutterhop"
                        assert bp_msg["pioneer_badge"] is True
                        parts = bp_msg["blueprint"]["morphology"]["modular_parts"]
                        assert parts["back_shell"] == "shell:shutterhop_torso"
                        assert parts["head_crest"] == "shell:shutterhop_crest"

                    # Player A sends 20 Hz locomotion state_update -> B & C receive peer_state
                    ws_a.send_json(
                        {
                            "type": "state_update",
                            "pos": [10.25, 0.05, -8.5],
                            "yaw": 1.25,
                            "vel": [2.4, -1.1],
                            "anim_state": "Walk_Cycle",
                            "coherence": 71.5,
                            "poise": 68.0,
                            "district": "washington_square",
                        }
                    )
                    for ws_other in (ws_b, ws_c):
                        st = ws_other.receive_json()
                        assert st["type"] == "peer_state"
                        assert st["player_id"] == "player_a"
                        assert st["pos"] == [10.25, 0.05, -8.5]
                        assert st["yaw"] == pytest.approx(1.25)
                        assert st["vel"] == [2.4, -1.1]
                        assert st["anim_state"] == "Walk_Cycle"
                        assert st["coherence"] == pytest.approx(71.5)
                        assert st["poise"] == pytest.approx(68.0)
                        assert st["district"] == "washington_square"

                    # Player A triggers Hydrant Rupture ability_event -> B & C receive peer_ability_event
                    ws_a.send_json(
                        {
                            "type": "ability_event",
                            "origin": [12.0, 0.4, -10.5],
                            "forward": [0.7, 0.0, -0.71],
                            "channel": "Kinetic",
                            "display_name": "Hydrant Rupture",
                            "radius_m": 3.2,
                            "magnitude_milli": 3400,
                            "target_peer_id": "player_b",
                        }
                    )
                    for ws_other in (ws_b, ws_c):
                        ab = ws_other.receive_json()
                        assert ab["type"] == "peer_ability_event"
                        assert ab["player_id"] == "player_a"
                        assert ab["channel"] == "Kinetic"
                        assert ab["display_name"] == "Hydrant Rupture"
                        assert ab["origin"] == [12.0, 0.4, -10.5]
                        assert ab["radius_m"] == pytest.approx(3.2)
                        assert ab["magnitude_milli"] == 3400
                        assert ab["target_peer_id"] == "player_b"

                    # Player A records shared NYC Hydrant Rupture world_reaction_event -> B & C receive it
                    ws_a.send_json(
                        {
                            "type": "world_reaction_event",
                            "prop_id": "wash_sq_hydrant_01",
                            "reaction_kind": "HYDRANT_RUPTURE",
                            "pos": [12.4, 0.0, -10.8],
                            "state": "RUPTURED_WET",
                            "ttl_ticks": 3600,
                        }
                    )
                    for ws_other in (ws_b, ws_c):
                        wr = ws_other.receive_json()
                        assert wr["type"] == "world_reaction_event"
                        assert wr["player_id"] == "player_a"
                        assert wr["prop_id"] == "wash_sq_hydrant_01"
                        assert wr["reaction_kind"] == "HYDRANT_RUPTURE"
                        assert wr["state"] == "RUPTURED_WET"
                        assert wr["ttl_ticks"] == 3600

                    # Player B sends social emote_event ("pet") -> A & C receive peer_emote
                    ws_b.send_json(
                        {
                            "type": "emote_event",
                            "kind": "pet",
                            "target_peer_id": "player_c",
                        }
                    )
                    for ws_other in (ws_a, ws_c):
                        em = ws_other.receive_json()
                        assert em["type"] == "peer_emote"
                        assert em["player_id"] == "player_b"
                        assert em["kind"] == "pet"
                        assert em["target_peer_id"] == "player_c"

                    # Player C sends ping -> receives pong with server_time_ms
                    ws_c.send_json({"type": "ping", "client_time_ms": 123456})
                    pong = ws_c.receive_json()
                    assert pong["type"] == "pong"
                    assert pong["client_time_ms"] == 123456
                    assert isinstance(pong["server_time_ms"], int) and pong["server_time_ms"] > 0

                    # REST GET /v1/rooms & GET /v1/rooms/NYC1 reflect all 3 live peers + Shutterhop + hydrant
                    list_resp = client.get("/v1/rooms").json()
                    assert list_resp["room_count"] == 1
                    room_summary = list_resp["rooms"][0]
                    assert room_summary["room_code"] == "NYC1"
                    assert room_summary["player_count"] == 3
                    assert room_summary["shared_event_count"] >= 6
                    by_name = {p["player_name"]: p for p in room_summary["players"]}
                    assert by_name["ALEX"]["species_name"] == "Kilnmug"
                    assert by_name["BEN"]["species_name"] == "Voltcoil"
                    assert by_name["MAYA"]["species_name"] == "Shutterhop"
                    assert by_name["MAYA"]["pioneer_badge"] is True

                    detail_resp = client.get("/v1/rooms/NYC1").json()
                    assert "wash_sq_hydrant_01" in detail_resp["world_prop_overrides"]
                    prop_ov = detail_resp["world_prop_overrides"]["wash_sq_hydrant_01"]
                    assert prop_ov["state"] == "RUPTURED_WET"
                    assert 0 < prop_ov["remaining_ttl_ticks"] <= 3600

                    # Late-joining 4th peer receives active hydrant override & all 3 peers in room_snapshot!
                    with client.websocket_connect(
                        "/v1/rooms/NYC1/ws?player_id=player_d&player_name=DANA"
                    ) as ws_d:
                        snap_d = ws_d.receive_json()
                        assert snap_d["type"] == "room_snapshot"
                        assert len(snap_d["peers"]) == 3
                        assert "wash_sq_hydrant_01" in snap_d["world_prop_overrides"]
                        assert snap_d["world_prop_overrides"]["wash_sq_hydrant_01"]["remaining_ttl_ticks"] > 0

                        for ws_other in (ws_a, ws_b, ws_c):
                            assert ws_other.receive_json()["type"] == "peer_joined"

                    # After D disconnects, A/B/C all receive peer_left for player_d
                    for ws_other in (ws_a, ws_b, ws_c):
                        left_d = ws_other.receive_json()
                        assert left_d["type"] == "peer_left"
                        assert left_d["player_id"] == "player_d"
                        assert left_d["player_count"] == 3


# ---------------------------------------------------------------------------
# 3. LAN Auth Token Enforcement
# ---------------------------------------------------------------------------


def test_lan_auth_token_enforcement_rest_and_websocket():
    token = "lan_secret_csprng_token_42"
    app, _ = _make_rooms_app(lan_token=token)
    with TestClient(app) as client:
        # REST rejects missing or wrong Bearer token
        assert client.post("/v1/rooms", json={"room_code": "NYC1"}).status_code == 401
        assert client.get("/v1/rooms").status_code == 401
        assert client.get("/v1/rooms", headers={"Authorization": "Bearer wrong"}).status_code == 401

        # REST accepts valid Bearer token
        auth_hdr = {"Authorization": f"Bearer {token}"}
        assert client.post("/v1/rooms", json={"room_code": "NYC1"}, headers=auth_hdr).status_code == 200
        assert client.get("/v1/rooms", headers=auth_hdr).status_code == 200
        assert client.get("/v1/rooms/NYC1", headers=auth_hdr).status_code == 200

        # WebSocket missing token -> rejected BEFORE accept() ()
        with pytest.raises(WebSocketDisconnect):
            with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=unauth_1"):
                pass

        # WebSocket wrong query token -> rejected BEFORE accept() ()
        with pytest.raises(WebSocketDisconnect):
            with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=unauth_2&token=bad_token"):
                pass

        # WebSocket valid query token -> accepted & receives room_snapshot
        with client.websocket_connect(
            f"/v1/rooms/NYC1/ws?player_id=auth_query&player_name=QUSER&token={token}"
        ) as ws_ok_query:
            snap = ws_ok_query.receive_json()
            assert snap["type"] == "room_snapshot"
            assert snap["self_player_id"] == "auth_query"

        # WebSocket valid Authorization Bearer header -> accepted & receives room_snapshot
        with client.websocket_connect(
            "/v1/rooms/NYC1/ws?player_id=auth_hdr&player_name=HUSER",
            headers=auth_hdr,
        ) as ws_ok_hdr:
            snap = ws_ok_hdr.receive_json()
            assert snap["type"] == "room_snapshot"
            assert snap["self_player_id"] == "auth_hdr"


# ---------------------------------------------------------------------------
# 4. Oversized Payload (>64 KB), Raw Image Rejection, Capacity & Cleanup
# ---------------------------------------------------------------------------


def test_oversized_payload_rejected_and_survivor_receives_peer_left():
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=survivor&player_name=SURV") as ws_surv:
            assert ws_surv.receive_json()["type"] == "room_snapshot"

            with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=spammer&player_name=SPAM") as ws_spam:
                assert ws_spam.receive_json()["type"] == "room_snapshot"
                assert ws_surv.receive_json()["type"] == "peer_joined"

                # Send payload strictly exceeding 64 KB (MAX_INBOUND_MESSAGE_BYTES = 65_536)
                huge_str = "X" * (MAX_INBOUND_MESSAGE_BYTES + 1024)
                ws_spam.send_text(json.dumps({"type": "state_update", "district": huge_str}))

                err_msg = ws_spam.receive_json()
                assert err_msg["type"] == "error"
                assert err_msg["code"] == "payload_too_large"
                assert err_msg["max_bytes"] == MAX_INBOUND_MESSAGE_BYTES

                with pytest.raises(WebSocketDisconnect) as exc_info:
                    ws_spam.receive_json()
                assert exc_info.value.code == WS_CLOSE_MESSAGE_TOO_BIG == 1009

            # Survivor cleanly receives peer_left after spammer is disconnected
            left_msg = ws_surv.receive_json()
            assert left_msg["type"] == "peer_left"
            assert left_msg["player_id"] == "spammer"
            assert left_msg["player_count"] == 1


def test_invalid_blueprint_and_smuggled_image_blobs_rejected_without_broadcast():
    app, _ = _make_rooms_app()
    bp_valid = _load_fixture_blueprint("species_kilnmug")

    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=p1") as ws1:
            assert ws1.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=p2") as ws2:
                assert ws2.receive_json()["type"] == "room_snapshot"
                assert ws1.receive_json()["type"] == "peer_joined"

                # 1. Wrong schema_version
                bad_schema = copy.deepcopy(bp_valid)
                bad_schema["schema_version"] = "evil.v99"
                ws2.send_json({"type": "blueprint_update", "blueprint": bad_schema})
                err1 = ws2.receive_json()
                assert err1["type"] == "error"
                assert err1["code"] == "invalid_blueprint"

                # 2. Smuggled raw image data-URI
                bad_data_uri = copy.deepcopy(bp_valid)
                bad_data_uri["personal_identity"]["origin_quirk"] = "data:image/jpeg;base64,/9j/4AAQSkZJRg=="
                ws2.send_json({"type": "blueprint_update", "blueprint": bad_data_uri})
                err2 = ws2.receive_json()
                assert err2["type"] == "error"
                assert err2["code"] == "invalid_blueprint"

                # 3. Smuggled raw_image key
                bad_key = copy.deepcopy(bp_valid)
                bad_key["raw_image"] = "not-allowed"
                ws2.send_json({"type": "blueprint_update", "blueprint": bad_key})
                err3 = ws2.receive_json()
                assert err3["type"] == "error"
                assert err3["code"] == "invalid_blueprint"

                # 4. Raw binary frame rejected
                ws2.send_bytes(b"\xff\xd8\xff\xe0JFIF")
                err4 = ws2.receive_json()
                assert err4["type"] == "error"
                assert err4["code"] == "binary_not_allowed"

                # Verify p1 received ZERO bogus broadcasts by sending a clean emote
                ws2.send_json({"type": "emote_event", "kind": "wave"})
                em = ws1.receive_json()
                assert em["type"] == "peer_emote"
                assert em["kind"] == "wave"


def test_room_capacity_limit_and_empty_room_expiry_reuses_nyc1():
    manager = RoomManager(max_players_per_room=2, empty_room_expiry_s=0.05)
    app, _ = _make_rooms_app(room_manager=manager)

    # Default constant check
    assert MAX_PLAYERS_PER_ROOM == 16

    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=p1") as ws1:
            assert ws1.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=p2") as ws2:
                assert ws2.receive_json()["type"] == "room_snapshot"
                assert ws1.receive_json()["type"] == "peer_joined"

                # 3rd client exceeds capacity (max=2) -> closed with 4408
                with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=p3") as ws3:
                    with pytest.raises(WebSocketDisconnect) as exc_info:
                        ws3.receive_json()
                    assert exc_info.value.code == WS_CLOSE_ROOM_FULL == 4408

            # After p2 leaves, p1 receives peer_left
            left = ws1.receive_json()
            assert left["type"] == "peer_left"
            assert left["player_id"] == "p2"

        # Now room NYC1 is empty; after empty_room_expiry_s it is pruned and reusable!
        time.sleep(0.08)
        list_after = client.get("/v1/rooms").json()
        assert list_after["room_count"] == 0

        # NYC1 can be cleanly created & joined again
        re_create = client.post("/v1/rooms", json={"room_code": "NYC1"})
        assert re_create.status_code == 200
        assert re_create.json()["created"] is True
        assert re_create.json()["room_code"] == "NYC1"


def test_world_prop_ttl_expiry_clear_and_error_recovery():
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=p1") as ws1:
            assert ws1.receive_json()["type"] == "room_snapshot"

            # Record a short-lived conductive puddle (3 ticks = 0.05s at 60 Hz)
            ws1.send_json(
                {
                    "type": "world_reaction_event",
                    "prop_id": "puddle_short_01",
                    "reaction_kind": "HYDRANT_RUPTURE",
                    "pos": [4.0, 0.0, -5.0],
                    "state": "WET",
                    "ttl_ticks": 3,
                }
            )
            # Record a long-lived puddle, then explicitly clear it with ttl_ticks=0
            ws1.send_json(
                {
                    "type": "world_reaction_event",
                    "prop_id": "puddle_clear_02",
                    "reaction_kind": "HYDRANT_RUPTURE",
                    "pos": [5.0, 0.0, -6.0],
                    "state": "WET",
                    "ttl_ticks": 3600,
                }
            )
            ws1.send_json({"type": "ping", "client_time_ms": 10})
            assert ws1.receive_json()["type"] == "pong"

            detail_before = client.get("/v1/rooms/NYC1").json()
            assert "puddle_clear_02" in detail_before["world_prop_overrides"]

            ws1.send_json(
                {
                    "type": "world_reaction_event",
                    "prop_id": "puddle_clear_02",
                    "reaction_kind": "PUDDLE_EVAPORATE",
                    "pos": [5.0, 0.0, -6.0],
                    "state": "DRY",
                    "ttl_ticks": 0,
                }
            )
            # Invalid emote and unknown message type return clean errors while keeping connection alive
            ws1.send_json({"type": "emote_event", "kind": "invalid_dance"})
            assert ws1.receive_json()["code"] == "invalid_emote"

            ws1.send_json({"type": "bogus_op"})
            assert ws1.receive_json()["code"] == "unknown_message_type"

            time.sleep(0.08)
            detail_after = client.get("/v1/rooms/NYC1").json()
            assert "puddle_short_01" not in detail_after["world_prop_overrides"]
            assert "puddle_clear_02" not in detail_after["world_prop_overrides"]


def test_audit04_p0_1_shell_traversal_and_p1_1_smuggling_and_caps():
    """Regression test closing (shell path traversal) & P1-1 (base64 smuggling, rate limits, caps)."""
    app, manager = _make_rooms_app()
    bp_base = _load_fixture_blueprint("species_kilnmug")
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/SEC1/ws?player_id=attacker&player_name=RED&pioneer_badge=true") as ws:
            snap = ws.receive_json()
            assert snap["type"] == "room_snapshot"

            # 1. P0-1: Path traversal in modular_parts shell:<slug> must be rejected!
            bp_trav = copy.deepcopy(bp_base)
            bp_trav["morphology"]["modular_parts"]["back_shell"] = "shell:../../world/props/nyc_alamo_cube"
            ws.send_json({"type": "blueprint_update", "blueprint": bp_trav})
            err = ws.receive_json()
            assert err["type"] == "error" and err["code"] == "invalid_blueprint"

            # 2. P1-1: Arbitrary unknown keys (chunked base64 smuggling) must be rejected!
            bp_smug = copy.deepcopy(bp_base)
            bp_smug["smuggled_chunks"] = ["A" * 400 for _ in range(40)]
            ws.send_json({"type": "blueprint_update", "blueprint": bp_smug})
            err2 = ws.receive_json()
            assert err2["type"] == "error" and err2["code"] == "invalid_blueprint"

            # 3. P1-1: pioneer_badge query param is NOT spoofable/sticky on a core species
            ws.send_json({"type": "blueprint_update", "blueprint": bp_base, "pioneer_badge": True})
            ws.send_json({"type": "ping", "client_time_ms": 77})
            pong = ws.receive_json()
            assert pong["type"] == "pong" and pong["client_time_ms"] == 77
            detail = client.get("/v1/rooms/SEC1").json()
            assert detail["players"][0]["pioneer_badge"] is False

            # 4. P1-1: Rate limiter trips cleanly under burst spam on emote_event
            rate_hit = False
            for _ in range(12):
                ws.send_json({"type": "emote_event", "kind": "wave"})
            ws.send_json({"type": "ping", "client_time_ms": 88})
            while True:
                msg = ws.receive_json()
                if msg.get("code") == "rate_limited":
                    rate_hit = True
                if msg.get("type") == "pong" and msg.get("client_time_ms") == 88:
                    break
            assert rate_hit, "Expected rate_limited error under emote burst spam"


def test_audit05_p1_1_global_room_cap_rest_503_and_ws_overflow():
    """Regression test closing MAX_ROOMS_GLOBAL enforced on BOTH REST (503) & WS join_peer."""
    from scanmon_gateway.api.rooms import MAX_ROOMS_GLOBAL, RoomPeer, SharedRoom

    app, manager = _make_rooms_app()
    # Pre-fill manager with MAX_ROOMS_GLOBAL non-empty synthetic rooms cleanly
    with manager._lock:
        for i in range(MAX_ROOMS_GLOBAL):
            c = f"R{i:03d}"[:4]
            r = SharedRoom(room_code=c, district="manhattan_pilot", empty_since_monotonic=None)
            r.peers["p_fill"] = RoomPeer(player_id="p_fill", player_name="FILL", websocket=None)  # type: ignore[arg-type]
            manager._rooms[c] = r

    with TestClient(app) as client:
        # REST POST /v1/rooms must return clean 503 (never unhandled 500!)
        r_over = client.post("/v1/rooms", json={"room_code": "ZZ99"})
        assert r_over.status_code == 503, r_over.text

        # WS auto-create for brand-new room must close cleanly with WS_CLOSE_ROOM_FULL (4408), never bypass cap!
        with client.websocket_connect("/v1/rooms/ZZ98/ws?player_id=over_ws") as ws_over:
            with pytest.raises(WebSocketDisconnect) as exc_info:
                ws_over.receive_json()
            assert exc_info.value.code == WS_CLOSE_ROOM_FULL == 4408


def test_same_player_reconnect_replaces_stale_session_cleanly():
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=dup_player&player_name=MAYA") as ws_old:
            assert ws_old.receive_json()["type"] == "room_snapshot"

            with client.websocket_connect("/v1/rooms/NYC1/ws?player_id=dup_player&player_name=MAYA") as ws_new:
                snap_new = ws_new.receive_json()
                assert snap_new["type"] == "room_snapshot"
                assert snap_new["player_count"] == 1
                assert snap_new["peers"] == []

                # Old session is cleanly closed with code 4402
                with pytest.raises(WebSocketDisconnect) as exc_info:
                    ws_old.receive_json()
                assert exc_info.value.code == 4402

                # New session remains active and responds to ping
                ws_new.send_json({"type": "ping", "client_time_ms": 99})
                assert ws_new.receive_json()["type"] == "pong"
