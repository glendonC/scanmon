"""CLI entrypoint for Scanmon AI Gateway (defaults strictly to 127.0.0.1:8787)."""

from __future__ import annotations

import argparse
from dataclasses import replace

import uvicorn

from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import GatewaySettings


def main() -> None:
    parser = argparse.ArgumentParser(description="Run the Scanmon AI Gateway")
    parser.add_argument("--host", default=None, help="Bind host (default 127.0.0.1)")
    parser.add_argument("--port", type=int, default=None, help="Bind port (default 8787)")
    parser.add_argument(
        "--allow-lan",
        action="store_true",
        help="Opt-in LAN binding on 0.0.0.0 with mandatory CSPRNG Bearer authentication",
    )
    args = parser.parse_args()

    settings = GatewaySettings.from_env()
    if args.allow_lan:
        settings = replace(settings, allow_lan=True, host=args.host or "0.0.0.0")
    elif args.host:
        settings = replace(settings, host=args.host)
    if args.port:
        settings = replace(settings, port=args.port)

    app = create_app(settings=settings)
    if getattr(app.state, "lan_token", None):
        print(f"[scanmon-gateway] LAN mode enabled on {settings.host}:{settings.port}")
        print(f"[scanmon-gateway] Authorization: Bearer {app.state.lan_token}")
    else:
        print(f"[scanmon-gateway] Loopback mode on {settings.host}:{settings.port}")

    uvicorn.run(app, host=settings.host, port=settings.port)


if __name__ == "__main__":
    main()
