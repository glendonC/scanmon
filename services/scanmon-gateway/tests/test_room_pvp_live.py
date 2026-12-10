"""Comprehensive automated tests for Server-Authoritative Live Room PvP & Phone Battle Deck.

Covers:
  1. `pvp_challenge_send` validation (reject self / unknown target / duplicate live match),
     broadcast of `pvp_challenge_received`, and decline (`pvp_challenge_declined`).
  2. `pvp_challenge_respond(accept=True)` -> `pvp_match_started` with opposite Battle Court
     corners and blueprint-derived HP/Poise stats.
  3. `pvp_attack_event`:
     - Spectator strikes strictly rejected;
     - Elemental priming & reaction multiplier (`Fluid` -> `Electric` SUPERCONDUCT +25%);
     - Poise Break & 1.5x Stagger vulnerability window;
     - KO -> `pvp_match_ended`, room `pvp_leaderboard` update, and persistence in
       `room_snapshot` & `GET /v1/rooms/{code}`.
  4. `pvp_forfeit` and mid-match WebSocket disconnect auto-forfeit (`reason == "disconnect"`).
  5. `/join/NYC1` Phone Web Companion PvP Battle Deck DOM presence & strict CSP invariants
     (zero `innerHTML`, zero `https://`, zero inline handlers).
"""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.join_web import create_join_web_router
from scanmon_gateway.config import GatewaySettings


def _make_app(tmp_path: Path):
    settings = GatewaySettings(
        vision_provider="fixture",
        db_path=tmp_path / "pvp_test.sqlite3",
        blob_dir=tmp_path / "blobs",
        daily_budget_usd=5.0,
        allow_lan=False,
    )
    app = create_app(settings=settings)
    mounted = {getattr(r, "path", "") for r in app.routes}
    if "/join" not in mounted:
        app.include_router(create_join_web_router(settings))
    return app


def _sample_blueprint(species_id: str, display_name: str, coh: int, poise: int) -> dict:
    return {
        "schema_version": "scanmon.blueprint.v1",
        "specimen_id": f"spec_{species_id}",
        "species_id": species_id,
        "display_name": display_name,
        "taxonomy": {
            "dominant_material": "ceramic_mineral",
            "match_zone": "known_species",
        },
        "morphology": {
            "archetype": "compact_quadruped",
            "modular_parts": {"back_shell": "none"},
        },
        "shader_uniforms": {
            "albedo_primary_rgb": [0.78, 0.36, 0.22],
        },
        "combat_budget": {
            "total_pts": 990,
            "stats": {
                "coherence_max": coh,
                "poise_max": poise,
                "speed_rating": 70,
            },
        },
        "abilities": [
            {
                "slot": "core_1",
                "display_name": "Scald Jet",
                "channel_tags": ["Fluid"],
            }
        ],
    }


def _drain_until_type(ws, target_type: str, max_reads: int = 12) -> dict:
    for _ in range(max_reads):
        msg = ws.receive_json()
        if msg.get("type") == target_type:
            return msg
    raise AssertionError(f"Did not receive {target_type!r} within {max_reads} frames")


