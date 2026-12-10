"""Comprehensive tests for Shared-Room Co-Op World Boss Raid (`Resonance Anomaly Boss`)
and security & hardening closures.

Covers:
  1. City-matched boss spawns across all 4 cities (`nyc_*`, `tokyo_shibuya`, `london_soho`,
     `seoul_hongdae`), room peer-count HP scaling (1200 + 450*(peers-1), capped at 4800),
     and `boss` inclusion in `room_snapshot` + `GET /v1/rooms/{code}`.
  2. Multi-peer Co-Op Chain Synergy (+25% damage when a DIFFERENT peer strikes within 3.0s;
     no bonus on same-peer hits).
  3. Poise Break Stagger (4.5s window, 2x damage stacking with Co-Op Chain, clean poise recovery).
  4. Boss Defeat broadcast (`boss_defeated_event`) with top contributors leaderboard + `reward_xp: 120`,
     and contributor dictionary cap at 32 entries.
  5. Damage/poise clamping (`1..140`, `0..80`), channel allowlisting, and rate limits
     (`boss_spawn_event`: 2/10s, `boss_damage_event`: 10/s).
  6. `_sanitize_blueprint_payload()` nested dict depth <= 4, max 24 keys per dict,
     and bounded `enrichment` / `discovery_meta` sub-payload size.
  7. + `join_web.py` Co-Op Boss Raid Banner DOM, CSP nonce, zero `innerHTML`,
     zero external URLs/CDNs, non-sticky `pioneer_badge`, and `start_lan_room.sh` env-var `SCANMON_JOIN_URL`.
"""

from __future__ import annotations

import copy
import json
import re
import time
from pathlib import Path
from typing import Any

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.join_web import create_join_web_router
from scanmon_gateway.api.rooms import (
    ALLOWED_TRAINER_APPEARANCE_KEYS,
    BOSS_BASE_HP,
    BOSS_MAX_CONTRIBUTORS,
    BOSS_MAX_HP_CAP,
    BOSS_MAX_POISE,
    BOSS_REWARD_XP,
    BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT,
    MAX_BLUEPRINT_DICT_KEYS,
    MAX_BLUEPRINT_NESTED_DEPTH,
    RoomManager,
    RoomPeer,
    _sanitize_blueprint_payload,
    compute_boss_max_hp,
    create_rooms_router,
    sanitize_trainer_appearance,
    validate_blueprint_payload,
)
from scanmon_gateway.config import GatewaySettings

REPO_ROOT = Path(__file__).resolve().parents[3]
GOLDEN_BLUEPRINTS_PATH = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "golden_blueprints.json"
WAVE5_BLUEPRINTS_PATH = REPO_ROOT / "client" / "godot-app" / "assets" / "fixtures" / "wave5_discovered_species.json"
START_LAN_SCRIPT = REPO_ROOT / "tools" / "start_lan_room.sh"


def _make_rooms_app(
    *,
    lan_token: str | None = None,
    room_manager: RoomManager | None = None,
) -> tuple[FastAPI, RoomManager]:
    app = FastAPI(title="Scanmon Co-Op Boss Raid Test App")
    router = create_rooms_router(lan_token=lan_token, room_manager=room_manager)
    app.include_router(router)
    manager: RoomManager = getattr(router, "room_manager")
    return app, manager


def _load_fixture_blueprint(species_id: str) -> dict[str, Any]:
    for path in (GOLDEN_BLUEPRINTS_PATH, WAVE5_BLUEPRINTS_PATH):
        if path.exists():
            data = json.loads(path.read_text(encoding="utf-8"))
            for bp in data.get("blueprints", []):
                if bp.get("species_id") == species_id:
                    return copy.deepcopy(bp)
    raise AssertionError(f"Fixture blueprint not found: {species_id!r}")


