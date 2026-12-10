"""Plaza Ball in shared rooms: kick ordering, the goal tally and late-join sync.

Covers:
  1. `room_snapshot` carries the ball at the centre spot with an empty tally.
  2. `ball_kick` gets the next sequence number and reaches every socket, the kicker included.
  3. `ball_goal` is accepted from the last kicker only, credits that kicker, puts the ball back on
     the centre spot and reaches every socket. A stale or foreign report is answered with the ball
     as the room knows it, never with a goal.
  4. A goal may be reported by anyone once the kicker has left the room.
  5. Bad payloads are rejected or clamped, and the kick rate limit drops spam without an error.
"""

from __future__ import annotations

from typing import Any

from fastapi import FastAPI
from fastapi.testclient import TestClient

from scanmon_gateway.api.rooms import RoomManager, create_rooms_router
from scanmon_gateway.api.rooms_models import (
    BALL_MAX_SCORERS,
    BALL_REST_HEIGHT_M,
    BALL_SPEED_LIMIT_MPS,
    SharedBallState,
)


def _make_rooms_app() -> tuple[FastAPI, RoomManager]:
    app = FastAPI(title="Scanmon Plaza Ball Test App")
    router = create_rooms_router(lan_token=None)
    app.include_router(router)
    manager: RoomManager = getattr(router, "room_manager")
    return app, manager


def _recv_type(ws: Any, wanted: str, max_messages: int = 12) -> dict[str, Any]:
    """Read until a message of the wanted type arrives (skips peer_joined and friends)."""
    for _ in range(max_messages):
        msg = ws.receive_json()
        if msg.get("type") == wanted:
            return msg
    raise AssertionError(f"no {wanted!r} message within {max_messages} messages")


def _ws_url(code: str, player_id: str, name: str) -> str:
    return f"/v1/rooms/{code}/ws?player_id={player_id}&player_name={name}"


def test_snapshot_carries_ball_at_centre_with_empty_tally() -> None:
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        client.post("/v1/rooms", json={"room_code": "BAL1"})
        with client.websocket_connect(_ws_url("BAL1", "ply_a", "Ada")) as ws_a:
            snap = _recv_type(ws_a, "room_snapshot")
            ball = snap["ball"]
            assert ball["seq"] == 0
            assert ball["pos"] == [0.0, BALL_REST_HEIGHT_M, 0.0]
            assert ball["vel"] == [0.0, 0.0, 0.0]
            assert ball["kicker_id"] == ""
            assert ball["total_goals"] == 0
            assert ball["top_scorers"] == []
            assert ball["age_ms"] >= 0


def test_kick_is_ordered_and_reaches_every_socket_then_goal_is_credited() -> None:
    app, manager = _make_rooms_app()
    with TestClient(app) as client:
        client.post("/v1/rooms", json={"room_code": "BAL2"})
        with client.websocket_connect(_ws_url("BAL2", "ply_a", "Ada")) as ws_a:
            _recv_type(ws_a, "room_snapshot")
            with client.websocket_connect(_ws_url("BAL2", "ply_b", "Ben")) as ws_b:
                _recv_type(ws_b, "room_snapshot")

                # Ada kicks: both sockets get the same state with seq 1 and Ada as the kicker.
                ws_a.send_json({"type": "ball_kick", "pos": [1.5, 0.6, -2.25], "vel": [9.0, 3.5, 0.0]})
                st_a = _recv_type(ws_a, "ball_state")
                st_b = _recv_type(ws_b, "ball_state")
                for st in (st_a, st_b):
                    assert st["ball"]["seq"] == 1
                    assert st["ball"]["pos"] == [1.5, 0.6, -2.25]
                    assert st["ball"]["vel"] == [9.0, 3.5, 0.0]
                    assert st["ball"]["kicker_id"] == "ply_a"
                    assert st["ball"]["kicker_name"] == "Ada"

                # Ben kicks next: seq 2, and Ben now owns the shot.
                ws_b.send_json({"type": "ball_kick", "pos": [6.0, 0.6, 0.5], "vel": [12.0, 1.0, 0.2]})
                assert _recv_type(ws_a, "ball_state")["ball"]["seq"] == 2
                assert _recv_type(ws_b, "ball_state")["ball"]["kicker_id"] == "ply_b"

                # Ada reports a goal for Ben's kick: refused, she gets the ball as the room knows it.
                ws_a.send_json({"type": "ball_goal", "seq": 2, "side": "east"})
                refused = _recv_type(ws_a, "ball_state")
                assert refused["ball"]["seq"] == 2 and refused["ball"]["total_goals"] == 0

                # A stale report from Ben for the older kick is refused the same way.
                ws_b.send_json({"type": "ball_goal", "seq": 1, "side": "east"})
                assert _recv_type(ws_b, "ball_state")["ball"]["total_goals"] == 0

                # Ben reports his own kick: goal for Ben, ball back on the centre spot with seq 3.
                ws_b.send_json({"type": "ball_goal", "seq": 2, "side": "east"})
                goal_a = _recv_type(ws_a, "ball_goal")
                goal_b = _recv_type(ws_b, "ball_goal")
                for goal in (goal_a, goal_b):
                    assert goal["side"] == "east"
                    assert goal["scorer_id"] == "ply_b"
                    assert goal["scorer_name"] == "Ben"
                    assert goal["scorer_goals"] == 1
                    assert goal["ball"]["seq"] == 3
                    assert goal["ball"]["pos"] == [0.0, BALL_REST_HEIGHT_M, 0.0]
                    assert goal["ball"]["vel"] == [0.0, 0.0, 0.0]
                    assert goal["ball"]["kicker_id"] == ""
                    assert goal["ball"]["total_goals"] == 1
                    assert goal["ball"]["top_scorers"] == [
                        {"player_id": "ply_b", "player_name": "Ben", "goals": 1}
                    ]

                # The same report again is stale now: no second goal.
                ws_b.send_json({"type": "ball_goal", "seq": 2, "side": "east"})
                assert _recv_type(ws_b, "ball_state")["ball"]["total_goals"] == 1

                # A late joiner sees the tally and the ball in the snapshot.
                with client.websocket_connect(_ws_url("BAL2", "ply_c", "Cy")) as ws_c:
                    snap_c = _recv_type(ws_c, "room_snapshot")
                    assert snap_c["ball"]["seq"] == 3
                    assert snap_c["ball"]["total_goals"] == 1
                    assert snap_c["ball"]["top_scorers"][0]["player_name"] == "Ben"

        assert manager is not None