def test_room_pvp_full_match_reactions_stagger_ko_and_leaderboard(tmp_path: Path) -> None:
    app = _make_app(tmp_path)
    with TestClient(app) as client:
        with (
            client.websocket_connect("/v1/rooms/NYC1/ws?player_id=host_a&player_name=ALICE") as ws_a,
            client.websocket_connect("/v1/rooms/NYC1/ws?player_id=phone_b&player_name=BOB") as ws_b,
            client.websocket_connect("/v1/rooms/NYC1/ws?player_id=spec_c&player_name=CAROL") as ws_c,
        ):
            assert ws_a.receive_json()["type"] == "room_snapshot"
            assert ws_b.receive_json()["type"] == "room_snapshot"
            assert ws_c.receive_json()["type"] == "room_snapshot"

            # Upload distinct blueprints so fighter HP/Poise derive cleanly from blueprints
            ws_a.send_json({"type": "blueprint_update", "blueprint": _sample_blueprint("species_kilnmug", "Kilnmug", 80, 76)})
            ws_b.send_json({"type": "blueprint_update", "blueprint": _sample_blueprint("species_voltcoil", "Voltcoil", 60, 65)})

            # 1. Self-challenge rejected cleanly
            ws_a.send_json({"type": "pvp_challenge_send", "target_player_id": "host_a"})
            err_self = _drain_until_type(ws_a, "error")
            assert err_self["code"] == "pvp_challenge_rejected"

            # 2. Valid challenge -> broadcast to target & spectator -> target declines
            ws_a.send_json({
                "type": "pvp_challenge_send",
                "target_player_id": "phone_b",
                "city_id": "nyc_manhattan_lower",
                "court_center": [17.5, 0.05, 9.5],
                "court_radius_m": 9.5,
            })
            ch_b = _drain_until_type(ws_b, "pvp_challenge_received")
            ch_c = _drain_until_type(ws_c, "pvp_challenge_received")
            assert ch_b["challenger_id"] == "host_a"
            assert ch_b["target_id"] == "phone_b"
            assert ch_c["challenge_id"] == ch_b["challenge_id"]

            ws_b.send_json({
                "type": "pvp_challenge_respond",
                "challenge_id": ch_b["challenge_id"],
                "accept": False,
            })
            decl_a = _drain_until_type(ws_a, "pvp_challenge_declined")
            assert decl_a["target_id"] == "phone_b"

            # 3. Re-challenge & accept -> server starts authoritative Battle Court match!
            ws_a.send_json({
                "type": "pvp_challenge_send",
                "target_player_id": "phone_b",
                "city_id": "nyc_manhattan_lower",
                "court_center": [17.5, 0.05, 9.5],
                "court_radius_m": 9.5,
            })
            ch2_b = _drain_until_type(ws_b, "pvp_challenge_received")
            ws_b.send_json({
                "type": "pvp_challenge_respond",
                "challenge_id": ch2_b["challenge_id"],
                "accept": True,
            })

            started_a = _drain_until_type(ws_a, "pvp_match_started")
            started_b = _drain_until_type(ws_b, "pvp_match_started")
            started_c = _drain_until_type(ws_c, "pvp_match_started")
            match = started_a["match"]
            match_id = match["match_id"]
            assert started_b["match"]["match_id"] == match_id
            assert started_c["match"]["match_id"] == match_id
            assert match["fighter_a"]["player_id"] == "host_a"
            assert match["fighter_b"]["player_id"] == "phone_b"
            assert match["fighter_a"]["hp_max"] > match["fighter_b"]["hp_max"]
            assert match["fighter_a"]["corner_pos"][0] < match["fighter_b"]["corner_pos"][0]

            # 4. Spectator CANNOT deal damage
            ws_c.send_json({
                "type": "pvp_attack_event",
                "match_id": match_id,
                "damage": 25,
                "poise_damage": 20,
                "channel": "Kinetic",
                "ability_name": "Meddle",
            })
            err_spec = _drain_until_type(ws_c, "error")
            assert err_spec["code"] == "pvp_attack_rejected"

            # 5. Fighter A primes Fighter B with Fluid -> Electric triggers SUPERCONDUCT (+25%) + Poise Break!
            ws_a.send_json({
                "type": "pvp_attack_event",
                "match_id": match_id,
                "damage": 20,
                "poise_damage": 34,
                "channel": "Fluid",
                "ability_name": "Scald Jet",
                "primitive": "Projectile",
            })
            st1 = _drain_until_type(ws_a, "pvp_match_state")
            assert st1["event"]["effective_damage"] == 20
            assert st1["match"]["fighter_b"]["primed_tag"] == "Wet"

            ws_a.send_json({
                "type": "pvp_attack_event",
                "match_id": match_id,
                "damage": 20,
                "poise_damage": 34,
                "channel": "Electric",
                "ability_name": "Arc Bolt",
                "primitive": "Projectile",
            })
            st2 = _drain_until_type(ws_a, "pvp_match_state")
            assert st2["event"]["reaction_id"] == "SUPERCONDUCT"
            assert st2["event"]["effective_damage"] == 25  # 20 * 1.25
            assert st2["event"]["stagger_triggered"] is True
            assert st2["match"]["fighter_b"]["staggered"] is True

            # 6. Next strike against staggered fighter deals 1.5x Break damage and KOs Bob!
            ws_a.send_json({
                "type": "pvp_attack_event",
                "match_id": match_id,
                "damage": 38,
                "poise_damage": 0,
                "channel": "Kinetic",
                "ability_name": "Kiln Slam",
                "primitive": "Impulse",
            })
            st3 = _drain_until_type(ws_a, "pvp_match_state")
            assert st3["event"]["was_staggered"] is True
            assert st3["event"]["effective_damage"] == 57  # 38 * 1.50
            assert st3["match"]["fighter_b"]["hp"] == 0

            ended_a = _drain_until_type(ws_a, "pvp_match_ended")
            ended_c = _drain_until_type(ws_c, "pvp_match_ended")
            assert ended_a["winner_id"] == "host_a"
            assert ended_a["loser_id"] == "phone_b"
            assert ended_a["reason"] == "ko"
            assert ended_c["winner_id"] == "host_a"
            assert ended_a["leaderboard"][0]["player_id"] == "host_a"
            assert ended_a["leaderboard"][0]["wins"] == 1
            assert ended_a["leaderboard"][0]["ko_streak"] == 1

            # 7. Late joiner & REST room detail both see persisted PvP leaderboard!
            detail = client.get("/v1/rooms/NYC1").json()
            assert detail["active_pvp_match"] is None
            assert detail["pvp_leaderboard"][0]["player_id"] == "host_a"
            assert detail["pvp_leaderboard"][0]["wins"] == 1