# ---------------------------------------------------------------------------
# 1. City-Matched Boss Spawn, HP Scaling & Room Snapshot Sync
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("city_id", "expected_name", "expected_species", "expected_mat", "expected_pos", "expected_wps"),
    [
        (
            "nyc_manhattan_lower",
            "BOILER-HYDRANT LEVIATHAN",
            "boss_nyc_boiler_hydrant",
            "metal_alloy",
            [0.0, 0.0, 8.0],
            ("steam_valve", "boiler_core"),
        ),
        (
            "nyc_washington_sq",
            "BOILER-HYDRANT LEVIATHAN",
            "boss_nyc_boiler_hydrant",
            "metal_alloy",
            [0.0, 0.0, 8.0],
            ("steam_valve", "boiler_core"),
        ),
        (
            "tokyo_shibuya",
            "JIHANKI-REX",
            "boss_tokyo_jihanki_rex",
            "optical_glass",
            [0.0, 0.0, 6.0],
            ("drink_bay", "coin_core"),
        ),
        (
            "london_soho",
            "CHRONO-BOX SOVEREIGN",
            "boss_london_chrono_box",
            "metal_alloy",
            [0.0, 0.0, 4.0],
            ("opal_crown", "clock_core"),
        ),
        (
            "seoul_hongdae",
            "AMPSTACK-KAIJU",
            "boss_seoul_ampstack_kaiju",
            "wood_composite",
            [0.0, 0.0, 6.0],
            ("subwoofer", "cassette_core"),
        ),
    ],
)
def test_boss_spawn_city_presets_and_snapshot_sync(
    city_id: str,
    expected_name: str,
    expected_species: str,
    expected_mat: str,
    expected_pos: list[float],
    expected_wps: tuple[str, str],
) -> None:
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/RAID/ws?player_id=p1&player_name=ALEX") as ws1:
            snap1 = ws1.receive_json()
            assert snap1["type"] == "room_snapshot"
            assert "boss" in snap1
            assert snap1["boss"]["active"] is False
            assert "community_milestone" in snap1["boss"]

            ws1.send_json({"type": "boss_spawn_event", "city_id": city_id})
            ev1 = ws1.receive_json()
            assert ev1["type"] == "boss_state_event"
            assert ev1["spawned_new"] is True
            boss = ev1["boss"]
            assert boss["active"] is True
            assert boss["display_name"] == expected_name
            assert boss["species_id"] == expected_species
            assert boss["material_family"] == expected_mat
            assert boss["position"] == expected_pos
            assert 12.0 <= boss["height_m"] <= 13.5
            assert boss["hp"] == BOSS_BASE_HP == 1200
            assert boss["max_hp"] == 1200
            assert boss["poise"] == BOSS_MAX_POISE == 400
            assert boss["max_poise"] == 400
            assert boss["reward_xp"] == BOSS_REWARD_XP == 150
            assert len(boss["weakpoints"]) == 2
            assert tuple(wp["id"] for wp in boss["weakpoints"]) == expected_wps
            for wp in boss["weakpoints"]:
                assert wp["hp"] == wp["max_hp"] > 0
                assert wp["broken"] is False
                assert isinstance(wp["label"], str) and len(wp["label"]) >= 5
            assert boss["community_milestone"]["allies_count"] >= 1

            # Late-joining peer receives active boss + weakpoints right in room_snapshot
            with client.websocket_connect("/v1/rooms/RAID/ws?player_id=p2&player_name=MAYA") as ws2:
                snap2 = ws2.receive_json()
                assert snap2["type"] == "room_snapshot"
                assert snap2["boss"]["active"] is True
                assert snap2["boss"]["display_name"] == expected_name
                assert snap2["boss"]["boss_id"] == boss["boss_id"]
                assert len(snap2["boss"]["weakpoints"]) == 2
                assert snap2["boss"]["community_milestone"]["allies_count"] == 2
                assert ws1.receive_json()["type"] == "peer_joined"

                # REST detail also includes authoritative boss state & weakpoints
                detail = client.get("/v1/rooms/RAID").json()
                assert detail["boss"]["active"] is True
                assert detail["boss"]["species_id"] == expected_species
                assert len(detail["boss"]["weakpoints"]) == 2


def test_boss_hp_scales_with_peer_count_and_caps_at_4800() -> None:
    assert compute_boss_max_hp(1) == 1200
    assert compute_boss_max_hp(2) == 1650
    assert compute_boss_max_hp(3) == 2100
    assert compute_boss_max_hp(9) == 4800
    assert compute_boss_max_hp(16) == BOSS_MAX_HP_CAP == 4800

    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/SCAL/ws?player_id=p1&player_name=ALEX") as ws1:
            assert ws1.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/SCAL/ws?player_id=p2&player_name=MAYA") as ws2:
                assert ws2.receive_json()["type"] == "room_snapshot"
                assert ws1.receive_json()["type"] == "peer_joined"
                with client.websocket_connect("/v1/rooms/SCAL/ws?player_id=p3&player_name=DEVON") as ws3:
                    assert ws3.receive_json()["type"] == "room_snapshot"
                    assert ws1.receive_json()["type"] == "peer_joined"
                    assert ws2.receive_json()["type"] == "peer_joined"

                    ws1.send_json({"type": "boss_spawn_event", "city_id": "tokyo_shibuya"})
                    for ws in (ws1, ws2, ws3):
                        msg = ws.receive_json()
                        assert msg["type"] == "boss_state_event"
                        assert msg["boss"]["max_hp"] == 2100
                        assert msg["boss"]["hp"] == 2100


# ---------------------------------------------------------------------------
# 2. Multi-Peer Co-Op Chain (+25%), Poise Break Stagger (2x) & Victory Reward
# ---------------------------------------------------------------------------


