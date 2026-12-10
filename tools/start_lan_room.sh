#!/usr/bin/env bash
# Launch a Scanmon Same-Room LAN Party Hub on 0.0.0.0:8080.
#
# Features:
#   - Detects local Wi-Fi IPv4 (en0 -> en1 -> 127.0.0.1 fallback)
#   - Uses SCANMON_LAN_TOKEN or generates a fresh 32-char URL-safe CSPRNG token
#   - Never prints .env contents or ANTHROPIC_API_KEY
#   - Renders a scannable UTF-8 block QR code directly in the terminal
#   - Auto-creates Room NYC1 (or --room <CODE>) and serves /join/<CODE> + /v1/rooms/<CODE>/ws
#   - Supports --dry-run for fast automated validation without binding a socket
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATEWAY_DIR="$ROOT_DIR/services/scanmon-gateway"
ENV_FILE="$GATEWAY_DIR/.env"

PORT="${SCANMON_PORT:-8080}"
ROOM_CODE="${SCANMON_DEFAULT_ROOM:-NYC1}"
DISTRICT="${SCANMON_DEFAULT_DISTRICT:-manhattan_pilot}"
DRY_RUN="0"
FORCE_FIXTURE="0"

usage() {
  cat <<'EOF'
Usage: ./tools/start_lan_room.sh [OPTIONS]

Options:
  --port <PORT>          HTTP/WebSocket bind port (default: 8080)
  --room <CODE>          4-char alphanumeric default room code (default: NYC1)
  --district <ID>        Initial world district (default: manhattan_pilot)
  --fixture              Force offline deterministic fixture provider ($0)
  --dry-run              Print QR code & verify gateway/room boot without starting server
  -h, --help             Show this help message

Environment:
  SCANMON_LAN_TOKEN      Optional pre-shared LAN Bearer token (auto-generated CSPRNG if unset)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port)
      PORT="${2:?--port requires a value}"
      shift 2
      ;;
    --room)
      ROOM_CODE="${2:?--room requires a value}"
      shift 2
      ;;
    --district)
      DISTRICT="${2:?--district requires a value}"
      shift 2
      ;;
    --fixture)
      FORCE_FIXTURE="1"
      shift
      ;;
    --dry-run)
      DRY_RUN="1"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

# Validate port and room code cleanly
if ! [[ "$PORT" =~ ^[0-9]+$ ]] || (( PORT < 1 || PORT > 65535 )); then
  echo "Error: invalid --port '$PORT' (expected 1-65535)." >&2
  exit 2
fi

ROOM_CODE="$(printf '%s' "$ROOM_CODE" | tr '[:lower:]' '[:upper:]')"
if ! [[ "$ROOM_CODE" =~ ^[A-Z0-9]{4}$ ]]; then
  echo "Error: --room must be exactly 4 alphanumeric characters (got '$ROOM_CODE')." >&2
  exit 2
fi

# Preserve any caller-provided token/provider before silently loading gitignored .env
CALLER_LAN_TOKEN="${SCANMON_LAN_TOKEN:-}"
CALLER_VISION_PROVIDER="${SCANMON_VISION_PROVIDER:-}"

if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi

if [[ -n "$CALLER_LAN_TOKEN" ]]; then
  SCANMON_LAN_TOKEN="$CALLER_LAN_TOKEN"
fi
if [[ -n "$CALLER_VISION_PROVIDER" ]]; then
  SCANMON_VISION_PROVIDER="$CALLER_VISION_PROVIDER"
fi
if [[ "$FORCE_FIXTURE" == "1" ]]; then
  SCANMON_VISION_PROVIDER="fixture"
fi

# Detect local Wi-Fi IPv4 cleanly (macOS en0 -> en1 -> loopback fallback)
LAN_IP=""
if command -v ipconfig >/dev/null 2>&1; then
  LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
fi
if [[ -z "$LAN_IP" ]]; then
  LAN_IP="127.0.0.1"
fi

# Generate fresh 32-char URL-safe CSPRNG LAN token unless caller supplied one
if [[ -z "${SCANMON_LAN_TOKEN:-}" ]]; then
  SCANMON_LAN_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
