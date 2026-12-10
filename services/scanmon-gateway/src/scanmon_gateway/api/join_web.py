"""Same-Room LAN Party & Phone Web Companion Router for Scanmon (FastAPI).

Allows anyone in the same physical room to scan a QR code / visit:
    http://<MAC_LAN_IP>:8080/join/NYC1#token=<LAN_TOKEN>
snap any real-world object with their phone camera (sanitized client-side to a
784x784 EXIF-stripped neutral-#808080-matted WebP/JPEG < 220 KB), hatch their
unique Scanmon via `/v1/scans`, and immediately materialize & steer it live in
the shared 3D room via `/v1/rooms/{code}/ws`.

Static companion HTML/CSS/JS & offline Metal 4.0 artwork live cleanly under
`scanmon_gateway/static/companion/` and are composed per-request with a fresh
cryptographic CSP nonce (zero external scripts, CDNs, fonts, or inline handlers).
"""

from __future__ import annotations

import hmac
import json
import re
import secrets
from functools import lru_cache
from pathlib import Path
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request, status
from fastapi.responses import HTMLResponse

from scanmon_gateway import __version__
from scanmon_gateway.api.rooms import (
    DEFAULT_DISTRICT,
    MAX_PLAYERS_PER_ROOM,
    ROOM_CODE_REGEX,
    RoomManager,
)
from scanmon_gateway.config import GatewaySettings

DEFAULT_ROOM_CODE: str = "NYC1"

_LOOPBACK_HOSTS: frozenset[str] = frozenset({"127.0.0.1", "localhost", "::1"})
_HOST_HEADER_RE: re.Pattern[str] = re.compile(r"^[A-Za-z0-9.\-:\[\]]{1,128}$")
_SAFE_VERSION_RE: re.Pattern[str] = re.compile(r"^[0-9A-Za-z._\-+]{1,32}$")
_COMPANION_STATIC_DIR: Path = Path(__file__).resolve().parent.parent / "static" / "companion"


@lru_cache(maxsize=1)
def _load_companion_bundle() -> tuple[str, dict[str, str]]:
    """Load and compose static HTML, CSS, JS, and offline artwork data URIs once."""
    index_html = (_COMPANION_STATIC_DIR / "index.html").read_text(encoding="utf-8")
    css_src = (_COMPANION_STATIC_DIR / "companion.css").read_text(encoding="utf-8").rstrip("\n")
    js_src = (_COMPANION_STATIC_DIR / "companion.js").read_text(encoding="utf-8").rstrip("\n")
    art_map: dict[str, str] = json.loads(
        (_COMPANION_STATIC_DIR / "art_data.json").read_text(encoding="utf-8")
    )
    composed = index_html.replace("__COMPANION_CSS__", css_src).replace("__COMPANION_JS__", js_src)
    return composed, art_map


def sanitize_room_code(raw: str | None) -> tuple[str, bool]:
    """Validate a 4-char uppercase alphanumeric room code, falling back safely to NYC1.

    Returns `(clean_room_code, was_fallback)` where `was_fallback` is True only when
    non-empty untrusted input failed strict validation. Raw input is never echoed back.
    """
    if raw is None:
        return DEFAULT_ROOM_CODE, False
    cleaned = raw.strip().upper()
    if not cleaned:
        return DEFAULT_ROOM_CODE, False
    if ROOM_CODE_REGEX.match(cleaned):
        return cleaned, False
    return DEFAULT_ROOM_CODE, True


def _build_strict_csp(nonce: str, host_header: str | None) -> str:
    """Build strict same-origin CSP disallowing all external scripts, styles, and origins."""
    connect_sources = ["'self'"]
    if host_header:
        host_clean = host_header.strip()
        if _HOST_HEADER_RE.match(host_clean):
            connect_sources.append(f"ws://{host_clean}")
            connect_sources.append(f"wss://{host_clean}")
    return (
        "default-src 'none'; "
        f"script-src 'nonce-{nonce}'; "
        f"style-src 'nonce-{nonce}'; "
        "img-src 'self' data: blob:; "
        "media-src 'self' blob:; "
        f"connect-src {' '.join(connect_sources)}; "
        "base-uri 'none'; "
        "form-action 'self'; "
        "frame-ancestors 'none'; "
        "object-src 'none'"
    )


def _security_html_headers(nonce: str, host_header: str | None) -> dict[str, str]:
    return {
        "Content-Security-Policy": _build_strict_csp(nonce, host_header),
        "Cache-Control": "no-store",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "X-Frame-Options": "DENY",
    }