def test_coop_chain_synergy_poise_break_stagger_and_defeat_reward() -> None:
    app, manager = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/COOP/ws?player_id=p1&player_name=ALEX") as ws1:
            assert ws1.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/COOP/ws?player_id=p2&player_name=MAYA") as ws2:
                assert ws2.receive_json()["type"] == "room_snapshot"
                assert ws1.receive_json()["type"] == "peer_joined"

                # Spawn boss (2 peers => max_hp = 1650, max_poise = 400)
                ws1.send_json({"type": "boss_spawn_event", "city_id": "nyc_manhattan_lower"})
                b1 = ws1.receive_json()
                b2 = ws2.receive_json()
                assert b1["boss"]["max_hp"] == 1650 and b2["boss"]["max_hp"] == 1650

                # Hit 1 (ALEX): 100 dmg, 80 poise -> NO co-op chain yet
                ws1.send_json({"type": "boss_damage_event", "damage": 100, "poise_damage": 80, "channel": "Electric"})
                h1_a = ws1.receive_json()
                h1_b = ws2.receive_json()
                assert h1_a["type"] == "boss_state_event" and h1_b["type"] == "boss_state_event"
                assert h1_a["last_hit"]["effective_damage"] == 100
                assert h1_a["last_hit"]["coop_chain_triggered"] is False
                assert h1_a["boss"]["hp"] == 1550
                assert h1_a["boss"]["poise"] == 320
                assert h1_a["boss"]["coop_chain_count"] == 0

                # Hit 2 (MAYA within 3.0s): 100 dmg * 1.25 = 125 dmg! Co-Op Chain x1!
                ws2.send_json({"type": "boss_damage_event", "damage": 100, "poise_damage": 80, "channel": "Optical"})
                h2_a = ws1.receive_json()
                h2_b = ws2.receive_json()
                assert h2_a["last_hit"]["coop_chain_triggered"] is True
                assert h2_a["last_hit"]["effective_damage"] == 125
                assert h2_a["boss"]["coop_chain_count"] == 1
                assert h2_a["boss"]["hp"] == 1425
                assert h2_a["boss"]["poise"] == 240
                assert h2_b["boss"]["hp"] == 1425

                # Hit 3 (MAYA again - same peer): NO +25% bonus!
                ws2.send_json({"type": "boss_damage_event", "damage": 80, "poise_damage": 80, "channel": "Kinetic"})
                h3_a = ws1.receive_json()
                _ = ws2.receive_json()
                assert h3_a["last_hit"]["coop_chain_triggered"] is False
                assert h3_a["last_hit"]["effective_damage"] == 80
                assert h3_a["boss"]["hp"] == 1345
                assert h3_a["boss"]["poise"] == 160

                # Hit 4 (ALEX): 80 poise -> 80 remaining; Hit 5 (MAYA): 80 poise -> 0 => STAGGERED (4.5s)!
                ws1.send_json({"type": "boss_damage_event", "damage": 80, "poise_damage": 80, "channel": "Electric"})
                h4 = ws1.receive_json()
                _ = ws2.receive_json()
                assert h4["last_hit"]["coop_chain_triggered"] is True
                assert h4["last_hit"]["effective_damage"] == 100
                assert h4["boss"]["poise"] == 80
                assert h4["boss"]["staggered"] is False

                ws2.send_json({"type": "boss_damage_event", "damage": 80, "poise_damage": 80, "channel": "Thermal"})
                h5 = ws1.receive_json()
                _ = ws2.receive_json()
                assert h5["last_hit"]["stagger_triggered"] is True
                assert h5["boss"]["poise"] == 0
                assert h5["boss"]["staggered"] is True
                assert h5["boss"]["stagger_remaining_s"] > 3.5

                # Hit 6 (ALEX while STAGGERED + Co-Op Chain!): 100 * 1.25 = 125 * 2 = 250 damage!!
                hp_before_stagger_hit = h5["boss"]["hp"]
                ws1.send_json({"type": "boss_damage_event", "damage": 100, "poise_damage": 40, "channel": "Electric"})
                h6 = ws1.receive_json()
                _ = ws2.receive_json()
                assert h6["last_hit"]["was_staggered"] is True
                assert h6["last_hit"]["coop_chain_triggered"] is True
                assert h6["last_hit"]["effective_damage"] == 250
                assert h6["boss"]["hp"] == hp_before_stagger_hit - 250

                # Finish boss off cleanly -> both peers receive boss_state_event + boss_defeated_event!
                # Use alternating max strikes (140 * 1.25 * 2 = 350 dmg each while staggered!)
                defeated_msgs: list[dict[str, Any]] = []
                turn = 0
                while True:
                    attacker_ws = ws2 if (turn % 2 == 0) else ws1
                    turn += 1
                    attacker_ws.send_json({"type": "boss_damage_event", "damage": 140, "poise_damage": 0, "channel": "Kinetic"})
                    m1 = ws1.receive_json()
                    m2 = ws2.receive_json()
                    assert m1["type"] == "boss_state_event" and m2["type"] == "boss_state_event"
                    if m1["boss"]["hp"] <= 0:
                        d1 = ws1.receive_json()
                        d2 = ws2.receive_json()
                        defeated_msgs = [d1, d2]
                        break
                    assert turn < 15, "Boss should have been defeated cleanly"

                for dmsg in defeated_msgs:
                    assert dmsg["type"] == "boss_defeated_event"
                    assert dmsg["reward_xp"] == BOSS_REWARD_XP == 150
                    assert dmsg["defeated_count"] == 1
                    assert dmsg["display_name"] == "BOILER-HYDRANT LEVIATHAN"
                    assert dmsg["community_milestone"]["raids_cleared"] == 1
                    assert dmsg["community_milestone"]["total_damage"] >= 1650
                    top = dmsg["top_contributors"]
                    assert len(top) == 2
                    assert top[0]["damage"] >= top[1]["damage"]
                    assert {e["callsign"] for e in top} == {"ALEX", "MAYA"}

                # Verify stagger recovery behavior on a fresh boss using explicit monotonic timestamps
                room = manager._rooms["COOP"]
                t0 = time.monotonic()
                manager.spawn_boss_for_room(room, "seoul_hongdae", now_mono=t0)
                peer1 = room.peers["p1"]
                # Break poise in 5 hits of 80
                for idx in range(5):
                    manager.apply_boss_damage(
                        room, peer1, raw_damage=10, raw_poise_damage=80, raw_channel="Acoustic", now_mono=t0 + idx * 0.1
                    )
                assert room.boss.is_staggered(t0 + 1.0) is True
                # After 4.5s window expires, next hit recovers poise cleanly
                summary_after, hit_after, _ = manager.apply_boss_damage(
                    room, peer1, raw_damage=20, raw_poise_damage=10, raw_channel="Acoustic", now_mono=t0 + 6.0
                )
                assert summary_after is not None and hit_after is not None
                assert hit_after["was_staggered"] is False
                assert summary_after["poise"] == BOSS_MAX_POISE - 10