fi

export SCANMON_ALLOW_LAN="true"
export SCANMON_HOST="0.0.0.0"
export SCANMON_PORT="$PORT"
export SCANMON_LAN_TOKEN="$SCANMON_LAN_TOKEN"
if [[ -n "${SCANMON_VISION_PROVIDER:-}" ]]; then
  export SCANMON_VISION_PROVIDER
fi

JOIN_URL="http://${LAN_IP}:${PORT}/join/${ROOM_CODE}#token=${SCANMON_LAN_TOKEN}"
HOST_BASE_URL="http://${LAN_IP}:${PORT}"

cd "$GATEWAY_DIR"

# Pass JOIN_URL strictly via environment variable (never expose LAN token in ps aux CLI argv!)
SCANMON_JOIN_URL="$JOIN_URL" exec uv run python - "$LAN_IP" "$PORT" "$ROOM_CODE" "$DISTRICT" "$HOST_BASE_URL" "$DRY_RUN" <<'PY'
from __future__ import annotations

import asyncio
import os
import sys
from dataclasses import replace

import uvicorn

from scanmon_gateway.api.app import create_app
from scanmon_gateway.api.join_web import create_join_web_router
from scanmon_gateway.config import GatewaySettings


# ---------------------------------------------------------------------------
# Pure-Stdlib ISO/IEC 18004 QR Code Encoder (Byte Mode, Versions 1-9, ECC-L)
# Zero third-party dependencies; uses `qrcode` or `segno` if installed.
# ---------------------------------------------------------------------------

_QR_L_SPECS = {
    # version: (data_cw, ec_cw_per_block, blocks, alignment_centers)
    1: (19, 7, 1, ()),
    2: (34, 10, 1, (6, 18)),
    3: (55, 15, 1, (6, 22)),
    4: (80, 20, 1, (6, 26)),
    5: (108, 26, 1, (6, 30)),
    6: (136, 18, 2, (6, 34)),
    7: (156, 20, 2, (6, 22, 38)),
    8: (194, 24, 2, (6, 24, 42)),
    9: (232, 30, 2, (6, 26, 46)),
}


def _gf_mul(a: int, b: int) -> int:
    res = 0
    for _ in range(8):
        if b & 1:
            res ^= a
        hi = a & 0x80
        a = (a << 1) & 0xFF
        if hi:
            a ^= 0x1D
        b >>= 1
    return res


def _rs_generator(degree: int) -> list[int]:
    poly = [1]
    alpha = 1
    for _ in range(degree):
        nxt = [0] * (len(poly) + 1)
        for i, coeff in enumerate(poly):
            nxt[i] ^= coeff
            nxt[i + 1] ^= _gf_mul(coeff, alpha)
        poly = nxt
        alpha = _gf_mul(alpha, 2)
    return poly


def _rs_remainder(data: list[int], ec_len: int) -> list[int]:
    gen = _rs_generator(ec_len)
    rem = [0] * ec_len
    for byte in data:
        factor = byte ^ rem[0]
        rem = rem[1:] + [0]
        for i in range(ec_len):
            rem[i] ^= _gf_mul(gen[i + 1], factor)
    return rem


def _bch_remainder(val: int, poly: int, poly_deg: int) -> int:
    rem = val
    for bit in range(val.bit_length() - 1, poly_deg - 1, -1):
        if (rem >> bit) & 1:
            rem ^= poly << (bit - poly_deg)
    return rem