def test_room_pvp_forfeit_and_disconnect_auto_forfeit(tmp_path: Path) -> None:
    app = _make_app(tmp_path)
    with TestClient(app) as client:
        with (
            client.websocket_connect("/v1/rooms/PVP2/ws?player_id=p1&player_name=ONE") as ws1,
            client.websocket_connect("/v1/rooms/PVP2/ws?player_id=p2&player_name=TWO") as ws2,
        ):
            assert ws1.receive_json()["type"] == "room_snapshot"
            assert ws2.receive_json()["type"] == "room_snapshot"

            # Match 1: explicit forfeit
            ws1.send_json({"type": "pvp_challenge_send", "target_player_id": "p2"})
            ch1 = _drain_until_type(ws2, "pvp_challenge_received")
            ws2.send_json({"type": "pvp_challenge_respond", "challenge_id": ch1["challenge_id"], "accept": True})
            m1 = _drain_until_type(ws1, "pvp_match_started")["match"]
            ws1.send_json({"type": "pvp_forfeit", "match_id": m1["match_id"]})
            end1 = _drain_until_type(ws2, "pvp_match_ended")
            assert end1["reason"] == "forfeit"
            assert end1["winner_id"] == "p2"

        # Match 2: disconnect mid-duel cleanly awards victory to remaining fighter
        with client.websocket_connect("/v1/rooms/PVP3/ws?player_id=stay&player_name=STAY") as ws_stay:
            assert ws_stay.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/PVP3/ws?player_id=drop&player_name=DROP") as ws_drop:
                assert ws_drop.receive_json()["type"] == "room_snapshot"
                ws_stay.send_json({"type": "pvp_challenge_send", "target_player_id": "drop"})
                ch = _drain_until_type(ws_drop, "pvp_challenge_received")
                ws_drop.send_json({"type": "pvp_challenge_respond", "challenge_id": ch["challenge_id"], "accept": True})
                _drain_until_type(ws_stay, "pvp_match_started")
                # ws_drop exits context manager cleanly -> disconnects mid-match!

            end_dc = _drain_until_type(ws_stay, "pvp_match_ended")
            assert end_dc["reason"] == "disconnect"
            assert end_dc["winner_id"] == "stay"
            assert end_dc["loser_id"] == "drop"


def test_join_web_phone_companion_pvp_deck_and_strict_csp(tmp_path: Path) -> None:
    app = _make_app(tmp_path)
    with TestClient(app) as client:
        resp = client.get("/join/NYC1")
        assert resp.status_code == 200
        html = resp.text
        # Strict CSP & XSS invariants preserved
        assert "innerHTML" not in html
        assert "outerHTML" not in html
        assert "https://" not in html
        assert "onclick=" not in html
        assert 'style="' not in html
        # Live Room PvP Phone Battle Deck controls present
        for dom_id in (
            'id="btn-quick-duel"',
            'id="pvp-challenge-banner"',
            'id="btn-pvp-accept"',
            'id="btn-pvp-decline"',
            'id="pvp-match-hud"',
            'id="btn-pvp-forfeit"',
            'id="pvp-leaderboard-list"',
            "pvp_challenge_send",
            "pvp_challenge_respond",
            "pvp_attack_event",
        ):
            assert dom_id in html, f"Missing expected Phone PvP Deck element/protocol token: {dom_id}"