# ---------------------------------------------------------------------------
# 3. Damage Clamping, Contributors 32-Cap & Rate Limits
# ---------------------------------------------------------------------------


def test_boss_damage_clamping_channel_allowlist_and_rate_limits() -> None:
    app, manager = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/HARD/ws?player_id=p1&player_name=CLAMP") as ws:
            assert ws.receive_json()["type"] == "room_snapshot"

            # Damage before spawn -> boss_not_active error
            ws.send_json({"type": "boss_damage_event", "damage": 50, "poise_damage": 20, "channel": "Kinetic"})
            err0 = ws.receive_json()
            assert err0["type"] == "error" and err0["code"] == "boss_not_active"

            # Spawn boss #1 and #2 (burst=2 succeeds), 3rd rapid spawn trips rate_limited (max 2/10s)
            ws.send_json({"type": "boss_spawn_event", "city_id": "london_soho"})
            assert ws.receive_json()["type"] == "boss_state_event"
            ws.send_json({"type": "boss_spawn_event", "city_id": "london_soho"})
            assert ws.receive_json()["type"] == "boss_state_event"
            ws.send_json({"type": "boss_spawn_event", "city_id": "london_soho"})
            rl_spawn = ws.receive_json()
            assert rl_spawn["type"] == "error" and rl_spawn["code"] == "rate_limited"

            # Extreme damage/poise values clamped strictly to [1..140] and [0..80]; bogus channel -> Kinetic
            ws.send_json({"type": "boss_damage_event", "damage": 999999, "poise_damage": 5000, "channel": "LaserNuke"})
            ev_hi = ws.receive_json()
            assert ev_hi["type"] == "boss_state_event"
            assert ev_hi["last_hit"]["base_damage"] == 140
            assert ev_hi["last_hit"]["poise_damage"] == 80
            assert ev_hi["last_hit"]["channel"] == "Kinetic"

            ws.send_json({"type": "boss_damage_event", "damage": -40, "poise_damage": -10, "channel": "Optical"})
            ev_lo = ws.receive_json()
            assert ev_lo["last_hit"]["base_damage"] == 1
            assert ev_lo["last_hit"]["poise_damage"] == 0
            assert ev_lo["last_hit"]["channel"] == "Optical"

            # Burst spam boss_damage_event > 10/sec triggers rate_limited cleanly
            hit_rate_limit = False
            for _ in range(14):
                ws.send_json({"type": "boss_damage_event", "damage": 5, "poise_damage": 0, "channel": "Kinetic"})
            ws.send_json({"type": "ping", "client_time_ms": 42})
            while True:
                msg = ws.receive_json()
                if msg.get("type") == "error" and msg.get("code") == "rate_limited":
                    hit_rate_limit = True
                if msg.get("type") == "pong" and msg.get("client_time_ms") == 42:
                    break
            assert hit_rate_limit, "Expected boss_damage_event to trip 10/sec rate limit"

            # Contributors ledger strictly capped at 32 entries
            room = manager._rooms["HARD"]
            t_now = time.monotonic()
            room.boss.active = False
            manager.spawn_boss_for_room(room, "nyc_manhattan_lower", now_mono=t_now)
            room.boss.hp = 10_000
            room.boss.max_hp = 10_000
            for idx in range(40):
                fake_peer = RoomPeer(player_id=f"u{idx}", player_name=f"RAIDER_{idx:02d}", websocket=None)  # type: ignore[arg-type]
                manager.apply_boss_damage(
                    room, fake_peer, raw_damage=10 + (idx % 30), raw_poise_damage=0, raw_channel="Kinetic", now_mono=t_now + idx * 0.01
                )
            assert len(room.boss.contributors) <= BOSS_MAX_CONTRIBUTORS == 32