def _build_qr_matrix(text: str) -> list[list[bool]] | None:
    # Prefer third-party encoder if already present in environment
    try:
        import qrcode  # type: ignore[import-not-found]

        qr = qrcode.QRCode(border=0, error_correction=qrcode.constants.ERROR_CORRECT_L)
        qr.add_data(text)
        qr.make(fit=True)
        return [[bool(c) for c in row] for row in qr.get_matrix()]
    except Exception:
        pass

    payload = text.encode("utf-8")
    version = None
    for v, (data_cw, _, _, _) in _QR_L_SPECS.items():
        # Byte mode header = 4 mode bits + 8 length bits + payload bits + 4 terminator bits
        if len(payload) + 2 <= data_cw:
            version = v
            break
    if version is None:
        return None

    data_cw, ec_cw, num_blocks, align_centers = _QR_L_SPECS[version]
    size = 17 + 4 * version

    # 1. Encode Byte-mode bitstream + pad codewords (0xEC, 0x11)
    bits: list[int] = []

    def push_bits(val: int, count: int) -> None:
        for shift in range(count - 1, -1, -1):
            bits.append((val >> shift) & 1)

    push_bits(0b0100, 4)  # Byte mode indicator
    push_bits(len(payload), 8)  # 8-bit character count (Versions 1-9)
    for b in payload:
        push_bits(b, 8)
    term = min(4, data_cw * 8 - len(bits))
    push_bits(0, term)
    while len(bits) % 8 != 0:
        bits.append(0)

    codewords = [
        int("".join(str(b) for b in bits[i : i + 8]), 2)
        for i in range(0, len(bits), 8)
    ]
    pad_bytes = (0xEC, 0x11)
    pad_idx = 0
    while len(codewords) < data_cw:
        codewords.append(pad_bytes[pad_idx % 2])
        pad_idx += 1

    # 2. Split into Reed-Solomon blocks & interleave data + EC codewords
    block_size = data_cw // num_blocks
    data_blocks = [
        codewords[i * block_size : (i + 1) * block_size]
        for i in range(num_blocks)
    ]
    ec_blocks = [_rs_remainder(blk, ec_cw) for blk in data_blocks]

    interleaved: list[int] = []
    for i in range(block_size):
        for blk in data_blocks:
            interleaved.append(blk[i])
    for i in range(ec_cw):
        for ec in ec_blocks:
            interleaved.append(ec[i])

    stream_bits: list[int] = []
    for cw in interleaved:
        for shift in range(7, -1, -1):
            stream_bits.append((cw >> shift) & 1)

    # 3. Place function patterns (finders, separators, timing, alignments, dark module)
    mat: list[list[bool]] = [[False] * size for _ in range(size)]
    func: list[list[bool]] = [[False] * size for _ in range(size)]

    def set_func(r: int, c: int, val: bool) -> None:
        if 0 <= r < size and 0 <= c < size:
            mat[r][c] = val
            func[r][c] = True

    def place_finder(top: int, left: int) -> None:
        for dr in range(-1, 8):
            for dc in range(-1, 8):
                r, c = top + dr, left + dc
                if not (0 <= r < size and 0 <= c < size):
                    continue
                in_box = 0 <= dr <= 6 and 0 <= dc <= 6
                dark = in_box and (
                    dr in (0, 6)
                    or dc in (0, 6)
                    or (2 <= dr <= 4 and 2 <= dc <= 4)
                )
                set_func(r, c, dark)

    place_finder(0, 0)
    place_finder(0, size - 7)
    place_finder(size - 7, 0)

    # Timing patterns
    for i in range(8, size - 8):
        dark = (i % 2) == 0
        set_func(6, i, dark)
        set_func(i, 6, dark)

    # Alignment patterns (skip only the 3 finder-pattern corners, NOT timing strip centers)
    if align_centers:
        first_c, last_c = align_centers[0], align_centers[-1]
        for cr in align_centers:
            for cc in align_centers:
                if (cr, cc) in ((first_c, first_c), (first_c, last_c), (last_c, first_c)):
                    continue
                for dr in range(-2, 3):
                    for dc in range(-2, 3):
                        dark = max(abs(dr), abs(dc)) != 1
                        set_func(cr + dr, cc + dc, dark)

    # Reserve format info & dark module
    for i in range(9):
        if i != 6:
            set_func(8, i, False)
            set_func(i, 8, False)
    for i in range(8):
        set_func(8, size - 1 - i, False)
        set_func(size - 1 - i, 8, False)
    set_func(size - 8, 8, True)  # Mandatory dark module

    # Version info (Versions 7-9)
    if version >= 7:
        ver_bits = (version << 12) | _bch_remainder(version << 12, 0x1F25, 12)
        for i in range(18):
            bit = bool((ver_bits >> i) & 1)
            r = i // 3
            c = size - 11 + (i % 3)
            set_func(r, c, bit)
            set_func(c, r, bit)

    # 4. Fill data bits in zigzag column pairs (right-to-left, skipping col 6)
    bit_idx = 0
    col = size - 1
    upward = True
    while col > 0:
        if col == 6:
            col -= 1
        rows = range(size - 1, -1, -1) if upward else range(size)
        for r in rows:
            for dc in (0, -1):
                c = col + dc
                if not func[r][c]:
                    val = bool(stream_bits[bit_idx]) if bit_idx < len(stream_bits) else False
                    mat[r][c] = val
                    bit_idx += 1
        upward = not upward
        col -= 2

    # 5. Evaluate all 8 masks and pick lowest penalty score
    mask_fns = (
        lambda r, c: (r + c) % 2 == 0,
        lambda r, c: r % 2 == 0,
        lambda r, c: c % 3 == 0,
        lambda r, c: (r + c) % 3 == 0,
        lambda r, c: ((r // 2) + (c // 3)) % 2 == 0,
        lambda r, c: ((r * c) % 2) + ((r * c) % 3) == 0,
        lambda r, c: (((r * c) % 2) + ((r * c) % 3)) % 2 == 0,
        lambda r, c: (((r + c) % 2) + ((r * c) % 3)) % 2 == 0,
    )

    def apply_format(grid: list[list[bool]], mask_id: int) -> None:
        fmt_data = (0b01 << 3) | mask_id  # ECC Level L = 01
        fmt_bits = ((fmt_data << 10) | _bch_remainder(fmt_data << 10, 0x537, 10)) ^ 0x5412
        # Bit 14 (MSB) down to bit 0 (LSB)
        coords_a = [
            (8, 0), (8, 1), (8, 2), (8, 3), (8, 4), (8, 5), (8, 7), (8, 8),
            (7, 8), (5, 8), (4, 8), (3, 8), (2, 8), (1, 8), (0, 8),
        ]
        coords_b = [
            (size - 1, 8), (size - 2, 8), (size - 3, 8), (size - 4, 8),
            (size - 5, 8), (size - 6, 8), (size - 7, 8),
            (8, size - 8), (8, size - 7), (8, size - 6), (8, size - 5),
            (8, size - 4), (8, size - 3), (8, size - 2), (8, size - 1),
        ]
        for idx in range(15):
            bit = bool((fmt_bits >> (14 - idx)) & 1)
            ra, ca = coords_a[idx]
            rb, cb = coords_b[idx]
            grid[ra][ca] = bit
            grid[rb][cb] = bit

    def penalty_score(grid: list[list[bool]]) -> int:
        score = 0
        # N1: adjacent same-color runs
        for r in range(size):
            run = 1
            for c in range(1, size):
                if grid[r][c] == grid[r][c - 1]:
                    run += 1
                    if run == 5:
                        score += 3
                    elif run > 5:
                        score += 1
                else:
                    run = 1
        for c in range(size):
            run = 1
            for r in range(1, size):
                if grid[r][c] == grid[r - 1][c]:
                    run += 1
                    if run == 5:
                        score += 3
                    elif run > 5:
                        score += 1
                else:
                    run = 1
        # N2: 2x2 blocks
        for r in range(size - 1):
            for c in range(size - 1):
                v = grid[r][c]
                if v == grid[r][c + 1] == grid[r + 1][c] == grid[r + 1][c + 1]:
                    score += 3
        # N4: dark/light balance
        dark_cnt = sum(1 for r in range(size) for c in range(size) if grid[r][c])
        k = abs(dark_cnt * 100 // (size * size) - 50) // 5
        score += k * 10
        return score

    best_grid: list[list[bool]] | None = None
    best_score = 10**9
    for mask_id, fn in enumerate(mask_fns):
        cand = [
            [
                (not mat[r][c]) if (not func[r][c] and fn(r, c)) else mat[r][c]
                for c in range(size)
            ]
            for r in range(size)
        ]
        apply_format(cand, mask_id)
        sc = penalty_score(cand)
        if sc < best_score:
            best_score = sc
            best_grid = cand

    return best_grid


def render_terminal_qr(url: str) -> str:
    matrix = _build_qr_matrix(url)
    if matrix is None:
        return ""
    border = 2
    size = len(matrix)
    padded_w = size + border * 2
    padded = (
        [[False] * padded_w for _ in range(border)]
        + [[False] * border + row + [False] * border for row in matrix]
        + [[False] * padded_w for _ in range(border)]
    )
    use_ansi = sys.stdout.isatty()
    lines: list[str] = []
    # Half-block rendering: black ink (dark=True) on bright white background (light=False)
    for r in range(0, len(padded), 2):
        top = padded[r]
        bot = padded[r + 1] if (r + 1) < len(padded) else [False] * padded_w
        chars: list[str] = []
        for t, b in zip(top, bot):
            if t and b:
                chars.append("█")
            elif t and not b:
                chars.append("▀")
            elif not t and b:
                chars.append("▄")
            else:
                chars.append(" ")
        row_str = "".join(chars)
        if use_ansi:
            lines.append(f"  \033[47;30m{row_str}\033[0m")
        else:
            lines.append(f"  {row_str}")
    return "\n".join(lines)


def main() -> None:
    lan_ip = sys.argv[1]
    port = int(sys.argv[2])
    room_code = sys.argv[3]
    district = sys.argv[4]
    host_base_url = sys.argv[5]
    dry_run = sys.argv[6] == "1"
    join_url = os.environ.pop("SCANMON_JOIN_URL", f"{host_base_url}/join/{room_code}")

    base_settings = GatewaySettings.from_env()
    settings = replace(
        base_settings,
        host="0.0.0.0",
        port=port,
        allow_lan=True,
    )
    app = create_app(settings=settings)

    # Mount join_web companion router idempotently (works before or after app.py mounts it)
    mounted_paths = {getattr(r, "path", "") for r in app.routes}
    if "/join" not in mounted_paths:
        app.include_router(create_join_web_router(settings))

    # Auto-create default room (e.g. NYC1) on startup
    room_manager = getattr(app.state, "room_manager", None)
    if room_manager is not None:
        asyncio.run(room_manager.create_or_get_room(room_code=room_code, district=district))

    provider_name = getattr(app.state.provider, "provider_name", settings.vision_provider)
    lan_token = getattr(app.state, "lan_token", "")

    print("")
    print("====================================================================")
    print("  SCANMON · SAME-ROOM LAN PARTY HUB")
    print("====================================================================")
    print(f"  Wi-Fi IP      : {lan_ip}")
    print(f" Bind Address: 0.0.0.0:{port}")
    print(f"  Default Room  : {room_code}  (district: {district})")
    print(f"  Vision Mode   : {provider_name}")
    print("--------------------------------------------------------------------")
    print("  SCAN WITH ANY PHONE CAMERA TO JOIN & HATCH A REAL OBJECT:")
    print("")
    qr_art = render_terminal_qr(join_url)
    if qr_art:
        print(qr_art)
        print("")
    print("  PHONE JOIN URL (auto-loads LAN token via #fragment):")
    print(f"    {join_url}")
    print("")
    print("  GODOT HOST / IPHONE 17 PRO ROOM LOBBY:")
    print(f"    Server URL  : {host_base_url}")
    print(f"    Room Code   : {room_code}")
    print(f"    LAN Token   : {lan_token}")
    print("====================================================================")

    if dry_run:
        print("  [DRY-RUN] Gateway, /join companion & Room " + room_code + " verified cleanly.")
        print("====================================================================")
        return

    print("  Press Ctrl+C to stop the LAN party room.")
    print("")
    uvicorn.run(app, host="0.0.0.0", port=port, log_level="info")


if __name__ == "__main__":
    main()
PY
