"""Real-Time Shared Room Multiplayer Hub for Scanmon (FastAPI REST + WebSocket).

Slim router & RoomManager facade delegating cleanly to:
  - `rooms_models.py` (constants, sanitizers, room/peer/boss/PvP dataclasses)
  - `rooms_boss.py`   (Co-Op 12-13 m Kaiju Raid Boss engine)
  - `rooms_pvp.py`    (Server-authoritative Battle Court PvP + optional `normalized_bracket`)

All historical public symbols are re-exported cleanly for 100% backward compatibility.
"""

from __future__ import annotations

import asyncio
import hmac
import json
import secrets
import threading
import time
from typing import Any

import anyio
from fastapi import APIRouter, Body, Depends, HTTPException, Request, WebSocket, WebSocketDisconnect, status

from scanmon_gateway.api.rooms_ball import RoomBallMixin
from scanmon_gateway.api.rooms_boss import RoomBossMixin
from scanmon_gateway.api.rooms_models import (
    ALLOWED_BLUEPRINT_TOP_KEYS,
    ALLOWED_TRAINER_APPEARANCE_KEYS,
    BOSS_BASE_HP,
    BOSS_COOP_CHAIN_WINDOW_S,
    BOSS_DAMAGE_MAX,
    BOSS_DAMAGE_MIN,
    BOSS_HP_PER_EXTRA_PEER,
    BOSS_MAX_CONTRIBUTORS,
    BOSS_MAX_HP_CAP,
    BOSS_MAX_POISE,
    BOSS_POISE_DAMAGE_MAX,
    BOSS_REWARD_XP,
    BOSS_STAGGER_DURATION_S,
    BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT,
    CITY_BOSS_PRESETS,
    DEFAULT_DISTRICT,
    DEFAULT_EMPTY_ROOM_EXPIRY_S,
    DEFAULT_TRAINER_APPEARANCE,
    MAX_BLUEPRINT_DICT_KEYS,
    MAX_BLUEPRINT_KEY_LEN,
    MAX_BLUEPRINT_LIST_LEN,
    MAX_BLUEPRINT_META_BYTES,
    MAX_BLUEPRINT_NESTED_DEPTH,
    MAX_INBOUND_MESSAGE_BYTES,
    MAX_PLAYERS_PER_ROOM,
    MAX_ROOMS_GLOBAL,
    MAX_SKIN_TONE_IDX,
    MAX_SQUAD_SPECIES,
    MAX_WORLD_PROP_OVERRIDES_PER_ROOM,
    MAX_WORLD_PROP_TTL_TICKS,
    PVP_CHALLENGE_TTL_S,
    PVP_DAMAGE_MAX,
    PVP_DAMAGE_MIN,
    PVP_DEFAULT_COURT_CENTER,
    PVP_DEFAULT_COURT_RADIUS_M,
    PVP_DEFAULT_HP,
    PVP_DEFAULT_POISE,
    PVP_HP_MAX,
    PVP_HP_MAX_AUTHENTIC,
    PVP_HP_MIN,
    PVP_MAX_LEADERBOARD_ENTRIES,
    PVP_MAX_PENDING_CHALLENGES,
    PVP_POISE_DAMAGE_MAX,
    PVP_POISE_MAX,
    PVP_POISE_MAX_AUTHENTIC,
    PVP_POISE_MIN,
    PVP_PRIME_DURATION_S,
    PVP_STAGGER_DURATION_S,
    ROOM_CODE_ALPHABET,
    ROOM_CODE_LENGTH,
    ROOM_CODE_REGEX,
    SHELL_SLUG_REGEX,
    SIM_TICK_RATE_HZ,
    SPECIES_ID_REGEX,
    TRAINER_STYLE_SLUG_REGEX,
    VALID_ABILITY_CHANNELS,
    VALID_CONTROL_MODES,
    VALID_EMOTE_KINDS,
    WS_CLOSE_BAD_REQUEST,
    WS_CLOSE_MESSAGE_TOO_BIG,
    WS_CLOSE_REPLACED,
    WS_CLOSE_ROOM_FULL,
    WS_CLOSE_UNAUTHORIZED,
    CreateRoomRequest,
    PvPChallenge,
    PvPFighterState,
    PvPLeaderboardEntry,
    PvPMatchState,
    RoomPeer,
    SharedBossState,
    SharedRoom,
    WorldPropOverride,
    _default_trainer_appearance,
    _finite_float,
    _parse_clamped_int,
    _sanitize_blueprint_payload,
    _sanitize_short_str,
    _sanitize_squad_positions,
    _sanitize_vec2,
    _sanitize_vec3,
    _server_time_ms,
    _utc_now_iso,
    compute_boss_max_hp,
    detect_pioneer_badge,
    resolve_boss_preset,
    sanitize_trainer_appearance,
    validate_blueprint_payload,
)
from scanmon_gateway.api.rooms_pvp import RoomPvPMixin, _extract_pvp_fighter_stats