# ---------------------------------------------------------------------------
# 4. Recursive Blueprint Sanitization (Depth <= 4, Keys <= 24)
# ---------------------------------------------------------------------------


def test_audit05_p2_6_blueprint_nested_depth_and_key_caps() -> None:
    # 1. All legitimate fixture blueprints (including shallow enrichment & discovery_meta) PASS
    for sid in ("species_kilnmug", "species_voltcoil", "species_lumenfacet", "species_tockwind", "species_strumhollow"):
        bp = _load_fixture_blueprint(sid)
        bp["enrichment"] = {"tagline": "Sculpted city companion", "lore": {"district": "Wash Sq", "tier": 1}}
        bp["discovery_meta"] = {"source": "fixture", "verified": True}
        ok, err = validate_blueprint_payload(bp)
        assert ok, f"Legitimate blueprint {sid} failed validation: {err}"
        sanitized, serr = _sanitize_blueprint_payload(bp)
        assert sanitized is not None and serr == ""

    bp_base = _load_fixture_blueprint("species_kilnmug")

    # 2. Excessive nested dict depth (> 4) inside `enrichment` is REJECTED
    bp_deep = copy.deepcopy(bp_base)
    bp_deep["enrichment"] = {"l1": {"l2": {"l3": {"l4": "too_deep"}}}}
    ok_deep, err_deep = validate_blueprint_payload(bp_deep)
    assert ok_deep is False
    assert "depth" in err_deep.lower()

    # 3. Excessive key count (> 24 keys per dict) inside `discovery_meta` is REJECTED
    bp_wide = copy.deepcopy(bp_base)
    bp_wide["discovery_meta"] = {f"k{i}": f"val_{i}" for i in range(MAX_BLUEPRINT_DICT_KEYS + 1)}
    ok_wide, err_wide = validate_blueprint_payload(bp_wide)
    assert ok_wide is False
    assert "key cap" in err_wide.lower()

    # 4. exact reproducer: 40 x 500B nested strings inside `enrichment` is REJECTED
    bp_repro = copy.deepcopy(bp_base)
    bp_repro["enrichment"] = {f"junk_{i}": "X" * 480 for i in range(40)}
    ok_repro, _ = validate_blueprint_payload(bp_repro)
    assert ok_repro is False

    # 5. Even 16 x 450B (~7.2 KB) inside `enrichment` exceeds MAX_BLUEPRINT_META_BYTES (4096) -> REJECTED
    bp_meta_big = copy.deepcopy(bp_base)
    bp_meta_big["enrichment"] = {f"chunk_{i}": "A" * 450 for i in range(16)}
    ok_meta_big, err_meta_big = validate_blueprint_payload(bp_meta_big)
    assert ok_meta_big is False
    assert "enrichment" in err_meta_big.lower()

    # 6. Also verified live over WS `blueprint_update`
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/P26T/ws?player_id=p1") as ws:
            assert ws.receive_json()["type"] == "room_snapshot"
            ws.send_json({"type": "blueprint_update", "blueprint": bp_deep})
            e1 = ws.receive_json()
            assert e1["type"] == "error" and e1["code"] == "invalid_blueprint"
            ws.send_json({"type": "blueprint_update", "blueprint": bp_wide})
            e2 = ws.receive_json()
            assert e2["type"] == "error" and e2["code"] == "invalid_blueprint"

    assert MAX_BLUEPRINT_NESTED_DEPTH == 4
    assert MAX_BLUEPRINT_DICT_KEYS == 24


# ---------------------------------------------------------------------------
# 5. Phone Companion Co-Op Boss DOM, CSP/Zero-CDN & Closure
# ---------------------------------------------------------------------------


