"""RFC 9562 UUIDv7 generator and ISO-8601 UTC timestamp utilities."""

from __future__ import annotations

import secrets
import time
import uuid
from datetime import datetime, timezone


def generate_uuidv7() -> str:
    """Generate a time-ordered RFC 9562 UUIDv7 string (portable across SQLite & Postgres)."""
    ts_ms = time.time_ns() // 1_000_000
    rand_a = secrets.randbits(12)
    rand_b = secrets.randbits(62)

    # 48-bit timestamp | 4-bit version (0b0111) | 12-bit rand_a | 2-bit variant (0b10) | 62-bit rand_b
    value = (ts_ms & 0xFFFFFFFFFFFF) << 80
    value |= 0x7 << 76
    value |= (rand_a & 0xFFF) << 64
    value |= 0x2 << 62
    value |= rand_b & 0x3FFFFFFFFFFFFFFF
    return str(uuid.UUID(int=value))


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def utc_now_iso(dt: datetime | None = None) -> str:
    """Return canonical ISO-8601 UTC string ending in Z (millisecond precision)."""
    target = dt or utc_now()
    return target.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def utc_day_str(dt: datetime | None = None) -> str:
    """Return YYYY-MM-DD UTC date string."""
    target = dt or utc_now()
    return target.astimezone(timezone.utc).strftime("%Y-%m-%d")