class RoomManager(RoomBossMixin, RoomPvPMixin, RoomBallMixin):
    """Manages active SharedRooms, peer membership, shared world state, and safe broadcasts."""

    def __init__(
        self,
        *,
        max_players_per_room: int = MAX_PLAYERS_PER_ROOM,
        max_inbound_bytes: int = MAX_INBOUND_MESSAGE_BYTES,
        empty_room_expiry_s: float = DEFAULT_EMPTY_ROOM_EXPIRY_S,
    ) -> None:
        self.max_players_per_room = max_players_per_room
        self.max_inbound_bytes = max_inbound_bytes
        self.empty_room_expiry_s = empty_room_expiry_s
        self._rooms: dict[str, SharedRoom] = {}
        self._lock = threading.RLock()

    @staticmethod
    def normalize_room_code(raw: str) -> str:
        code = raw.strip().upper()
        if not ROOM_CODE_REGEX.match(code):
            raise ValueError(
                f"Invalid room_code {raw!r}: must be exactly {ROOM_CODE_LENGTH} uppercase alphanumeric characters"
            )
        return code

    def generate_room_code(self) -> str:
        for _ in range(128):
            candidate = "".join(secrets.choice(ROOM_CODE_ALPHABET) for _ in range(ROOM_CODE_LENGTH))
            if candidate not in self._rooms:
                return candidate
        raise RuntimeError("Unable to allocate unique 4-character room code")

    def prune_expired_rooms(self, now_mono: float | None = None) -> list[str]:
        now = time.monotonic() if now_mono is None else now_mono
        expired: list[str] = []
        for code, room in list(self._rooms.items()):
            if (
                not room.peers
                and room.empty_since_monotonic is not None
                and (now - room.empty_since_monotonic) >= self.empty_room_expiry_s
            ):
                self._rooms.pop(code, None)
                expired.append(code)
        return expired

    async def create_or_get_room(
        self,
        *,
        room_code: str | None = None,
        district: str = DEFAULT_DISTRICT,
    ) -> tuple[SharedRoom, bool]:
        with self._lock:
            self.prune_expired_rooms()
            if room_code is not None:
                code = self.normalize_room_code(room_code)
                existing = self._rooms.get(code)
                if existing is not None:
                    # Touch empty timer so explicit re-creation keeps room alive
                    if not existing.peers:
                        existing.empty_since_monotonic = time.monotonic()
                    return existing, False
            else:
                code = self.generate_room_code()

            if len(self._rooms) >= MAX_ROOMS_GLOBAL:
                # Evict oldest empty room if possible, else reject cap overflow
                empty_rooms = [
                    (r.empty_since_monotonic or 0.0, c)
                    for c, r in self._rooms.items()
                    if not r.peers
                ]
                if empty_rooms:
                    empty_rooms.sort()
                    self._rooms.pop(empty_rooms[0][1], None)
                else:
                    raise OverflowError(f"Global room cap reached ({MAX_ROOMS_GLOBAL} active rooms)")

            clean_district = _sanitize_short_str(district, DEFAULT_DISTRICT, max_len=48)
            room = SharedRoom(
                room_code=code,
                district=clean_district,
                empty_since_monotonic=time.monotonic(),
            )
            self._rooms[code] = room
            return room, True

    async def get_room(self, room_code: str) -> SharedRoom | None:
        with self._lock:
            self.prune_expired_rooms()
            try:
                code = self.normalize_room_code(room_code)
            except ValueError:
                return None
            return self._rooms.get(code)

    async def list_rooms(self) -> list[dict[str, Any]]:
        with self._lock:
            self.prune_expired_rooms()
            entries = []
            for room in self._rooms.values():
                d = room.to_list_entry()
                d["max_players"] = self.max_players_per_room
                entries.append(d)
            return entries

    async def get_room_detail(self, room_code: str) -> dict[str, Any] | None:
        with self._lock:
            self.prune_expired_rooms()
            try:
                code = self.normalize_room_code(room_code)
            except ValueError:
                return None
            room = self._rooms.get(code)
            if room is None:
                return None
            detail = room.to_detail_dict()
            detail["max_players"] = self.max_players_per_room
            return detail

    async def join_peer(
        self,
        *,
        room_code: str,
        player_id: str,
        player_name: str,
        websocket: WebSocket,
        pioneer_badge: bool = False,
    ) -> tuple[SharedRoom, RoomPeer, dict[str, Any], list[WebSocket], WebSocket | None]:
        """Add peer to room (auto-creating room if absent) and construct snapshot + broadcast targets."""
        with self._lock:
            self.prune_expired_rooms()
            code = self.normalize_room_code(room_code)
            room = self._rooms.get(code)
            if room is None:
                if len(self._rooms) >= MAX_ROOMS_GLOBAL:
                    empty_rooms = [
                        (r.empty_since_monotonic or 0.0, c)
                        for c, r in self._rooms.items()
                        if not r.peers
                    ]
                    if empty_rooms:
                        empty_rooms.sort()
                        self._rooms.pop(empty_rooms[0][1], None)
                    else:
                        raise OverflowError(
                            f"Global room cap reached ({MAX_ROOMS_GLOBAL} active rooms)"
                        )
                room = SharedRoom(room_code=code, district=DEFAULT_DISTRICT)
                self._rooms[code] = room

            replaced_ws: WebSocket | None = None
            if player_id in room.peers:
                replaced_ws = room.peers[player_id].websocket
            elif len(room.peers) >= self.max_players_per_room:
                raise OverflowError(
                    f"Room {code} is full ({len(room.peers)}/{self.max_players_per_room})"
                )

            existing_peers_snapshot = [
                p.to_full_dict() for pid, p in room.peers.items() if pid != player_id
            ]
            other_sockets = [
                p.websocket for pid, p in room.peers.items() if pid != player_id
            ]

            peer = RoomPeer(
                player_id=player_id,
                player_name=player_name,
                websocket=websocket,
                district=room.district,
                pioneer_badge=pioneer_badge,
            )
            room.peers[player_id] = peer
            room.empty_since_monotonic = None

            now_mono = time.monotonic()
            snapshot_payload: dict[str, Any] = {
                "type": "room_snapshot",
                "room_code": room.room_code,
                "district": room.district,
                "self_player_id": player_id,
                "player_count": len(room.peers),
                "max_players": self.max_players_per_room,
                "peers": existing_peers_snapshot,
                "world_prop_overrides": room.active_prop_overrides_dict(now_mono),
                "boss": room.boss.to_summary_dict(now_mono, live_peer_count=len(room.peers)),
                "active_pvp_match": room.active_pvp_match.to_dict(now_mono) if room.active_pvp_match else None,
                "pending_pvp_challenges": room.pending_pvp_challenges_list(now_mono),
                "pvp_leaderboard": room.pvp_leaderboard_list(12),
                "ball": room.ball.to_summary_dict(),
                "server_time_ms": _server_time_ms(),
            }
            return room, peer, snapshot_payload, other_sockets, replaced_ws

    async def leave_peer(
        self,
        room_code: str,
        player_id: str,
        websocket: WebSocket,
    ) -> tuple[list[WebSocket], dict[str, Any] | None]:
        """Remove peer if socket matches, mark empty timer if last peer, and return broadcast payload."""
        with self._lock:
            self.prune_expired_rooms()
            room = self._rooms.get(room_code)
            if room is None:
                return [], None
            current = room.peers.get(player_id)
            if current is None or current.websocket is not websocket:
                return [], None

            room.peers.pop(player_id, None)
            if not room.peers:
                room.empty_since_monotonic = time.monotonic()
                return [], None

            survivors = [p.websocket for p in room.peers.values()]
            payload: dict[str, Any] = {
                "type": "peer_left",
                "room_code": room.room_code,
                "player_id": player_id,
                "player_name": current.player_name,
                "player_count": len(room.peers),
                "server_time_ms": _server_time_ms(),
            }
            return survivors, payload

    async def get_other_sockets(self, room: SharedRoom, exclude_player_id: str) -> list[WebSocket]:
        with self._lock:
            return [
                p.websocket for pid, p in room.peers.items() if pid != exclude_player_id
            ]

    async def get_all_sockets(self, room: SharedRoom) -> list[WebSocket]:
        with self._lock:
            return [p.websocket for p in room.peers.values()]


    @staticmethod
    async def send_json_safe(ws: WebSocket, payload: dict[str, Any]) -> bool:
        try:
            await ws.send_json(payload)
            return True
        except Exception:
            return False

    @classmethod
    async def broadcast_json(cls, sockets: list[WebSocket], payload: dict[str, Any]) -> None:
        if not sockets:
            return
        await asyncio.gather(
            *(cls.send_json_safe(ws, payload) for ws in sockets),
            return_exceptions=True,
        )

    async def broadcast_species_shell_ready(
        self,
        payload: dict[str, Any],
        *,
        room_code: str | None = None,
    ) -> int:
        """Broadcast a verified `species_shell_ready` maturation event to connected room peers."""
        sockets: list[WebSocket] = []
        with self._lock:
            if room_code is not None:
                norm = room_code.strip().upper()
                room = self._rooms.get(norm)
                if room is not None:
                    sockets = [p.websocket for p in room.peers.values()]
                    room.shared_event_count += 1
            else:
                for room in self._rooms.values():
                    sockets.extend(p.websocket for p in room.peers.values())
                    room.shared_event_count += 1
        if not sockets:
            return 0
        event = {
            "type": "species_shell_ready",
            **payload,
            "server_time_ms": _server_time_ms(),
        }
        await self.broadcast_json(sockets, event)
        return len(sockets)