def test_join_web_coop_boss_ui_csp_zero_cdn_and_p2_5_fixes(tmp_path: Path) -> None:
    settings = GatewaySettings(
        vision_provider="fixture",
        db_path=tmp_path / "boss_join_test.sqlite3",
        blob_dir=tmp_path / "blobs",
        daily_budget_usd=5.0,
        allow_lan=False,
    )
    app = create_app(settings=settings)
    mounted_paths = {getattr(r, "path", "") for r in app.routes}
    if "/join" not in mounted_paths:
        app.include_router(create_join_web_router(settings))

    with TestClient(app) as client:
        res1 = client.get("/join/NYC1")
        res2 = client.get("/join/NYC1")
        assert res1.status_code == 200 and res2.status_code == 200

        # Per-request distinct cryptographic CSP nonces
        n1 = re.search(r"script-src 'nonce-([A-Za-z0-9_\-]+)'", res1.headers["content-security-policy"])
        n2 = re.search(r"script-src 'nonce-([A-Za-z0-9_\-]+)'", res2.headers["content-security-policy"])
        assert n1 is not None and n2 is not None and n1.group(1) != n2.group(1)

        html = res1.text
        # Zero innerHTML, zero external URLs/CDNs, zero inline handlers
        assert "innerHTML" not in html
        assert "outerHTML" not in html
        assert "https://" not in html
        assert "http://" not in html
        assert "onclick=" not in html
        assert ' style="' not in html

        # Co-Op Boss Raid Banner, Kaiju Weakpoints & Community Milestone DOM + WS protocol wiring
        for marker in (
            'id="coop-boss-banner"',
            'id="boss-name-label"',
            'id="boss-material-badge"',
            'id="boss-hp-fill"',
            'id="boss-poise-fill"',
            'id="boss-chain-badge"',
            'id="boss-weakpoints-wrap"',
            'id="boss-weakpoints-grid"',
            'id="boss-shatter-strip"',
            'id="boss-contributors-row"',
            'id="boss-milestone-box"',
            'id="boss-milestone-goal"',
            'id="boss-milestone-fill"',
            'id="boss-milestone-chips"',
            'id="btn-summon-raid"',
            'id="btn-coop-strike"',
            "SUMMON RAID",
            "CO-OP STRIKE",
            "COMMUNITY MILESTONE",
            "boss_spawn_event",
            "boss_damage_event",
            "boss_state_event",
            "boss_weakpoint_broken_event",
            "boss_defeated_event",
            "weakpoint_id",
        ):
            assert marker in html, f"Missing Co-Op Boss marker {marker!r} in /join HTML"

        # stop OR-ing existing.pioneer_badge (trust server boolean directly!)
        assert "existing.pioneer_badge = Boolean(msg.pioneer_badge);" in html
        assert "msg.pioneer_badge || existing.pioneer_badge" not in html

    # tools/start_lan_room.sh passes JOIN_URL via SCANMON_JOIN_URL env var, NEVER CLI argv
    script_text = START_LAN_SCRIPT.read_text(encoding="utf-8")
    assert 'SCANMON_JOIN_URL="$JOIN_URL"' in script_text
    assert 'os.environ.pop("SCANMON_JOIN_URL"' in script_text
    # Ensure "$JOIN_URL" is not passed as a positional argument after `python -`
    exec_lines = [ln for ln in script_text.splitlines() if "uv run python -" in ln]
    assert len(exec_lines) == 1
    after_python = exec_lines[0].split("uv run python -", 1)[1]
    assert "$JOIN_URL" not in after_python


# ---------------------------------------------------------------------------
# 6. Non-Standard JSON Infinity / NaN Fuzz Hardening
# ---------------------------------------------------------------------------


def test_audit06_p2_1_infinity_and_nan_fuzz_never_raises_overflow() -> None:
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/FUZZ/ws?player_id=p1&player_name=FUZZ1") as ws1:
            assert ws1.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/FUZZ/ws?player_id=p2&player_name=FUZZ2") as ws2:
                assert ws2.receive_json()["type"] == "room_snapshot"
                assert ws1.receive_json()["type"] == "peer_joined"

                # Raw non-standard JSON Infinity / -Infinity / NaN in ability_event
                for bad_num in ("Infinity", "-Infinity", "NaN"):
                    raw_ability = (
                        '{"type":"ability_event","channel":"Electric",'
                        f'"origin":[{bad_num},0.5,{bad_num}],"forward":[{bad_num},0,1],'
                        f'"radius_m":{bad_num},"magnitude_milli":{bad_num},"display_name":"FuzzStrike"}}'
                    )
                    ws1.send_text(raw_ability)
                    ev = ws2.receive_json()
                    assert ev["type"] == "peer_ability_event"
                    assert ev["magnitude_milli"] == 2400
                    assert ev["radius_m"] == 2.4
                    assert all(isinstance(v, (int, float)) for v in ev["origin"])

                # Raw non-standard JSON Infinity / -Infinity / NaN in world_reaction_event
                for idx, bad_num in enumerate(("Infinity", "-Infinity", "NaN")):
                    raw_world = (
                        '{"type":"world_reaction_event",'
                        f'"prop_id":"hyd_fuzz_{idx}","reaction_kind":"HYDRANT_RUPTURE",'
                        f'"pos":[{bad_num},0,{bad_num}],"state":"WET","ttl_ticks":{bad_num}}}'
                    )
                    ws1.send_text(raw_world)
                    wr = ws2.receive_json()
                    assert wr["type"] == "world_reaction_event"
                    assert wr["prop_id"] == f"hyd_fuzz_{idx}"
                    assert wr["ttl_ticks"] == 1800

                # Connection stays completely healthy afterward!
                ws1.send_json({"type": "ping", "client_time_ms": 999})
                pong = ws1.receive_json()
                assert pong["type"] == "pong" and pong["client_time_ms"] == 999


# ---------------------------------------------------------------------------
# 7. Custom Human Trainer Sync (`trainer_appearance_update`, `control_mode`, `squad_positions`)
# ---------------------------------------------------------------------------