def _render_companion_html(
    *,
    room_code: str,
    nonce: str,
    lan_auth_required: bool,
    room_fallback: bool,
    max_players: int,
    gateway_version: str,
) -> str:
    """Render the self-contained Scanmon Mobile & Desktop Game Companion."""
    safe_code, _ = sanitize_room_code(room_code)
    safe_ver = gateway_version if _SAFE_VERSION_RE.match(gateway_version) else "0.1.0"
    safe_max = max(1, min(64, int(max_players)))
    html, art_map = _load_companion_bundle()
    html = html.replace("__CSP_NONCE__", nonce)
    html = html.replace("__ROOM_CODE__", safe_code)
    html = html.replace("__LAN_AUTH_REQUIRED__", "true" if lan_auth_required else "false")
    html = html.replace("__ROOM_FALLBACK__", "true" if room_fallback else "false")
    html = html.replace("__MAX_PLAYERS__", str(safe_max))
    html = html.replace("__GATEWAY_VERSION__", safe_ver)
    for token, data_uri in art_map.items():
        html = html.replace(token, data_uri)
    return html


def create_join_web_router(
    settings: GatewaySettings | None = None,
    *,
    lan_token: str | None = None,
    room_manager: RoomManager | None = None,
) -> APIRouter:
    """Create a self-contained FastAPI APIRouter for the Same-Room LAN Party Companion."""
    cfg = settings or GatewaySettings.from_env()
    is_non_loopback = cfg.host not in _LOOPBACK_HOSTS
    cfg_lan_exposed = bool(cfg.allow_lan or is_non_loopback)

    fallback_lan_token: str | None = lan_token
    if fallback_lan_token is None and cfg_lan_exposed:
        fallback_lan_token = cfg.lan_bearer_token or secrets.token_urlsafe(32)

    router = APIRouter(tags=["lan_party_companion"])

    def _resolve_effective_lan_token(request: Request) -> str | None:
        if lan_token is not None:
            return lan_token
        app_token = getattr(request.app.state, "lan_token", None)
        if isinstance(app_token, str) and app_token:
            return app_token
        return fallback_lan_token

    def _resolve_room_manager(request: Request) -> RoomManager | None:
        if room_manager is not None:
            return room_manager
        mgr = getattr(request.app.state, "room_manager", None)
        return mgr if isinstance(mgr, RoomManager) else None

    def verify_party_lan_auth(request: Request) -> None:
        expected = _resolve_effective_lan_token(request)
        if expected is None:
            return
        auth_header = request.headers.get("authorization", "")
        if not auth_header.startswith("Bearer "):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Missing Bearer token required in --allow-lan mode",
            )
        provided = auth_header[7:].strip()
        if not hmac.compare_digest(provided, expected):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid Bearer token",
            )

    def _serve_join_page(request: Request, raw_room_code: str | None) -> HTMLResponse:
        clean_code, was_fallback = sanitize_room_code(raw_room_code)
        nonce = secrets.token_urlsafe(18)
        effective_token = _resolve_effective_lan_token(request)
        mgr = _resolve_room_manager(request)
        max_players = mgr.max_players_per_room if mgr is not None else MAX_PLAYERS_PER_ROOM
        html = _render_companion_html(
            room_code=clean_code,
            nonce=nonce,
            lan_auth_required=effective_token is not None,
            room_fallback=was_fallback,
            max_players=max_players,
            gateway_version=__version__,
        )
        return HTMLResponse(
            content=html,
            status_code=200,
            media_type="text/html; charset=utf-8",
            headers=_security_html_headers(nonce, request.headers.get("host")),
        )

    @router.get("/join", response_class=HTMLResponse)
    async def join_default_room(request: Request) -> HTMLResponse:
        return _serve_join_page(request, DEFAULT_ROOM_CODE)

    @router.get("/join/{room_code:path}", response_class=HTMLResponse)
    async def join_named_room(request: Request, room_code: str) -> HTMLResponse:
        return _serve_join_page(request, room_code)

    @router.get("/v1/party/info", dependencies=[Depends(verify_party_lan_auth)])
    async def get_party_info(request: Request) -> dict[str, Any]:
        mgr = _resolve_room_manager(request)
        active_rooms = await mgr.list_rooms() if mgr is not None else []
        max_players = mgr.max_players_per_room if mgr is not None else MAX_PLAYERS_PER_ROOM
        effective_token = _resolve_effective_lan_token(request)
        app_settings = getattr(request.app.state, "settings", None)
        effective_cfg = app_settings if isinstance(app_settings, GatewaySettings) else cfg
        return {
            "active_rooms": active_rooms,
            "default_room": DEFAULT_ROOM_CODE,
            "allow_lan": bool(effective_cfg.allow_lan or (effective_token is not None)),
            "max_players_per_room": max_players,
            "gateway_version": __version__,
            "lan_auth_required": effective_token is not None,
            "default_district": DEFAULT_DISTRICT,
        }

    return router