# ---------------------------------------------------------------------------
# FastAPI Router Factory
# ---------------------------------------------------------------------------


def _extract_ws_token(websocket: WebSocket, query_token: str | None) -> str | None:
    auth_header = websocket.headers.get("authorization", "")
    if auth_header.startswith("Bearer "):
        candidate = auth_header[7:].strip()
        if candidate:
            return candidate
    if query_token is not None:
        stripped = query_token.strip()
        if stripped:
            return stripped
    return None


def create_rooms_router(
    lan_token: str | None = None,
    *,
    room_manager: RoomManager | None = None,
) -> APIRouter:
    """Create a self-contained FastAPI APIRouter for Scanmon Shared Rooms + WebSocket sync.

    Wiring inside `api/app.py`:
        app.include_router(create_rooms_router(lan_token=app.state.lan_token))
    """
    manager = room_manager or RoomManager()
    router = APIRouter(tags=["multiplayer_rooms"])
    # Expose manager for tests & coordinator inspection
    setattr(router, "room_manager", manager)

    def verify_rest_lan_auth(request: Request) -> None:
        if lan_token is None:
            return
        auth_header = request.headers.get("authorization", "")
        if not auth_header.startswith("Bearer "):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Missing Bearer token required in --allow-lan mode",
            )
        provided = auth_header[7:].strip()
        if not hmac.compare_digest(provided, lan_token):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid Bearer token",
            )

    @router.post("/v1/rooms", dependencies=[Depends(verify_rest_lan_auth)])
    async def create_room(payload: CreateRoomRequest | None = Body(default=None)) -> dict[str, Any]:
        req = payload or CreateRoomRequest()
        try:
            room, created = await manager.create_or_get_room(
                room_code=req.room_code,
                district=req.district,
            )
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        except OverflowError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc

        return {
            "schema_version": "scanmon.room.v1",
            "room_code": room.room_code,
            "district": room.district,
            "player_count": len(room.peers),
            "max_players": manager.max_players_per_room,
            "ws_path": f"/v1/rooms/{room.room_code}/ws",
            "created": created,
            "created_utc": room.created_utc,
        }

    @router.get("/v1/rooms", dependencies=[Depends(verify_rest_lan_auth)])
    async def list_rooms() -> dict[str, Any]:
        rooms = await manager.list_rooms()
        return {
            "schema_version": "scanmon.rooms_list.v1",
            "room_count": len(rooms),
            "rooms": rooms,
        }

    @router.get("/v1/rooms/{room_code}", dependencies=[Depends(verify_rest_lan_auth)])
    async def get_room_detail(room_code: str) -> dict[str, Any]:
        detail = await manager.get_room_detail(room_code)
        if detail is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Shared room not found: {room_code}",
            )
        return detail

    @router.websocket("/v1/rooms/{room_code}/ws")
    async def room_websocket(
        websocket: WebSocket,
        room_code: str,
        player_id: str | None = None,
        player_name: str | None = None,
        token: str | None = None,
    ) -> None:
        # 1. Enforce LAN token BEFORE upgrading/accepting socket ()
        if lan_token is not None:
            provided = _extract_ws_token(websocket, token)
            if provided is None or not hmac.compare_digest(provided, lan_token):
                await websocket.close(
                    code=WS_CLOSE_UNAUTHORIZED,
                    reason="Unauthorized: valid LAN Bearer token required",
                )
                return

        # 2. Validate 4-char room code before accepting socket
        try:
            normalized_code = manager.normalize_room_code(room_code)
        except ValueError as exc:
            await websocket.close(code=WS_CLOSE_BAD_REQUEST, reason=str(exc))
            return

        # 3. Accept socket and register peer in SharedRoom (pioneer_badge NEVER trusted from client query)
        clean_pid = _sanitize_short_str(
            player_id,
            f"plr_{secrets.token_hex(6)}",
            max_len=64,
        )
        clean_name = _sanitize_short_str(player_name, clean_pid[:16].upper(), max_len=32)

        await websocket.accept()

        try:
            room, peer, snapshot_payload, other_sockets, replaced_ws = await manager.join_peer(
                room_code=normalized_code,
                player_id=clean_pid,
                player_name=clean_name,
                websocket=websocket,
                pioneer_badge=False,
            )
        except OverflowError as exc:
            await websocket.close(code=WS_CLOSE_ROOM_FULL, reason=str(exc))
            return

        if replaced_ws is not None:
            try:
                await replaced_ws.close(
                    code=WS_CLOSE_REPLACED,
                    reason="Replaced by newer session for same player_id",
                )
            except Exception:
                pass

        try:
            # 4. Deliver room_snapshot to joining peer & broadcast peer_joined to everyone else
            await manager.send_json_safe(websocket, snapshot_payload)
            if other_sockets:
                join_event = {
                    "type": "peer_joined",
                    "room_code": room.room_code,
                    "player_id": peer.player_id,
                    "peer": peer.to_full_dict(),
                    "player_count": len(room.peers),
                    "server_time_ms": _server_time_ms(),
                }
                await manager.broadcast_json(other_sockets, join_event)

            # 5. Main inbound message dispatch loop
            while True:
                raw_msg = await websocket.receive()
                msg_type = raw_msg.get("type")
                if msg_type == "websocket.disconnect":
                    break

                # Reject raw binary frames immediately (zero raw images ever accepted!)
                if raw_msg.get("bytes") is not None:
                    raw_bytes = raw_msg["bytes"]
                    if len(raw_bytes) > manager.max_inbound_bytes:
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "payload_too_large",
                                "max_bytes": manager.max_inbound_bytes,
                                "detail": f"Inbound frame exceeds {manager.max_inbound_bytes} bytes hard cap",
                            },
                        )
                        await websocket.close(
                            code=WS_CLOSE_MESSAGE_TOO_BIG,
                            reason=f"Payload exceeds {manager.max_inbound_bytes} bytes limit",
                        )
                        break
                    await manager.send_json_safe(
                        websocket,
                        {
                            "type": "error",
                            "code": "binary_not_allowed",
                            "detail": "Binary frames (including raw images) are forbidden on room sockets",
                        },
                    )
                    continue

                raw_text = raw_msg.get("text")
                if raw_text is None:
                    continue

                byte_len = len(raw_text.encode("utf-8"))
                if byte_len > manager.max_inbound_bytes:
                    await manager.send_json_safe(
                        websocket,
                        {
                            "type": "error",
                            "code": "payload_too_large",
                            "max_bytes": manager.max_inbound_bytes,
                            "received_bytes": byte_len,
                            "detail": f"Message size {byte_len} exceeds hard cap of {manager.max_inbound_bytes} bytes",
                        },
                    )
                    await websocket.close(
                        code=WS_CLOSE_MESSAGE_TOO_BIG,
                        reason=f"Payload exceeds {manager.max_inbound_bytes} bytes limit",
                    )
                    break

                try:
                    data = json.loads(raw_text)
                except json.JSONDecodeError:
                    await manager.send_json_safe(
                        websocket,
                        {
                            "type": "error",
                            "code": "invalid_json",
                            "detail": "Inbound message must be valid JSON",
                        },
                    )
                    continue

                if not isinstance(data, dict):
                    await manager.send_json_safe(
                        websocket,
                        {
                            "type": "error",
                            "code": "invalid_message",
                            "detail": "Inbound JSON payload must be an object",
                        },
                    )
                    continue

                kind = str(data.get("type", "")).strip()

                if kind == "state_update":
                    peer.pos = _sanitize_vec3(data.get("pos"), tuple(peer.pos))  # type: ignore[arg-type]
                    peer.yaw = round(_finite_float(data.get("yaw"), peer.yaw, -100.0, 100.0), 4)
                    peer.vel = _sanitize_vec2(data.get("vel"), tuple(peer.vel))  # type: ignore[arg-type]
                    peer.anim_state = _sanitize_short_str(data.get("anim_state"), peer.anim_state, max_len=32)
                    peer.coherence = round(_finite_float(data.get("coherence"), peer.coherence, 0.0, 500.0), 2)
                    peer.poise = round(_finite_float(data.get("poise"), peer.poise, 0.0, 500.0), 2)
                    peer.district = _sanitize_short_str(data.get("district"), peer.district, max_len=48)
                    raw_mode = data.get("control_mode")
                    if isinstance(raw_mode, str) and raw_mode.strip().lower() in VALID_CONTROL_MODES:
                        peer.control_mode = raw_mode.strip().lower()
                        peer.trainer_appearance["control_mode"] = peer.control_mode
                    if "squad_positions" in data:
                        clean_sq_pos = _sanitize_squad_positions(data.get("squad_positions"))
                        if clean_sq_pos is not None:
                            peer.squad_positions = clean_sq_pos

                    if peer.consume_state_broadcast_token():
                        targets = await manager.get_other_sockets(room, peer.player_id)
                        await manager.broadcast_json(
                            targets,
                            {
                                "type": "peer_state",
                                "room_code": room.room_code,
                                "player_id": peer.player_id,
                                "pos": list(peer.pos),
                                "yaw": peer.yaw,
                                "vel": list(peer.vel),
                                "anim_state": peer.anim_state,
                                "coherence": peer.coherence,
                                "poise": peer.poise,
                                "district": peer.district,
                                "control_mode": peer.control_mode,
                                "squad_positions": [list(p) for p in peer.squad_positions],
                                "server_time_ms": _server_time_ms(),
                            },
                        )

                elif kind == "trainer_appearance_update":
                    if not peer.consume_event_token("trainer_appearance", refill_per_sec=3.0, burst=5.0):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "rate_limited",
                                "detail": "trainer_appearance_update rate limit exceeded",
                            },
                        )
                        continue
                    raw_app = data.get("trainer_appearance")
                    if raw_app is None:
                        # Gracefully accept flat allowlisted fields if wrapper dict was omitted
                        flat_app = {
                            k: v for k, v in data.items() if k != "type"
                        }
                        raw_app = flat_app if flat_app else None
                    clean_app, app_err = sanitize_trainer_appearance(
                        raw_app, existing=peer.trainer_appearance
                    )
                    if clean_app is None:
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "invalid_trainer_appearance",
                                "detail": app_err,
                            },
                        )
                        continue
                    with manager._lock:
                        peer.trainer_appearance = clean_app
                        peer.control_mode = str(clean_app["control_mode"])
                        room.shared_event_count += 1

                    targets = await manager.get_other_sockets(room, peer.player_id)
                    await manager.broadcast_json(
                        targets,
                        {
                            "type": "peer_trainer_updated",
                            "room_code": room.room_code,
                            "player_id": peer.player_id,
                            "player_name": peer.player_name,
                            "trainer_appearance": {
                                **clean_app,
                                "squad_species": list(clean_app["squad_species"]),
                            },
                            "control_mode": peer.control_mode,
                            "server_time_ms": _server_time_ms(),
                        },
                    )

                elif kind == "blueprint_update":
                    if not peer.consume_event_token("blueprint", refill_per_sec=3.0, burst=5.0):
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "rate_limited", "detail": "blueprint_update rate limit exceeded"},
                        )
                        continue
                    bp_raw = data.get("blueprint")
                    ok, err_msg = validate_blueprint_payload(bp_raw)
                    if not ok:
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "invalid_blueprint",
                                "detail": err_msg,
                            },
                        )
                        continue
                    bp, _ = _sanitize_blueprint_payload(bp_raw)
                    if bp is None:
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "invalid_blueprint",
                                "detail": "Blueprint sanitization failed",
                            },
                        )
                        continue

                    # Derive pioneer_badge strictly from validated blueprint (never sticky-spoofable!)
                    with manager._lock:
                        peer.blueprint = bp
                        peer.pioneer_badge = detect_pioneer_badge(bp, None)
                        room.shared_event_count += 1
                    # A client marks the update it sends when a scan has just hatched, so the room
                    # can tell a new creature from a player merely switching creatures.
                    hatched = data.get("hatched") is True

                    targets = await manager.get_other_sockets(room, peer.player_id)
                    await manager.broadcast_json(
                        targets,
                        {
                            "type": "peer_blueprint_changed",
                            "room_code": room.room_code,
                            "player_id": peer.player_id,
                            "player_name": peer.player_name,
                            "species_id": peer.species_id,
                            "species_name": peer.species_name,
                            "pioneer_badge": peer.pioneer_badge,
                            "hatched": hatched,
                            "blueprint": bp,
                            "server_time_ms": _server_time_ms(),
                        },
                    )

                elif kind == "ability_event":
                    if not peer.consume_event_token("ability", refill_per_sec=8.0, burst=10.0):
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "rate_limited", "detail": "ability_event rate limit exceeded"},
                        )
                        continue
                    channel_raw = _sanitize_short_str(data.get("channel"), "Kinetic", max_len=24)
                    channel = channel_raw if channel_raw in VALID_ABILITY_CHANNELS else "Kinetic"
                    origin = _sanitize_vec3(data.get("origin"), tuple(peer.pos))  # type: ignore[arg-type]
                    forward = _sanitize_vec3(data.get("forward"), (0.0, 0.0, 1.0))
                    display_name = _sanitize_short_str(data.get("display_name"), "Ability", max_len=48)
                    radius_m = round(_finite_float(data.get("radius_m"), 2.4, 0.2, 24.0), 3)
                    # safe finite clamped int guard (never raises OverflowError on Infinity/NaN)
                    magnitude_milli = _parse_clamped_int(data.get("magnitude_milli"), 2400, 0, 50_000)
                    target_peer_id_raw = data.get("target_peer_id")
                    target_peer_id = (
                        _sanitize_short_str(target_peer_id_raw, "", max_len=64) or None
                        if target_peer_id_raw is not None
                        else None
                    )
                    with manager._lock:
                        room.shared_event_count += 1

                    targets = await manager.get_other_sockets(room, peer.player_id)
                    await manager.broadcast_json(
                        targets,
                        {
                            "type": "peer_ability_event",
                            "room_code": room.room_code,
                            "player_id": peer.player_id,
                            "player_name": peer.player_name,
                            "origin": origin,
                            "forward": forward,
                            "channel": channel,
                            "display_name": display_name,
                            "radius_m": radius_m,
                            "magnitude_milli": magnitude_milli,
                            "target_peer_id": target_peer_id,
                            "server_time_ms": _server_time_ms(),
                        },
                    )

                elif kind == "world_reaction_event":
                    if not peer.consume_event_token("reaction", refill_per_sec=6.0, burst=8.0):
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "rate_limited", "detail": "world_reaction_event rate limit exceeded"},
                        )
                        continue
                    prop_id = _sanitize_short_str(data.get("prop_id"), "", max_len=80)
                    if not prop_id:
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "invalid_world_reaction",
                                "detail": "world_reaction_event requires non-empty prop_id",
                            },
                        )
                        continue
                    reaction_kind = _sanitize_short_str(
                        data.get("reaction_kind"), "PROP_REACTION", max_len=48
                    )
                    pos = _sanitize_vec3(data.get("pos"), tuple(peer.pos))  # type: ignore[arg-type]
                    state_val = _sanitize_short_str(data.get("state"), "ACTIVE", max_len=32)
                    # safe finite clamped int guard (never raises OverflowError on Infinity/NaN)
                    ttl_ticks = _parse_clamped_int(data.get("ttl_ticks"), 1800, 0, MAX_WORLD_PROP_TTL_TICKS)

                    now_ms = _server_time_ms()
                    now_mono = time.monotonic()
                    with manager._lock:
                        room.prune_expired_props(now_mono)
                        if ttl_ticks > 0:
                            if (
                                prop_id not in room.world_prop_overrides
                                and len(room.world_prop_overrides) >= MAX_WORLD_PROP_OVERRIDES_PER_ROOM
                            ):
                                # Evict earliest-expiring override so room_snapshot stays bounded
                                oldest_pid = min(
                                    room.world_prop_overrides.items(),
                                    key=lambda kv: kv[1].expires_at_monotonic,
                                )[0]
                                room.world_prop_overrides.pop(oldest_pid, None)
                            room.world_prop_overrides[prop_id] = WorldPropOverride(
                                prop_id=prop_id,
                                reaction_kind=reaction_kind,
                                pos=pos,
                                state=state_val,
                                ttl_ticks=ttl_ticks,
                                updated_by=peer.player_id,
                                updated_at_ms=now_ms,
                                expires_at_monotonic=now_mono + (ttl_ticks / SIM_TICK_RATE_HZ),
                            )
                        else:
                            room.world_prop_overrides.pop(prop_id, None)
                        room.shared_event_count += 1

                    targets = await manager.get_other_sockets(room, peer.player_id)
                    await manager.broadcast_json(
                        targets,
                        {
                            "type": "world_reaction_event",
                            "room_code": room.room_code,
                            "player_id": peer.player_id,
                            "player_name": peer.player_name,
                            "prop_id": prop_id,
                            "reaction_kind": reaction_kind,
                            "pos": pos,
                            "state": state_val,
                            "ttl_ticks": ttl_ticks,
                            "server_time_ms": now_ms,
                        },
                    )

                elif kind == "emote_event":
                    if not peer.consume_event_token("emote", refill_per_sec=4.0, burst=6.0):
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "rate_limited", "detail": "emote_event rate limit exceeded"},
                        )
                        continue
                    emote_kind = _sanitize_short_str(data.get("kind"), "", max_len=24).lower()
                    if emote_kind not in VALID_EMOTE_KINDS:
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "invalid_emote",
                                "detail": f"Unsupported emote kind {emote_kind!r}; expected one of {sorted(VALID_EMOTE_KINDS)}",
                            },
                        )
                        continue
                    target_peer_raw = data.get("target_peer_id")
                    target_peer_id = (
                        _sanitize_short_str(target_peer_raw, "", max_len=64) or None
                        if target_peer_raw is not None
                        else None
                    )
                    with manager._lock:
                        room.shared_event_count += 1

                    targets = await manager.get_other_sockets(room, peer.player_id)
                    await manager.broadcast_json(
                        targets,
                        {
                            "type": "peer_emote",
                            "room_code": room.room_code,
                            "player_id": peer.player_id,
                            "player_name": peer.player_name,
                            "kind": emote_kind,
                            "target_peer_id": target_peer_id,
                            "server_time_ms": _server_time_ms(),
                        },
                    )

                elif kind == "ball_kick":
                    # Every touch of the Plaza Ball is a kick. Over the limit the kick is dropped quietly:
                    # the next accepted kick or goal resyncs that client.
                    if not peer.consume_event_token("ball_kick", refill_per_sec=8.0, burst=10.0):
                        continue
                    kick_payload, kick_err = manager.apply_ball_kick(
                        room, peer, data.get("pos"), data.get("vel")
                    )
                    if kick_payload is None:
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "invalid_ball_kick", "detail": kick_err},
                        )
                        continue
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(all_sockets, kick_payload)

                elif kind == "ball_goal":
                    if not peer.consume_event_token("ball_goal", refill_per_sec=1.0, burst=3.0):
                        continue
                    goal_payload, _goal_err = manager.apply_ball_goal(
                        room, peer, data.get("seq"), data.get("side")
                    )
                    if goal_payload is None:
                        # Not an error for the player: answer with the ball as the room knows it.
                        await manager.send_json_safe(websocket, manager.ball_state_payload(room))
                        continue
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(all_sockets, goal_payload)

                elif kind == "boss_spawn_event":
                    # Rate limit: max 2 spawns / 10 seconds per peer
                    if not peer.consume_event_token("boss_spawn", refill_per_sec=0.2, burst=2.0):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "rate_limited",
                                "detail": "boss_spawn_event rate limit exceeded (max 2 per 10s)",
                            },
                        )
                        continue
                    req_city = _sanitize_short_str(
                        data.get("city_id"),
                        peer.district or room.district,
                        max_len=48,
                    )
                    boss_summary, spawned_new = manager.spawn_boss_for_room(room, req_city)
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(
                        all_sockets,
                        {
                            "type": "boss_state_event",
                            "room_code": room.room_code,
                            "spawned_new": spawned_new,
                            "triggered_by": peer.player_id,
                            "triggered_by_name": peer.player_name,
                            "boss": boss_summary,
                            "server_time_ms": _server_time_ms(),
                        },
                    )

                elif kind == "boss_damage_event":
                    # Rate limit: max 10 strikes / second per peer
                    if not peer.consume_event_token("boss_damage", refill_per_sec=10.0, burst=10.0):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "rate_limited",
                                "detail": "boss_damage_event rate limit exceeded (max 10/sec)",
                            },
                        )
                        continue
                    boss_summary, last_hit, wp_broken_payload, defeated_payload = manager.apply_boss_strike(
                        room,
                        peer,
                        raw_damage=data.get("damage"),
                        raw_poise_damage=data.get("poise_damage", 0),
                        raw_channel=data.get("channel", "Kinetic"),
                        raw_weakpoint_id=data.get("weakpoint_id"),
                    )
                    if boss_summary is None:
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "boss_not_active",
                                "detail": "No active Co-Op Raid boss in room; send boss_spawn_event first",
                            },
                        )
                        continue
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(
                        all_sockets,
                        {
                            "type": "boss_state_event",
                            "room_code": room.room_code,
                            "boss": boss_summary,
                            "last_hit": last_hit,
                            "server_time_ms": _server_time_ms(),
                        },
                    )
                    if wp_broken_payload is not None:
                        await manager.broadcast_json(all_sockets, wp_broken_payload)
                    if defeated_payload is not None:
                        await manager.broadcast_json(all_sockets, defeated_payload)

                elif kind == "pvp_challenge_send":
                    if not peer.consume_event_token("pvp_challenge", refill_per_sec=1.0, burst=3.0):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "rate_limited",
                                "detail": "pvp_challenge_send rate limit exceeded",
                            },
                        )
                        continue
                    target_pid = _sanitize_short_str(data.get("target_player_id"), "", max_len=64)
                    req_city = _sanitize_short_str(
                        data.get("city_id"), peer.district or room.district, max_len=48
                    )
                    raw_cc = data.get("court_center")
                    court_center = _sanitize_vec3(raw_cc, PVP_DEFAULT_COURT_CENTER) if raw_cc is not None else list(PVP_DEFAULT_COURT_CENTER)
                    court_radius = _finite_float(data.get("court_radius_m"), PVP_DEFAULT_COURT_RADIUS_M, 5.5, 18.0)
                    norm_bracket = bool(data.get("normalized_bracket", False))
                    ch_payload, ch_err = manager.create_pvp_challenge(
                        room,
                        peer,
                        target_player_id=target_pid,
                        city_id=req_city,
                        court_center=court_center,
                        court_radius_m=court_radius,
                        normalized_bracket=norm_bracket,
                    )
                    if ch_payload is None:
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "pvp_challenge_rejected", "detail": ch_err},
                        )
                        continue
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(all_sockets, ch_payload)

                elif kind == "pvp_challenge_respond":
                    if not peer.consume_event_token("pvp_respond", refill_per_sec=2.0, burst=4.0):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "rate_limited",
                                "detail": "pvp_challenge_respond rate limit exceeded",
                            },
                        )
                        continue
                    cid = _sanitize_short_str(data.get("challenge_id"), "", max_len=64)
                    accept_flag = bool(data.get("accept", False))
                    outcome, resp_payload, resp_err = manager.respond_pvp_challenge(
                        room,
                        peer,
                        challenge_id=cid,
                        accept=accept_flag,
                    )
                    if outcome == "error" or resp_payload is None:
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "pvp_response_invalid", "detail": resp_err},
                        )
                        continue
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(all_sockets, resp_payload)

                elif kind == "pvp_attack_event":
                    # Max 4 real PvP strikes/sec per combatant (prevents click-macro exploits)
                    if not peer.consume_event_token("pvp_attack", refill_per_sec=4.0, burst=4.0):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "rate_limited",
                                "detail": "pvp_attack_event rate limit exceeded (max 4/sec)",
                            },
                        )
                        continue
                    req_match_id = _sanitize_short_str(data.get("match_id"), "", max_len=64)
                    state_payload, ended_payload, atk_err = manager.apply_pvp_attack(
                        room,
                        peer,
                        match_id=req_match_id,
                        raw_damage=data.get("damage", 16),
                        raw_poise_damage=data.get("poise_damage", 18),
                        raw_channel=data.get("channel", "Kinetic"),
                        raw_ability_name=data.get("ability_name", "Strike"),
                        raw_primitive=data.get("primitive", "Impulse"),
                        raw_origin=data.get("origin"),
                        raw_target_pos=data.get("target_pos"),
                    )
                    if state_payload is None:
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "pvp_attack_rejected", "detail": atk_err},
                        )
                        continue
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(all_sockets, state_payload)
                    if ended_payload is not None:
                        await manager.broadcast_json(all_sockets, ended_payload)

                elif kind == "pvp_forfeit":
                    if not peer.consume_event_token("pvp_forfeit", refill_per_sec=1.0, burst=2.0):
                        continue
                    req_match_id = _sanitize_short_str(data.get("match_id"), "", max_len=64)
                    ended_payload, ff_err = manager.forfeit_pvp_match(
                        room,
                        peer,
                        match_id=req_match_id or None,
                        reason="forfeit",
                    )
                    if ended_payload is None:
                        await manager.send_json_safe(
                            websocket,
                            {"type": "error", "code": "pvp_forfeit_rejected", "detail": ff_err},
                        )
                        continue
                    all_sockets = await manager.get_all_sockets(room)
                    await manager.broadcast_json(all_sockets, ended_payload)

                elif kind == "splat_postcard_share":
                    if not peer.consume_event_token("splat_postcard", refill_per_sec=1.0, burst=3.0):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "rate_limited",
                                "detail": "splat_postcard_share rate limit exceeded",
                            },
                        )
                        continue
                    raw_sha = str(data.get("sha256", "")).strip().lower()
                    if len(raw_sha) != 64 or any(c not in "0123456789abcdef" for c in raw_sha):
                        await manager.send_json_safe(
                            websocket,
                            {
                                "type": "error",
                                "code": "invalid_splat_sha256",
                                "detail": "splat_postcard_share requires a valid 64-hex SHA-256 digest",
                            },
                        )
                        continue
                    city_id_s = _sanitize_short_str(data.get("city_id"), "nyc_manhattan_lower", max_len=48)
                    title_s = _sanitize_short_str(data.get("title"), "3D Splat Postcard", max_len=64)
                    raw_cnt = data.get("splat_count", 0)
                    splat_cnt = int(raw_cnt) if isinstance(raw_cnt, int) and not isinstance(raw_cnt, bool) else 0
                    splat_cnt = max(0, min(24576, splat_cnt))
                    all_sockets = await manager.get_all_sockets(room)
                    room.shared_event_count += 1
                    await manager.broadcast_json(
                        all_sockets,
                        {
                            "type": "splat_postcard_shared",
                            "room_code": room.room_code,
                            "player_id": peer.player_id,
                            "player_name": peer.player_name,
                            "sha256": raw_sha,
                            "city_id": city_id_s,
                            "title": title_s,
                            "splat_count": splat_cnt,
                            "url": f"/v1/splats/{raw_sha}.scsplat",
                            "server_time_ms": _server_time_ms(),
                        },
                    )

                elif kind == "ping":
                    if not peer.consume_event_token("ping", refill_per_sec=6.0, burst=8.0):
                        continue
                    raw_ct = data.get("client_time_ms")
                    safe_ct: int | None = None
                    if isinstance(raw_ct, int) and not isinstance(raw_ct, bool):
                        safe_ct = max(0, min(9_999_999_999_999, raw_ct))
                    await manager.send_json_safe(
                        websocket,
                        {
                            "type": "pong",
                            "room_code": room.room_code,
                            "client_time_ms": safe_ct,
                            "server_time_ms": _server_time_ms(),
                        },
                    )

                else:
                    await manager.send_json_safe(
                        websocket,
                        {
                            "type": "error",
                            "code": "unknown_message_type",
                            "detail": f"Unsupported room message type: {kind!r}",
                        },
                    )

        except WebSocketDisconnect:
            pass
        finally:
            pvp_targets, pvp_end_payload = manager.handle_peer_disconnect_pvp(
                room.room_code, peer.player_id
            )
            if pvp_end_payload is not None and pvp_targets:
                with anyio.move_on_after(2.0, shield=True):
                    await manager.broadcast_json(pvp_targets, pvp_end_payload)
            survivors, left_payload = await manager.leave_peer(
                room.room_code, peer.player_id, websocket
            )
            if left_payload is not None and survivors:
                with anyio.move_on_after(2.0, shield=True):
                    await manager.broadcast_json(survivors, left_payload)

    return router