def test_trainer_appearance_sanitization_broadcast_and_state_sync() -> None:
    # Unit sanitizer allowlist & image rejection checks
    clean, err = sanitize_trainer_appearance(
        {
            "hair_style": "UNDERCUT_01",
            "outfit_style": "soho-trench",
            "colorway_id": "amber_slate",
            "skin_tone_idx": 99,  # clamps to 7
            "scanner_finish": "leica_silver",
            "squad_species": [
                "species_kilnmug",
                "../../evil_traversal",
                "species_voltcoil",
                "species_shutterhop",
                "species_extra_fourth_dropped",
            ],
            "control_mode": "synchro",
            "unknown_xss_key": "<script>alert(1)</script>",
        }
    )
    assert err == "" and clean is not None
    assert set(clean.keys()) == ALLOWED_TRAINER_APPEARANCE_KEYS
    assert clean["hair_style"] == "undercut_01"
    assert clean["outfit_style"] == "soho-trench"
    assert clean["skin_tone_idx"] == 7
    assert clean["squad_species"] == ["species_kilnmug", "species_voltcoil", "species_shutterhop"]
    assert clean["control_mode"] == "synchro"
    assert "unknown_xss_key" not in clean

    bad_img, img_err = sanitize_trainer_appearance({"raw_image": "abc"})
    assert bad_img is None and "forbidden" in img_err.lower()

    bad_uri, uri_err = sanitize_trainer_appearance({"hair_style": "data:image/png;base64,AAA"})
    assert bad_uri is None and "forbidden" in uri_err.lower()

    # Live multi-peer WS broadcast + snapshot & late-joiner sync + rate limiting
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/TRNR/ws?player_id=p1&player_name=ALEX") as ws1:
            snap1 = ws1.receive_json()
            assert snap1["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/TRNR/ws?player_id=p2&player_name=MAYA") as ws2:
                snap2 = ws2.receive_json()
                assert snap2["type"] == "room_snapshot"
                assert "trainer_appearance" in snap2["peers"][0]
                assert snap2["peers"][0]["control_mode"] == "trainer"
                joined_p2 = ws1.receive_json()
                assert joined_p2["type"] == "peer_joined"
                assert "trainer_appearance" in joined_p2["peer"]

                # Send trainer_appearance_update with extra junk keys & >3 squad species -> sanitized & broadcast!
                ws1.send_json(
                    {
                        "type": "trainer_appearance_update",
                        "trainer_appearance": {
                            "hair_style": "bob_cut",
                            "outfit_style": "hongdae_bomber",
                            "colorway_id": "cobalt_gold",
                            "skin_tone_idx": 4,
                            "scanner_finish": "titanium_brass",
                            "squad_species": [
                                "species_kilnmug",
                                "species_voltcoil",
                                "species_tockwind",
                                "species_dropped",
                            ],
                            "control_mode": "synchro",
                            "evil_extra": "should_be_stripped",
                        },
                    }
                )
                upd = ws2.receive_json()
                assert upd["type"] == "peer_trainer_updated"
                assert upd["player_id"] == "p1"
                assert upd["control_mode"] == "synchro"
                ta = upd["trainer_appearance"]
                assert set(ta.keys()) == ALLOWED_TRAINER_APPEARANCE_KEYS
                assert ta["hair_style"] == "bob_cut"
                assert ta["outfit_style"] == "hongdae_bomber"
                assert ta["colorway_id"] == "cobalt_gold"
                assert ta["skin_tone_idx"] == 4
                assert ta["scanner_finish"] == "titanium_brass"
                assert ta["squad_species"] == ["species_kilnmug", "species_voltcoil", "species_tockwind"]
                assert ta["control_mode"] == "synchro"

                # state_update with optional control_mode + squad_positions (clamped to <=3 finite vec3s)
                ws1.send_json(
                    {
                        "type": "state_update",
                        "pos": [4.0, 0.05, -2.0],
                        "yaw": 0.5,
                        "vel": [1.0, 0.0],
                        "control_mode": "trainer",
                        "squad_positions": [
                            [3.0, 0.0, -2.5],
                            [5.0, 0.0, -2.5],
                            [4.0, 0.0, -3.5],
                            [99.0, 99.0, 99.0],  # 4th dropped!
                        ],
                    }
                )
                st = ws2.receive_json()
                assert st["type"] == "peer_state"
                assert st["control_mode"] == "trainer"
                assert len(st["squad_positions"]) == 3
                assert st["squad_positions"][0] == [3.0, 0.0, -2.5]

                # Late-joining peer receives p1's synced trainer_appearance & squad_positions in room_snapshot
                with client.websocket_connect("/v1/rooms/TRNR/ws?player_id=p3&player_name=SORA") as ws3:
                    snap3 = ws3.receive_json()
                    by_pid = {p["player_id"]: p for p in snap3["peers"]}
                    assert by_pid["p1"]["trainer_appearance"]["outfit_style"] == "hongdae_bomber"
                    assert by_pid["p1"]["control_mode"] == "trainer"
                    assert len(by_pid["p1"]["squad_positions"]) == 3

                # Burst spam trainer_appearance_update trips rate_limited cleanly
                hit_rl = False
                for _ in range(8):
                    ws1.send_json({"type": "trainer_appearance_update", "trainer_appearance": {"skin_tone_idx": 1}})
                ws1.send_json({"type": "ping", "client_time_ms": 55})
                while True:
                    m = ws1.receive_json()
                    if m.get("type") == "error" and m.get("code") == "rate_limited":
                        hit_rl = True
                    if m.get("type") == "pong" and m.get("client_time_ms") == 55:
                        break
                assert hit_rl, "Expected trainer_appearance_update to enforce rate limit"


