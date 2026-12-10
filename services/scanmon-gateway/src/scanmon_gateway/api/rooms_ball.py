"""Plaza Ball mixin for Scanmon shared rooms: kick ordering and the goal tally."""

from __future__ import annotations

from typing import Any

from scanmon_gateway.api.rooms_models import (
    BALL_HEIGHT_LIMIT_M,
    BALL_POS_LIMIT_M,
    BALL_SPEED_LIMIT_MPS,
    VALID_BALL_GOAL_SIDES,
    RoomPeer,
    SharedRoom,
    _finite_float,
    _sanitize_short_str,
    _server_time_ms,
)


def _sanitize_ball_pos(raw: Any) -> list[float] | None:
    if not isinstance(raw, (list, tuple)) or len(raw) < 3:
        return None
    return [
        round(_finite_float(raw[0], 0.0, -BALL_POS_LIMIT_M, BALL_POS_LIMIT_M), 3),
        round(_finite_float(raw[1], 0.0, 0.0, BALL_HEIGHT_LIMIT_M), 3),
        round(_finite_float(raw[2], 0.0, -BALL_POS_LIMIT_M, BALL_POS_LIMIT_M), 3),
    ]


def _sanitize_ball_vel(raw: Any) -> list[float] | None:
    if not isinstance(raw, (list, tuple)) or len(raw) < 3:
        return None
    return [
        round(_finite_float(raw[i], 0.0, -BALL_SPEED_LIMIT_MPS, BALL_SPEED_LIMIT_MPS), 3)
        for i in range(3)
    ]


class RoomBallMixin:
    """The server orders kicks and owns the score. Clients simulate the ball between kicks."""

    _lock: Any

    def ball_state_payload(self, room: SharedRoom) -> dict[str, Any]:
        with self._lock:
            now_ms = _server_time_ms()
            return {
                "type": "ball_state",
                "room_code": room.room_code,
                "ball": room.ball.to_summary_dict(now_ms),
                "server_time_ms": now_ms,
            }

    def apply_ball_kick(
        self,
        room: SharedRoom,
        peer: RoomPeer,
        raw_pos: Any,
        raw_vel: Any,
    ) -> tuple[dict[str, Any] | None, str]:
        """Accept a kick, give it the next sequence number and return the broadcast payload."""
        pos = _sanitize_ball_pos(raw_pos)
        vel = _sanitize_ball_vel(raw_vel)
        if pos is None or vel is None:
            return None, "ball_kick requires pos and vel as [x, y, z]"
        with self._lock:
            ball = room.ball
            now_ms = _server_time_ms()
            ball.seq += 1
            ball.pos = pos
            ball.vel = vel
            ball.kicker_id = peer.player_id
            ball.kicker_name = peer.player_name
            ball.kicked_at_ms = now_ms
            room.shared_event_count += 1
            return {
                "type": "ball_state",
                "room_code": room.room_code,
                "ball": ball.to_summary_dict(now_ms),
                "server_time_ms": now_ms,
            }, ""

    def apply_ball_goal(
        self,
        room: SharedRoom,
        peer: RoomPeer,
        raw_seq: Any,
        raw_side: Any,
    ) -> tuple[dict[str, Any] | None, str]:
        """Credit a goal to the last kicker and put the ball back on the centre spot.

        Only the last kicker reports the goal for their own kick, so one client decides each shot.
        Anyone may report it when that kicker has left the room. A report for an older kick is stale.
        """
        side = _sanitize_short_str(raw_side, "", max_len=8).lower()
        if side not in VALID_BALL_GOAL_SIDES:
            return None, f"ball_goal side must be one of {sorted(VALID_BALL_GOAL_SIDES)}"
        if isinstance(raw_seq, bool) or not isinstance(raw_seq, int):
            return None, "ball_goal requires the integer seq of the kick that scored"
        with self._lock:
            ball = room.ball
            if raw_seq != ball.seq:
                return None, "stale ball_goal: a newer kick replaced that shot"
            if not ball.kicker_id:
                return None, "ball_goal without a kick"
            if ball.kicker_id != peer.player_id and ball.kicker_id in room.peers:
                return None, "only the last kicker reports the goal"
            now_ms = _server_time_ms()
            scorer_id = ball.kicker_id
            scorer_name = ball.kicker_name
            scorer_goals = ball.credit_goal(scorer_id, scorer_name)
            ball.place_at_centre(now_ms)
            room.shared_event_count += 1
            return {
                "type": "ball_goal",
                "room_code": room.room_code,
                "side": side,
                "scorer_id": scorer_id,
                "scorer_name": scorer_name,
                "scorer_goals": scorer_goals,
                "ball": ball.to_summary_dict(now_ms),
                "server_time_ms": now_ms,
            }, ""