def test_goal_may_be_reported_by_anyone_after_the_kicker_left() -> None:
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        client.post("/v1/rooms", json={"room_code": "BAL3"})
        with client.websocket_connect(_ws_url("BAL3", "ply_b", "Ben")) as ws_b:
            _recv_type(ws_b, "room_snapshot")
            with client.websocket_connect(_ws_url("BAL3", "ply_a", "Ada")) as ws_a:
                _recv_type(ws_a, "room_snapshot")
                ws_a.send_json({"type": "ball_kick", "pos": [-7.0, 0.6, 0.0], "vel": [-14.0, 2.0, 0.0]})
                assert _recv_type(ws_b, "ball_state")["ball"]["seq"] == 1
            # Ada is gone while her shot rolls in.
            _recv_type(ws_b, "peer_left")
            ws_b.send_json({"type": "ball_goal", "seq": 1, "side": "west"})
            goal = _recv_type(ws_b, "ball_goal")
            assert goal["scorer_id"] == "ply_a" and goal["scorer_name"] == "Ada"
            assert goal["side"] == "west" and goal["ball"]["total_goals"] == 1


def test_bad_ball_payloads_are_rejected_or_clamped_and_spam_is_dropped() -> None:
    app, _ = _make_rooms_app()
    with TestClient(app) as client:
        client.post("/v1/rooms", json={"room_code": "BAL4"})
        with client.websocket_connect(_ws_url("BAL4", "ply_a", "Ada")) as ws_a:
            _recv_type(ws_a, "room_snapshot")

            ws_a.send_json({"type": "ball_kick", "pos": [0.0, 0.6, 0.0]})
            err = _recv_type(ws_a, "error")
            assert err["code"] == "invalid_ball_kick"

            # Absurd numbers are clamped, never trusted and never crash the room.
            ws_a.send_json({"type": "ball_kick", "pos": [1e9, -5.0, "x"], "vel": [1e9, float("1e308"), -1e9]})
            st = _recv_type(ws_a, "ball_state")
            assert st["ball"]["pos"] == [40.0, 0.0, 0.0]
            assert st["ball"]["vel"] == [BALL_SPEED_LIMIT_MPS, BALL_SPEED_LIMIT_MPS, -BALL_SPEED_LIMIT_MPS]
            seq_after_clamp = st["ball"]["seq"]

            # A goal report with a bad side or a non-integer seq gets the room's ball back, no goal.
            ws_a.send_json({"type": "ball_goal", "seq": seq_after_clamp, "side": "north"})
            assert _recv_type(ws_a, "ball_state")["ball"]["total_goals"] == 0
            ws_a.send_json({"type": "ball_goal", "seq": "1", "side": "east"})
            assert _recv_type(ws_a, "ball_state")["ball"]["total_goals"] == 0

            # 40 kicks in a burst: the bucket (burst 10, 8 per second) lets only some through.
            for i in range(40):
                ws_a.send_json({"type": "ball_kick", "pos": [float(i % 5), 0.6, 0.0], "vel": [1.0, 0.0, 0.0]})
            ws_a.send_json({"type": "ping", "client_time_ms": 1})
            accepted = 0
            while True:
                msg = ws_a.receive_json()
                if msg["type"] == "pong":
                    break
                assert msg["type"] == "ball_state"
                accepted += 1
            assert 1 <= accepted <= 20, accepted


def test_scorer_table_stays_bounded() -> None:
    ball = SharedBallState()
    for i in range(BALL_MAX_SCORERS + 25):
        ball.credit_goal(f"ply_{i}", f"Player {i}")
    ball.credit_goal("ply_star", "Star")
    ball.credit_goal("ply_star", "Star")
    assert len(ball.goals) <= BALL_MAX_SCORERS
    assert ball.top_scorers(1) == [{"player_id": "ply_star", "player_name": "Star", "goals": 2}]
    assert ball.total_goals == BALL_MAX_SCORERS + 27