# ---------------------------------------------------------------------------
# 8. Kaiju Weakpoint Targeting, 2x Break Stagger, Fuzzing & Community Milestones
# ---------------------------------------------------------------------------


def test_kaiju_weakpoint_shatter_2x_stagger_fuzzing_and_milestones() -> None:
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        with client.websocket_connect("/v1/rooms/KAIJ/ws?player_id=p1&player_name=ALEX") as ws1:
            assert ws1.receive_json()["type"] == "room_snapshot"
            with client.websocket_connect("/v1/rooms/KAIJ/ws?player_id=p2&player_name=MAYA") as ws2:
                assert ws2.receive_json()["type"] == "room_snapshot"
                assert ws1.receive_json()["type"] == "peer_joined"

                # Spawn Tokyo Kaiju JIHANKI-REX (2 peers => max_hp = 1650; drink_bay = 495 HP, coin_core = 578 HP)
                ws1.send_json({"type": "boss_spawn_event", "city_id": "tokyo_shibuya"})
                sp1 = ws1.receive_json()
                _ = ws2.receive_json()
                boss = sp1["boss"]
                assert boss["display_name"] == "JIHANKI-REX"
                assert boss["species_id"] == "boss_tokyo_jihanki_rex"
                wp_by_id = {w["id"]: w for w in boss["weakpoints"]}
                assert set(wp_by_id.keys()) == {"drink_bay", "coin_core"}
                drink_max = wp_by_id["drink_bay"]["max_hp"]

                # Fuzz invalid weakpoint_id (bogus string, traversal, non-string) -> falls back gracefully to body hit!
                ws1.send_json(
                    {
                        "type": "boss_damage_event",
                        "damage": 40,
                        "poise_damage": 0,
                        "channel": "Kinetic",
                        "weakpoint_id": "../../not_a_real_weakpoint",
                    }
                )
                fuzz_ev = ws1.receive_json()
                _ = ws2.receive_json()
                assert fuzz_ev["type"] == "boss_state_event"
                assert fuzz_ev["last_hit"]["weakpoint_id"] is None
                assert fuzz_ev["last_hit"]["weakpoint_broken"] is False
                # Neither weakpoint took damage from invalid target
                for w in fuzz_ev["boss"]["weakpoints"]:
                    assert w["hp"] == w["max_hp"] and w["broken"] is False

                # Now focus-fire intact weakpoint `drink_bay` with 0 poise_damage -> shatter triggers immediate 2x STAGGER!
                shatter_seen_1 = None
                shatter_seen_2 = None
                turn = 0
                while shatter_seen_1 is None and turn < 8:
                    attacker = ws2 if (turn % 2 == 0) else ws1
                    turn += 1
                    attacker.send_json(
                        {
                            "type": "boss_damage_event",
                            "damage": 140,
                            "poise_damage": 0,
                            "channel": "Electric",
                            "weakpoint_id": "drink_bay",
                        }
                    )
                    st1 = ws1.receive_json()
                    st2 = ws2.receive_json()
                    assert st1["type"] == "boss_state_event" and st2["type"] == "boss_state_event"
                    if st1["last_hit"]["weakpoint_broken"]:
                        shatter_seen_1 = ws1.receive_json()
                        shatter_seen_2 = ws2.receive_json()
                        # Stagger triggered immediately even though poise_damage was 0!
                        assert st1["last_hit"]["stagger_triggered"] is True
                        assert st1["boss"]["staggered"] is True
                        assert st1["boss"]["stagger_remaining_s"] > 3.5

                assert shatter_seen_1 is not None and shatter_seen_2 is not None
                for sev in (shatter_seen_1, shatter_seen_2):
                    assert sev["type"] == "boss_weakpoint_broken_event"
                    assert sev["weakpoint_id"] == "drink_bay"
                    assert sev["weakpoint_label"] == "Chilled Drink Bay"
                    assert sev["stagger_triggered"] is True
                    assert sev["bonus_milestone_credit"] == BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT == 250
                    assert sev["community_milestone"]["weakpoints_broken"] == 1
                    assert sev["community_milestone"]["allies_count"] == 2
                    assert sev["community_milestone"]["total_damage"] >= drink_max + 250

                # Striking already-broken `drink_bay` again does NOT double-break or emit a second shatter event!
                ws1.send_json(
                    {
                        "type": "boss_damage_event",
                        "damage": 100,
                        "poise_damage": 0,
                        "channel": "Optical",
                        "weakpoint_id": "drink_bay",
                    }
                )
                post_break = ws1.receive_json()
                _ = ws2.receive_json()
                assert post_break["type"] == "boss_state_event"
                assert post_break["last_hit"]["weakpoint_id"] is None
                assert post_break["last_hit"]["weakpoint_broken"] is False
                # Verify 2x stagger damage applied on this hit!
                assert post_break["last_hit"]["was_staggered"] is True
                assert post_break["last_hit"]["effective_damage"] >= 200
                assert post_break["boss"]["community_milestone"]["weakpoints_broken"] == 1
