"""Configuration loading for Scanmon Gateway (strictly env-driven, zero bundled secrets)."""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

GATEWAY_ROOT = Path(__file__).resolve().parents[2]
REPO_ROOT = GATEWAY_ROOT.parent.parent
# Bodies built for species discovered at run time are data, not authored assets, so they are
# written beside the database. The authored shells under tools/creature-lab stay read only.
RUNTIME_SHELLS_DIR = GATEWAY_ROOT / "data" / "shells"
SCHEMAS_DIR = REPO_ROOT / "schemas"

MAX_UPLOAD_BYTES = 262_144  # 256 KiB hard upload cap
MAX_IMAGE_PIXELS = 1_000_000  # Decompression bomb ceiling
EXPECTED_IMAGE_SIZE = (784, 784)  # 784x784 WebP = 784 Claude 28x28 visual tokens


@dataclass(frozen=True, slots=True)
class GatewaySettings:
    """Runtime settings for the Scanmon Gateway."""

    vision_provider: str = "fixture"
    anthropic_api_key: str | None = None
    anthropic_model: str = "claude-haiku-5-5"
    # Latency settings of the vision call. An empty thinking value leaves the model's default.
    vision_effort: str = "low"
    # "disabled": the photo reading never stops to think first (a measured 4 s stall when it did).
    vision_thinking: str = "disabled"
    # The long vision prompt is cached for an hour; "5m" keeps the short default.
    vision_cache_ttl: str = "1h"
    # Off: an object of an unseen kind gets a creature compiled by rules, with no design call.
    genesis_enabled: bool = True
    # Settings of the species design call. An empty value leaves the model's own default.
    genesis_model: str = "claude-opus-5-5"
    # "low" | "medium" | "high" | "xhigh" | "max". The default of claude-opus-5-5 is medium.
    genesis_effort: str = ""
    # "fast": the same model writes up to 2.5 times faster, at twice the price.
    genesis_speed: str = ""
    genesis_thinking: str = ""
    # "1h" keeps the design prompt cached for an hour (written at 2x input instead of 1.25x).
    genesis_cache_ttl: str = "5m"
    # On: Blender starts on a new species' body as soon as the design reply has written the body
    # spec, instead of after the whole reply. Off until the game can take a body that is ready
    # before the creature has been revealed.
    early_body_build: bool = False
    # On: `POST /v1/scans` also takes a typed reading of an object in place of the photo
    # reading (`seed_reading`), which is how species are made from a list of kinds before an
    # event. Off for an event: a typed reading skips the photo's safety check.
    seeding: bool = False
    # Limits by the clock. One design attempt was measured at 42 s and a whole new-species scan
    # at about 45 s; a stream that stalls but keeps sending keep-alives would otherwise never end.
    genesis_attempt_timeout_s: float = 90.0
    # A design attempt is not sent when the scan has less than this left (one took 42 s).
    genesis_min_attempt_s: float = 45.0
    # A whole scan, from the photo being received. Past it the scan fails with a plain message
    # and the player's place is given back.
    scan_job_timeout_s: float = 180.0
    daily_budget_usd: float = 2.50
    db_backend: str = "sqlite"  # "sqlite" | "postgres"
    database_url: str | None = None
    db_path: Path = GATEWAY_ROOT / "data" / "scanmon.sqlite3"
    blob_backend: str = "local"  # "local" | "s3"
    blob_dir: Path = GATEWAY_ROOT / "data" / "blobs"
    s3_bucket: str | None = None
    s3_prefix: str = "scanmon"
    s3_endpoint_url: str | None = None
    s3_region: str = "auto"
    shells_dir: Path = RUNTIME_SHELLS_DIR
    async_shell_synthesis: bool = True
    host: str = "127.0.0.1"
    port: int = 8787
    allow_lan: bool = False
    lan_bearer_token: str | None = None
    daily_novel_scan_cap: int = 12
    require_exact_784: bool = True

    @property
    def daily_budget_micro_usd(self) -> int:
        return int(round(self.daily_budget_usd * 1_000_000))

    @classmethod
    def from_env(cls) -> "GatewaySettings":
        db_raw = os.getenv("SCANMON_DB_PATH", "data/scanmon.sqlite3")
        blob_raw = os.getenv("SCANMON_BLOB_DIR", "data/blobs")
        shells_raw = os.getenv("SCANMON_SHELLS_DIR", "")
        db_path = Path(db_raw) if Path(db_raw).is_absolute() else (GATEWAY_ROOT / db_raw)
        blob_dir = Path(blob_raw) if Path(blob_raw).is_absolute() else (GATEWAY_ROOT / blob_raw)
        shells_dir = (
            (Path(shells_raw) if Path(shells_raw).is_absolute() else (REPO_ROOT / shells_raw))
            if shells_raw.strip()
            else RUNTIME_SHELLS_DIR
        )

        api_key = os.getenv("ANTHROPIC_API_KEY") or None
        provider = os.getenv("SCANMON_VISION_PROVIDER")
        if not provider:
            provider = "anthropic" if api_key else "fixture"

        db_backend = os.getenv("SCANMON_DB_BACKEND", "sqlite").strip().lower()
        database_url = os.getenv("SCANMON_DATABASE_URL") or None
        blob_backend = os.getenv("SCANMON_BLOB_BACKEND", "local").strip().lower()

        return cls(
            vision_provider=provider.strip().lower(),
            anthropic_api_key=api_key,
            anthropic_model=os.getenv("ANTHROPIC_MODEL", "claude-haiku-5-5").strip(),
            vision_effort=os.getenv("SCANMON_VISION_EFFORT", "low").strip().lower(),
            vision_thinking=os.getenv("SCANMON_VISION_THINKING", "disabled").strip().lower(),
            vision_cache_ttl=os.getenv("SCANMON_VISION_CACHE_TTL", "1h").strip().lower(),
            genesis_enabled=os.getenv("SCANMON_GENESIS", "on").strip().lower()
            not in {"0", "off", "false", "no"},
            genesis_model=os.getenv("SCANMON_GENESIS_MODEL", "").strip() or "claude-opus-5-5",
            genesis_effort=os.getenv("SCANMON_GENESIS_EFFORT", "").strip().lower(),
            genesis_speed=os.getenv("SCANMON_GENESIS_SPEED", "").strip().lower(),
            genesis_thinking=os.getenv("SCANMON_GENESIS_THINKING", "").strip().lower(),
            genesis_cache_ttl=os.getenv("SCANMON_GENESIS_CACHE_TTL", "5m").strip().lower(),
            early_body_build=os.getenv("SCANMON_EARLY_BODY", "off").strip().lower()
            in {"1", "on", "true", "yes"},
            seeding=os.getenv("SCANMON_SEEDING", "off").strip().lower()
            in {"1", "on", "true", "yes"},
            genesis_attempt_timeout_s=float(os.getenv("SCANMON_GENESIS_ATTEMPT_TIMEOUT_S", "90")),
            genesis_min_attempt_s=float(os.getenv("SCANMON_GENESIS_MIN_ATTEMPT_S", "45")),
            scan_job_timeout_s=float(os.getenv("SCANMON_SCAN_JOB_TIMEOUT_S", "180")),
            daily_budget_usd=float(os.getenv("SCANMON_DAILY_BUDGET_USD", "2.50")),
            db_backend=db_backend,
            database_url=database_url,
            db_path=db_path,
            blob_backend=blob_backend,
            blob_dir=blob_dir,
            s3_bucket=os.getenv("SCANMON_S3_BUCKET") or None,
            s3_prefix=os.getenv("SCANMON_S3_PREFIX", "scanmon").strip(),
            s3_endpoint_url=os.getenv("SCANMON_S3_ENDPOINT_URL") or None,
            s3_region=os.getenv("SCANMON_S3_REGION", "auto").strip(),
            shells_dir=shells_dir,
            async_shell_synthesis=os.getenv("SCANMON_ASYNC_SHELL_SYNTHESIS", "1").strip()
            not in {"0", "false", "no"},
            host=os.getenv("SCANMON_HOST", "127.0.0.1").strip(),
            port=int(os.getenv("SCANMON_PORT", "8787")),
            allow_lan=os.getenv("SCANMON_ALLOW_LAN", "0").strip() in {"1", "true", "yes"},
            lan_bearer_token=os.getenv("SCANMON_LAN_TOKEN") or None,
            daily_novel_scan_cap=int(os.getenv("SCANMON_DAILY_NOVEL_SCAN_CAP", "12")),
            require_exact_784=os.getenv("SCANMON_REQUIRE_EXACT_784", "1").strip()
            not in {"0", "false", "no"},
        )
