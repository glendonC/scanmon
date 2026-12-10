"""Hardened FastAPI Gateway for Scanmon.

Security & Reliability Controls:
  - Default bind 127.0.0.1:8787 (opt-in --allow-lan requires CSPRNG Bearer token)
  - Raw ASGI MaxUploadBytesMiddleware enforcing MAX_UPLOAD_BYTES = 262_144 BEFORE body read
  - Image.MAX_IMAGE_PIXELS = 1_000_000 decompression bomb defense + EXIF stripping + exact (784, 784) check
  - Zero raw photo persistence (RAM-only inference; JSON-only SHA-256 blob store)
  - 24h per-player RE_ENCOUNTER dedup ($0), 12 novel scans/day cap, daily spend kill-switch
"""

from __future__ import annotations

import asyncio
import hashlib
import math
import struct
import hmac
import json
import logging
import re
import secrets
import time
from collections import defaultdict
from collections.abc import Callable
from dataclasses import asdict
from pathlib import Path
from typing import Any

from fastapi import Depends, FastAPI, HTTPException, Request, Response, status
from fastapi.responses import JSONResponse
from PIL import Image
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from scanmon_gateway import __version__
from scanmon_gateway.api.join_web import create_join_web_router
from scanmon_gateway.api.rooms import create_rooms_router
from scanmon_gateway.api.scan_jobs import (
    SCAN_TOO_LONG_DETAIL,
    ScanJob,
    ScanJobStore,
    known_species_preview,
    partial_seen_from_wire,
    seen_facts_from_ir,
)
from scanmon_gateway.config import MAX_IMAGE_PIXELS, MAX_UPLOAD_BYTES, REPO_ROOT, GatewaySettings
from scanmon_gateway.domain.compiler import (
    compile_creature_blueprint,
    compile_default_audio_timbre,
    compile_default_vfx_recipe,
    resolve_m1_playable_rig,
)
from scanmon_gateway.domain.models import AbilityDAG
from scanmon_gateway.domain.shell_worker import AsyncShellGenesisWorker
from scanmon_gateway.domain.species_growth import (
    ShellSynthesizerFn,
    known_kinds_for_prompt,
    route_and_compile_species,
)
from scanmon_gateway.domain.world_content import (
    EvolutionProposalRequest,
    build_species_evolutions,
    get_world_quests,
    propose_evolution_sidegrade,
)
from scanmon_gateway.providers.anthropic_claude import (
    SEED_READING_MODEL_ID,
    AnthropicClaudeVisionProvider,
    ir_from_reading,
    is_priced_model,
)
from scanmon_gateway.providers.opus_genesis import (
    OpusGenesisProvider,
    OpusGenesisSynthesizer,
    body_spec_payload,
    proposal_from_partial_reply,
    unique_species_id,
)
from scanmon_gateway.providers.base import (
    DecompressionBombError,
    ImagePrecheckError,
    PayloadTooLargeError,
    ProviderAuthError,
    ProviderMeta,
    ProviderSchemaError,
    ProviderTransientError,
    SpendLimitReachedError,
    VisionToIRProvider,
    run_image_precheck,
    scan_deadline,
    spend_sink,
    scale_band_from_cm,
)
from scanmon_gateway.providers.deterministic_fixture import DeterministicFixtureVisionProvider
from scanmon_gateway.storage.blob_store import ContentAddressedBlobStore
from scanmon_gateway.storage.repository import build_repositories
from scanmon_gateway.storage.s3_blob_store import (
    GLB_MAGIC,
    MAX_SHELL_GLB_BYTES,
    SHA256_HEX_RE,
    S3CompatibleBlobStore,
    S3Config,
)
from scanmon_gateway.storage.uuidv7 import generate_uuidv7

Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS


class _ScanSpeciesDesigner:
    """One scan's view of the species designer: the same call, with its moments reported.

    `on_mark(name, at_ms=None)` is told when the request was sent and, once the reply is whole,
    when its first byte, first text, name and body spec arrived. It returns the moment it
    recorded, in milliseconds since the photo was received.

    `on_species_preview` is told the new species' id and name as soon as the reply has streamed
    the name, long before the reply is whole. `existing_species_ids` gives the ids already
    taken, read at the moment the call starts, as the routing does.

    `on_body_spec` is given what the body build needs as soon as the reply has streamed the body
    spec, so the build can start while the rest of the reply is still being written.

    `on_paid` is given the cost of a design the moment it comes back, before anything decides
    whether the design is used.

    `on_restart` is told when a reply that had begun was given up and the request sent again.
    The name and the body spec are then shared afresh from the new reply.
    """

    def __init__(
        self,
        inner: OpusGenesisProvider,
        *,
        on_mark: Callable[..., int] | None = None,
        on_species_preview: Callable[[dict[str, Any] | None], None] | None = None,
        existing_species_ids: Callable[[], set[str]] | None = None,
        on_body_spec: Callable[[dict[str, Any]], None] | None = None,
        on_paid: Callable[[ProviderMeta], None] | None = None,
        on_restart: Callable[[], None] | None = None,
    ) -> None:
        self._inner = inner
        self._on_restart = on_restart
        # True while a name from the reply in progress is being shown as the new species.
        self.shared_name = False
        # Design attempts the model began to answer, whether or not a design came of them.
        self.paid_attempts = 0
        self._on_mark = on_mark if on_mark is not None else (lambda *_args, **_kwargs: 0)
        self._on_paid = on_paid
        self._on_species_preview = on_species_preview
        self._existing_species_ids = existing_species_ids
        self._on_body_spec = on_body_spec
        self.provider_name = inner.provider_name
        self.model_id = inner.model_id
        self.is_mock = inner.is_mock

    async def synthesize_species(self, **kwargs: Any) -> Any:
        wants_body = self._on_body_spec is not None
        if (
            (self._on_species_preview is not None or wants_body)
            and self._existing_species_ids is not None
            and getattr(self._inner, "supports_partial", False)
        ):
            kind = str(kwargs["object_archetype_key"])
            taken = self._existing_species_ids()
            # (species id, slug, name) from the name the reply streamed.
            named: tuple[str, str, str] | None = None
            body_started = False

            def _on_restart() -> None:
                nonlocal named, body_started
                named = None
                body_started = False
                self.shared_name = False
                if self._on_restart is not None:
                    self._on_restart()

            if getattr(self._inner, "supports_restart", False):
                kwargs["on_restart"] = _on_restart

            def _on_partial(fields: dict[str, Any]) -> None:
                nonlocal named, body_started
                if "display_name" not in fields:
                    return
                body_due = wants_body and not body_started and "shell_spec" in fields
                if named is not None and not body_due:
                    return
                proposal = proposal_from_partial_reply(fields, object_archetype_key=kind)
                if proposal is None:
                    return
                if named is None:
                    species_id, slug = unique_species_id(proposal.species_slug, taken)
                    named = (species_id, slug, proposal.display_name)
                    if self._on_species_preview is not None:
                        self.shared_name = True
                        self._on_species_preview(
                            {
                                "first_discovery": True,
                                "object_kind": kind,
                                "species_id": species_id,
                                "display_name": proposal.display_name,
                                "body_family": None,
                            }
                        )
                if body_due:
                    body_started = True
                    assert self._on_body_spec is not None
                    self._on_body_spec(
                        body_spec_payload(
                            proposal,
                            species_id=named[0],
                            species_slug=named[1],
                            display_name=named[2],
                            object_archetype_key=kind,
                            dominant_material=kwargs[
                                "ir"
                            ].inferred.material_family_dist.dominant_family(),
                        )
                    )

            kwargs["on_partial"] = _on_partial
        # Marked last, so the moments the designer reports count from the same instant.
        sent_ms = self._on_mark("design_sent")
        # Attempts that were cut or unusable report their cost while the call runs; they are
        # counted here on their way to the scan.
        scan_sink = spend_sink.get()

        def _attempt_paid(spent: ProviderMeta) -> None:
            self.paid_attempts += 1
            if scan_sink is not None:
                scan_sink(spent)

        sink_token = spend_sink.set(_attempt_paid)
        try:
            result = await self._inner.synthesize_species(**kwargs)
        finally:
            spend_sink.reset(sink_token)
        paid = getattr(result, "meta", None)
        if isinstance(paid, ProviderMeta) and not paid.is_mock:
            self.paid_attempts += 1
        if self._on_paid is not None and isinstance(paid, ProviderMeta):
            self._on_paid(paid)
        timing = getattr(result, "timing", None) or {}
        for mark, key in (
            ("design_first_byte", "first_byte_ms"),
            ("design_first_text", "first_text_ms"),
            ("design_name", "name_ms"),
            ("design_body_spec", "body_spec_ms"),
            ("design_done", "total_ms"),
        ):
            if key in timing:
                self._on_mark(mark, at_ms=sent_ms + int(timing[key]))
        self._on_mark("design_done")
        return result


class _PayloadLimitExceeded(Exception):
    """Internal control-flow signal raised by streaming upload cap guard."""


class MaxUploadBytesMiddleware:
    """Raw ASGI middleware enforcing upload byte caps BEFORE reading/buffering request body.

    Default routes enforce MAX_UPLOAD_BYTES (256 KB); `/v1/splats` enforces SPLAT_MAX_BYTES (1.5 MB).
    Rejects requests both via upfront Content-Length check AND incremental chunk accounting
    for chunked transfer encoding.
    """

    def __init__(
        self,
        app: ASGIApp,
        max_bytes: int = MAX_UPLOAD_BYTES,
        path_caps: dict[str, int] | None = None,
    ) -> None:
        self.app = app
        self.max_bytes = max_bytes
        self.path_caps = path_caps or {}

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        req_path = str(scope.get("path", ""))
        effective_max_bytes = self.path_caps.get(req_path, self.max_bytes)

        # 1. Upfront Content-Length header check BEFORE reading a single byte
        for raw_key, raw_val in scope.get("headers", ()):
            if raw_key.lower() == b"content-length":
                try:
                    declared = int(raw_val.decode("ascii").strip())
                except ValueError:
                    await self._send_json(
                        send,
                        400,
                        {"detail": "Invalid Content-Length header"},
                    )
                    return
                if declared > effective_max_bytes:
                    await self._send_json(
                        send,
                        413,
                        {
                            "detail": f"Upload exceeds hard cap of {effective_max_bytes} bytes (declared {declared})",
                            "max_upload_bytes": effective_max_bytes,
                        },
                    )
                    return
                break

        # 2. Incremental streaming check for chunked transfer encoding / missing Content-Length
        received_bytes = 0

        async def guarded_receive() -> Message:
            nonlocal received_bytes
            message = await receive()
            if message["type"] == "http.request":
                chunk = message.get("body", b"")
                received_bytes += len(chunk)
                if received_bytes > effective_max_bytes:
                    raise _PayloadLimitExceeded()
            return message

        response_started = False

        async def tracking_send(message: Message) -> None:
            nonlocal response_started
            if message["type"] == "http.response.start":
                response_started = True
            await send(message)

        try:
            await self.app(scope, guarded_receive, tracking_send)
        except _PayloadLimitExceeded:
            if not response_started:
                await self._send_json(
                    send,
                    413,
                    {
                        "detail": f"Streamed upload exceeded hard cap of {effective_max_bytes} bytes",
                        "max_upload_bytes": effective_max_bytes,
                    },
                )

    @staticmethod
    async def _send_json(send: Send, status_code: int, body: dict[str, Any]) -> None:
        raw = json.dumps(body).encode("utf-8")
        await send(
            {
                "type": "http.response.start",
                "status": status_code,
                "headers": [
                    (b"content-type", b"application/json"),
                    (b"content-length", str(len(raw)).encode("ascii")),
                ],
            }
        )
        await send({"type": "http.response.body", "body": raw, "more_body": False})


def _build_default_provider(settings: GatewaySettings) -> VisionToIRProvider:
    if settings.vision_provider == "anthropic":
        return AnthropicClaudeVisionProvider(
            api_key=settings.anthropic_api_key,
            model_id=settings.anthropic_model,
            effort=settings.vision_effort or None,
            thinking=(
                None
                if settings.vision_thinking in {"", "default", "adaptive"}
                else settings.vision_thinking
            ),
            cache_ttl_1h=settings.vision_cache_ttl == "1h",
        )
    return DeterministicFixtureVisionProvider()


def _build_default_blob_store(cfg: GatewaySettings) -> Any:
    if cfg.blob_backend == "s3":
        if not cfg.s3_bucket:
            raise ValueError("SCANMON_BLOB_BACKEND=s3 requires SCANMON_S3_BUCKET to be configured")
        return S3CompatibleBlobStore(
            config=S3Config(
                bucket=cfg.s3_bucket,
                prefix=cfg.s3_prefix,
                endpoint_url=cfg.s3_endpoint_url,
                region_name=cfg.s3_region,
            )
        )
    return ContentAddressedBlobStore(cfg.blob_dir)


def _build_default_repositories(cfg: GatewaySettings, blob_store: Any) -> tuple[Any, Any]:
    bundle = build_repositories(cfg, blob_store)
    return bundle.domain, bundle.growth


def create_app(
    *,
    settings: GatewaySettings | None = None,
    provider: VisionToIRProvider | None = None,
    repo: Any | None = None,
    growth_repo: Any | None = None,
    blob_store: Any | None = None,
    genesis_provider: OpusGenesisProvider | None = None,
    shell_synthesizer: ShellSynthesizerFn | None = None,
) -> FastAPI:
    """Create a fully wired, hardened Scanmon Gateway FastAPI instance."""
    cfg = settings or GatewaySettings.from_env()
    active_blob_store = blob_store if blob_store is not None else _build_default_blob_store(cfg)
    if repo is None or growth_repo is None:
        default_repo, default_growth_repo = _build_default_repositories(cfg, active_blob_store)
        repository = repo if repo is not None else default_repo
        growth_repository = growth_repo if growth_repo is not None else default_growth_repo
    else:
        repository = repo
        growth_repository = growth_repo
    vision_provider: VisionToIRProvider = provider or _build_default_provider(cfg)
    active_genesis_provider: OpusGenesisProvider | None = genesis_provider
    if (
        active_genesis_provider is None
        and cfg.genesis_enabled
        and not vision_provider.is_mock
        and cfg.anthropic_api_key
    ):
        active_genesis_provider = OpusGenesisSynthesizer(
            api_key=cfg.anthropic_api_key,
            model_id=cfg.genesis_model,
            effort=cfg.genesis_effort or None,
            speed=cfg.genesis_speed or None,
            thinking=cfg.genesis_thinking or None,
            cache_ttl_1h=cfg.genesis_cache_ttl == "1h",
            attempt_deadline_seconds=cfg.genesis_attempt_timeout_s,
            min_attempt_seconds=cfg.genesis_min_attempt_s,
        )

    # A model the price table does not hold is charged the dearest published price. Said once,
    # here, so a mistyped or brand-new model id is seen before it is paid for.
    for role, used in (("vision", vision_provider), ("species design", active_genesis_provider)):
        if used is not None and not used.is_mock and not is_priced_model(str(used.model_id)):
            logging.getLogger("uvicorn.error").warning(
                "the %s model %r has no known price: its calls are charged to the day's "
                "budget at the dearest published rate",
                role,
                used.model_id,
            )

    if cfg.seeding:
        logging.getLogger("uvicorn.error").warning(
            "seeding is on: a scan may carry a typed reading in place of the photo reading, "
            "which skips the photo's safety check. Start the server without SCANMON_SEEDING "
            "for an event."
        )

    # True whenever a real provider is set up, whatever URL its calls go to: a stand-in, a
    # proxy and the real API cannot be told apart from here, and a client that is told "not
    # billed" spends without asking.
    model_calls_billed = not vision_provider.is_mock or (
        active_genesis_provider is not None and not active_genesis_provider.is_mock
    )

    # Allowed root directories for content-addressed GET /v1/shells/{sha256}.glb resolution
    allowed_shell_roots: list[Path] = []
    for cand_root in (
        cfg.shells_dir,
        REPO_ROOT / "tools" / "creature-lab" / "outputs" / "shells",
        REPO_ROOT / "client" / "godot-app" / "assets" / "creatures" / "shells",
    ):
        resolved_root = cand_root.resolve()
        if resolved_root not in allowed_shell_roots:
            allowed_shell_roots.append(resolved_root)

    shell_path_index: dict[str, Path] = {}

    def register_shell_path(sha256_hex: str, file_path: Path) -> None:
        if not SHA256_HEX_RE.fullmatch(sha256_hex):
            return
        resolved = file_path.resolve()
        if any(resolved.is_relative_to(root) for root in allowed_shell_roots):
            shell_path_index[sha256_hex] = resolved

    def _index_existing_shells() -> None:
        for root in allowed_shell_roots:
            if not root.is_dir():
                continue
            for glb_file in sorted(root.glob("*.glb")):
                try:
                    raw = glb_file.read_bytes()
                    if len(raw) <= MAX_SHELL_GLB_BYTES and raw.startswith(GLB_MAGIC):
                        digest = hashlib.sha256(raw).hexdigest()
                        shell_path_index.setdefault(digest, glb_file.resolve())
                except OSError:
                    continue

    _index_existing_shells()

    # Enforce CSPRNG bearer auth whenever --allow-lan is enabled OR bound to any non-loopback host
    loopback_hosts = {"127.0.0.1", "localhost", "::1"}
    is_non_loopback = cfg.host not in loopback_hosts
    lan_exposed = cfg.allow_lan or is_non_loopback
    lan_token: str | None = None
    if lan_exposed:
        lan_token = cfg.lan_bearer_token or secrets.token_urlsafe(32)

    # Async reservation lock prevents concurrent TOCTOU bypass of daily scan cap & spend kill-switch
    quota_lock = asyncio.Lock()
    in_flight_player_scans: dict[str, int] = defaultdict(int)
    # Scans that paid for a species design and then failed, per player and UTC day. A failed
    # scan saves nothing, so nothing else would count it toward the player's scans of the day.
    # Kept in memory: a restart forgets it, the spend it stands for is on the ledger.
    paid_failed_scans: dict[tuple[str, str], int] = defaultdict(int)

    def _utc_day() -> str:
        return time.strftime("%Y-%m-%d", time.gmtime())
    in_flight_reserved_micro_usd = 0
    estimated_scan_reserve_micro_usd = 1_000  # Conservative $0.001 reserve per concurrent remote call
    # Scans the client polls for (x-scan-job: true). Tasks are held so they are not collected mid-run.
    scan_jobs = ScanJobStore(running_limit_s=cfg.scan_job_timeout_s + 30.0)
    scan_job_tasks: set[asyncio.Task[None]] = set()

    app = FastAPI(
        title="Scanmon AI Gateway",
        version=__version__,
        docs_url="/docs",
        redoc_url=None,
    )
    app.add_middleware(
        MaxUploadBytesMiddleware,
        max_bytes=MAX_UPLOAD_BYTES,
        path_caps={"/v1/splats": 1_572_864},
    )

    rooms_router = create_rooms_router(lan_token=lan_token)
    room_manager = getattr(rooms_router, "room_manager", None)

    shell_worker = AsyncShellGenesisWorker(
        growth_repo=growth_repository,
        shells_out_dir=cfg.shells_dir,
        room_manager=room_manager,
        shell_synthesizer=shell_synthesizer,
        blob_store=active_blob_store,
        on_shell_registered=register_shell_path,
    )

    # Expose state for CLI & test inspection
    app.state.settings = cfg
    app.state.repo = repository
    app.state.growth_repo = growth_repository
    app.state.blob_store = active_blob_store
    app.state.provider = vision_provider
    app.state.genesis_provider = active_genesis_provider
    app.state.lan_token = lan_token
    app.state.room_manager = room_manager
    app.state.shell_worker = shell_worker
    app.state.shell_path_index = shell_path_index
    app.state.register_shell_path = register_shell_path

    app.include_router(rooms_router)
    app.include_router(create_join_web_router(cfg))

    def verify_lan_auth(request: Request) -> None:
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

    @app.get("/health")
    @app.get("/v1/health")
    async def health() -> dict[str, Any]:
        today_micro = repository.get_daily_spend_micro_usd()
        budget_micro = cfg.daily_budget_micro_usd
        return {
            "status": "ok",
            "version": __version__,
            "provider": vision_provider.provider_name,
            "model_id": vision_provider.model_id,
            "is_mock": vision_provider.is_mock,
            "db_backend": cfg.db_backend,
            "blob_backend": cfg.blob_backend,
            "bind_mode": "lan_authenticated" if lan_exposed else "loopback_only",
            "lan_auth_required": lan_token is not None,
            "indexed_shells_count": len(shell_path_index),
            "daily_budget_usd": round(budget_micro / 1_000_000, 6),
            "today_spend_usd": round(today_micro / 1_000_000, 6),
            "kill_switch_tripped": (today_micro >= budget_micro) if budget_micro > 0 else True,
            # Whether an object of an unseen kind gets a species designed by a model call.
            "species_design": {
                "enabled": active_genesis_provider is not None,
                "model_id": getattr(active_genesis_provider, "model_id", None),
                "is_mock": bool(getattr(active_genesis_provider, "is_mock", True)),
                # effort, speed, thinking, cache_ttl: what the design request is sent with.
                "settings": getattr(active_genesis_provider, "request_settings", None),
                "early_body_build": cfg.early_body_build,
            },
            # True when a scan can reach the real Messages API, so a scan can cost money.
            "model_calls_billed": model_calls_billed,
            # True when a scan may carry a typed reading (species made from a list of kinds).
            "seeding": cfg.seeding,
        }

    def _resolve_verified_shell_bytes(sha256_hex: str) -> bytes | None:
        """Strictly resolve & SHA-256 verify a <=400 KB glTF 2.0 shell binary."""
        cand_path = shell_path_index.get(sha256_hex)
        if cand_path is None and hasattr(growth_repository, "get_synthesized_shell"):
            rec = growth_repository.get_synthesized_shell(sha256_hex)
            if rec is not None:
                rel = str(rec.file_relpath).lstrip("/")
                if ".." not in Path(rel).parts:
                    for base_dir in (REPO_ROOT, cfg.shells_dir, cfg.shells_dir.parent):
                        probe = (base_dir / rel).resolve()
                        if probe.is_file() and any(
                            probe.is_relative_to(root) for root in allowed_shell_roots
                        ):
                            cand_path = probe
                            shell_path_index[sha256_hex] = probe
                            break

        raw_bytes: bytes | None = None
        if cand_path is not None:
            resolved = cand_path.resolve()
            if not any(resolved.is_relative_to(root) for root in allowed_shell_roots):
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Resolved shell path outside permitted shells root",
                )
            if resolved.is_file():
                raw_bytes = resolved.read_bytes()
        elif isinstance(active_blob_store, S3CompatibleBlobStore):
            raw_bytes = active_blob_store.get_shell_glb(sha256_hex)

        if raw_bytes is None:
            return None
        if len(raw_bytes) > MAX_SHELL_GLB_BYTES:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail=f"Shell binary exceeds hard {MAX_SHELL_GLB_BYTES}-byte mobile cap",
            )
        if not raw_bytes.startswith(GLB_MAGIC):
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Shell binary failed glTF 2.0 magic header verification",
            )
        actual_sha = hashlib.sha256(raw_bytes).hexdigest()
        if not hmac.compare_digest(actual_sha, sha256_hex):
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Shell binary failed content-addressed SHA-256 integrity verification",
            )
        return raw_bytes

    def _serialize_species_catalog_entry(t: Any, *, include_full_dags: bool = True) -> dict[str, Any]:
        td = dict(t.template_dict)
        job_status = shell_worker.get_status(t.species_id)
        shell_assets = dict(td.get("shell_assets") or {})
        torso_sha = t.shell_torso_sha256 or shell_assets.get("torso_shell_sha256")
        crest_sha = t.shell_crest_sha256 or shell_assets.get("crest_shell_sha256")
        qa_passed = bool(shell_assets.get("qa_passed", t.is_canonical))

        if job_status is not None:
            maturation_status = job_status["status"]
        elif t.is_canonical or (torso_sha and crest_sha and qa_passed):
            maturation_status = "ready"
        elif shell_assets.get("torso_shell_id") and not torso_sha:
            maturation_status = "maturing"
        else:
            maturation_status = "ready"

        audio_timbre = td.get("audio_timbre")
        if audio_timbre is None:
            audio_timbre = compile_default_audio_timbre(
                species_id=t.species_id,
                dominant_material=t.dominant_material,
                axes=dict(t.centroid_axes),
                chassis_form=t.chassis_form,
            ).model_dump(mode="json")

        entry: dict[str, Any] = {
            "species_id": t.species_id,
            "display_name": td.get("display_name", t.species_id),
            "object_archetype_key": t.object_archetype_key,
            "dominant_material": t.dominant_material,
            "rig_archetype": t.rig_archetype,
            "chassis_form": t.chassis_form,
            "is_canonical": t.is_canonical,
            "parent_species_id": t.parent_species_id,
            "first_discoverer_player_id": t.first_discoverer_player_id,
            "discovered_utc": t.discovered_utc,
            "discovery_count": t.discovery_count,
            "maturation_status": maturation_status,
            "modular_parts": td.get("modular_parts", {}),
            "audio_timbre": audio_timbre,
            "shells": {
                "torso_shell_id": shell_assets.get("torso_shell_id"),
                "torso_shell_sha256": torso_sha,
                "torso_shell_url": f"/v1/shells/{torso_sha}.glb" if torso_sha else None,
                "crest_shell_id": shell_assets.get("crest_shell_id"),
                "crest_shell_sha256": crest_sha,
                "crest_shell_url": f"/v1/shells/{crest_sha}.glb" if crest_sha else None,
                "qa_passed": qa_passed,
            },
        }
        if include_full_dags:
            abilities_out: list[dict[str, Any]] = []
            for raw_ab in td.get("abilities_primary", []):
                if isinstance(raw_ab, dict):
                    ab_dict = dict(raw_ab)
                    if ab_dict.get("vfx_recipe") is None:
                        ab_obj = AbilityDAG.model_validate(ab_dict)
                        ab_dict["vfx_recipe"] = compile_default_vfx_recipe(ab_obj).model_dump(mode="json")
                    abilities_out.append(ab_dict)
            entry["abilities_primary"] = abilities_out
            raw_sg = td.get("core_2_sidegrade")
            if isinstance(raw_sg, dict):
                sg_dict = dict(raw_sg)
                if sg_dict.get("vfx_recipe") is None:
                    sg_obj = AbilityDAG.model_validate(sg_dict)
                    sg_dict["vfx_recipe"] = compile_default_vfx_recipe(sg_obj).model_dump(mode="json")
                entry["core_2_sidegrade"] = sg_dict
            entry["lore"] = td.get("lore")
            entry["counterplay_tips"] = td.get("counterplay_tips", [])
            entry["base_stats"] = td.get("base_stats")
            entry["passive_id"] = td.get("passive_id")
            entry["centroid_axes"] = dict(t.centroid_axes)
        return entry

    @app.get("/v1/shells/{shell_sha_glb}", dependencies=[Depends(verify_lan_auth)])
    async def get_shell_glb(shell_sha_glb: str, request: Request) -> Response:
        """Serve an immutable, SHA-256 verified <=400 KB glTF 2.0 shell asset."""
        if not shell_sha_glb.endswith(".glb"):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Shell path must end with .glb (expected /v1/shells/<64-hex-sha256>.glb)",
            )
        sha256_hex = shell_sha_glb[:-4]
        if not SHA256_HEX_RE.fullmatch(sha256_hex):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid SHA-256 shell digest (expected 64 lowercase hex characters)",
            )

        etag = f'"{sha256_hex}"'
        if request.headers.get("if-none-match", "").strip() == etag:
            if _resolve_verified_shell_bytes(sha256_hex) is not None:
                return Response(
                    status_code=status.HTTP_304_NOT_MODIFIED,
                    headers={
                        "ETag": etag,
                        "Cache-Control": "public, max-age=31536000, immutable",
                        "X-Content-Type-Options": "nosniff",
                    },
                )

        raw_bytes = _resolve_verified_shell_bytes(sha256_hex)
        if raw_bytes is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Shell binary not found for SHA-256 {sha256_hex}",
            )

        return Response(
            content=raw_bytes,
            media_type="model/gltf-binary",
            headers={
                "Cache-Control": "public, max-age=31536000, immutable",
                "ETag": etag,
                "X-Content-Type-Options": "nosniff",
                "X-Scanmon-Shell-Sha256": sha256_hex,
                "Content-Length": str(len(raw_bytes)),
            },
        )

    # ------------------------------------------------------------------
    # Content-Addressed 3D Gaussian Splat Portal Postcards
    #   POST /v1/splats              (<= 1.5 MB .scsplat, 0 raw EXIF photos!)
    #   GET  /v1/splats/{sha}.scsplat (SHA-256 verified, immutable cache!)
    # ------------------------------------------------------------------
    SPLAT_MAX_BYTES = 1_572_864  # 1.5 MB hard cap
    SPLAT_MAX_COUNT = 24_576     # Strictly aligned with Godot GaussianSplatRenderer.MAX_SPLATS
    SPLAT_MAGIC = b"SCSPLAT1"
    SPLAT_HEADER_BYTES = 36
    SPLAT_RECORD_BYTES = 18
    splat_store_dir = cfg.db_path.parent / "splats"
    splat_store_dir.mkdir(parents=True, exist_ok=True)
    app.state.splat_store_dir = splat_store_dir

    def _is_raw_image_or_exif(payload: bytes) -> bool:
        if len(payload) >= 2 and payload[:2] == b"\xff\xd8":  # JPEG / EXIF
            return True
        if len(payload) >= 8 and payload[:8] == b"\x89PNG\r\n\x1a\n":  # PNG
            return True
        if len(payload) >= 12 and payload[:4] == b"RIFF" and payload[8:12] == b"WEBP":  # WebP
            return True
        if len(payload) >= 12 and payload[4:8] == b"ftyp":  # HEIC / AVIF / MP4
            return True
        if b"Exif\x00\x00" in payload[:128]:
            return True
        return False

    def _validate_scsplat_payload(payload: bytes) -> int:
        if len(payload) == 0:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Empty .scsplat payload",
            )
        if len(payload) > SPLAT_MAX_BYTES:
            raise HTTPException(
                status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                detail=f"Splat payload exceeds {SPLAT_MAX_BYTES} byte (1.5 MB) mobile cap",
            )
        if _is_raw_image_or_exif(payload):
            raise HTTPException(
                status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
                detail="Raw camera photos and EXIF images are strictly forbidden; upload compressed SCSPLAT1 point clouds only",
            )
        if len(payload) < SPLAT_HEADER_BYTES or payload[:8] != SPLAT_MAGIC:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid .scsplat binary header (expected 8-byte SCSPLAT1 magic)",
            )
        splat_count, bx0, by0, bz0, bsx, bsy, bsz = struct.unpack("<Iffffff", payload[8:36])
        if splat_count <= 0 or splat_count > SPLAT_MAX_COUNT:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid splat_count {splat_count} in SCSPLAT1 header (max {SPLAT_MAX_COUNT})",
            )
        if not all(math.isfinite(v) for v in (bx0, by0, bz0, bsx, bsy, bsz)) or bsx <= 0.0 or bsy <= 0.0 or bsz <= 0.0:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid non-finite or non-positive bounding box in SCSPLAT1 header",
            )
        expected_len = SPLAT_HEADER_BYTES + splat_count * SPLAT_RECORD_BYTES
        if len(payload) != expected_len:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Malformed SCSPLAT1 payload length {len(payload)} != expected {expected_len}",
            )
        return int(splat_count)

    @app.post("/v1/splats", dependencies=[Depends(verify_lan_auth)])
    async def upload_splat_postcard(request: Request) -> dict[str, Any]:
        """Store a verified <=1.5 MB compressed SCSPLAT1 3D Gaussian Splat postcard (0 raw EXIF photos)."""
        raw_bytes = await request.body()
        splat_count = _validate_scsplat_payload(raw_bytes)
        sha256_hex = hashlib.sha256(raw_bytes).hexdigest()

        # Optional client-supplied integrity header check
        declared_sha = request.headers.get("x-scanmon-splat-sha256", "").strip().lower()
        if declared_sha and declared_sha != sha256_hex:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="X-Scanmon-Splat-Sha256 header mismatch against uploaded .scsplat bytes",
            )

        dst_path = splat_store_dir / f"{sha256_hex}.scsplat"
        if not dst_path.exists():
            tmp_path = splat_store_dir / f".{sha256_hex}.tmp"
            tmp_path.write_bytes(raw_bytes)
            tmp_path.replace(dst_path)

        return {
            "sha256": sha256_hex,
            "byte_size": len(raw_bytes),
            "splat_count": splat_count,
            "format": "SCSPLAT1",
            "url": f"/v1/splats/{sha256_hex}.scsplat",
        }

    @app.get("/v1/splats/{splat_sha_ext}", dependencies=[Depends(verify_lan_auth)])
    async def get_splat_postcard(splat_sha_ext: str, request: Request) -> Response:
        """Serve an immutable, SHA-256 verified <=1.5 MB .scsplat 3D Gaussian Splat postcard."""
        if not splat_sha_ext.endswith(".scsplat"):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Splat path must end with .scsplat (expected /v1/splats/<64-hex-sha256>.scsplat)",
            )
        sha256_hex = splat_sha_ext[:-8]
        if not SHA256_HEX_RE.fullmatch(sha256_hex):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid SHA-256 splat digest (expected 64 lowercase hex characters)",
            )
        src_path = splat_store_dir / f"{sha256_hex}.scsplat"
        if not src_path.is_file():
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Splat binary not found for SHA-256 {sha256_hex}",
            )
        raw_bytes = src_path.read_bytes()
        if hashlib.sha256(raw_bytes).hexdigest() != sha256_hex:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Stored .scsplat integrity verification failed",
            )
        etag = f'"{sha256_hex}"'
        if request.headers.get("if-none-match", "").strip() == etag:
            return Response(
                status_code=status.HTTP_304_NOT_MODIFIED,
                headers={
                    "ETag": etag,
                    "Cache-Control": "public, max-age=31536000, immutable",
                    "X-Content-Type-Options": "nosniff",
                },
            )
        return Response(
            content=raw_bytes,
            media_type="application/octet-stream",
            headers={
                "Cache-Control": "public, max-age=31536000, immutable",
                "ETag": etag,
                "X-Content-Type-Options": "nosniff",
                "X-Scanmon-Splat-Sha256": sha256_hex,
                "Content-Length": str(len(raw_bytes)),
            },
        )

    @app.get("/v1/species", dependencies=[Depends(verify_lan_auth)])
    async def list_species_catalog() -> dict[str, Any]:
        templates = growth_repository.list_all_species_templates()
        items = [_serialize_species_catalog_entry(t, include_full_dags=True) for t in templates]
        return {
            "schema_version": "scanmon.species_catalog.v1",
            "species_count": len(items),
            "species": items,
        }

    @app.get("/v1/species/{species_id}", dependencies=[Depends(verify_lan_auth)])
    async def get_species_detail(species_id: str) -> dict[str, Any]:
        if not re.fullmatch(r"species_[a-z0-9_]{2,64}", species_id):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid species_id format: {species_id!r}",
            )
        rec = growth_repository.get_species_template(species_id)
        if rec is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Species not found: {species_id}",
            )
        return {
            "schema_version": "scanmon.species_detail.v1",
            **_serialize_species_catalog_entry(rec, include_full_dags=True),
        }

    @app.get("/v1/world/quests", dependencies=[Depends(verify_lan_auth)])
    async def list_world_quests(city_id: str | None = None) -> dict[str, Any]:
        return get_world_quests(city_id=city_id).model_dump(mode="json")

    @app.get("/v1/species/{species_id}/evolutions", dependencies=[Depends(verify_lan_auth)])
    async def get_species_evolutions_endpoint(species_id: str) -> dict[str, Any]:
        if not re.fullmatch(r"species_[a-z0-9_]{2,64}", species_id):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid species_id format: {species_id!r}",
            )
        rec = growth_repository.get_species_template(species_id)
        if rec is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Species not found: {species_id}",
            )
        return build_species_evolutions(rec).model_dump(mode="json")

    @app.post("/v1/species/{species_id}/evolutions/propose", dependencies=[Depends(verify_lan_auth)])
    async def propose_species_evolution_endpoint(
        species_id: str,
        proposal: EvolutionProposalRequest,
    ) -> dict[str, Any]:
        if not re.fullmatch(r"species_[a-z0-9_]{2,64}", species_id):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid species_id format: {species_id!r}",
            )
        rec = growth_repository.get_species_template(species_id)
        if rec is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Species not found: {species_id}",
            )
        try:
            res = propose_evolution_sidegrade(template_record=rec, proposal=proposal)
        except ValueError as exc:
            raise HTTPException(
                status_code=422,
                detail=str(exc),
            ) from exc
        return res.model_dump(mode="json")

    @app.get("/dev/metrics/costs", dependencies=[Depends(verify_lan_auth)])
    async def dev_cost_metrics() -> dict[str, Any]:
        return repository.get_cost_metrics(
            daily_budget_micro_usd=cfg.daily_budget_micro_usd
        )

    @app.get("/v1/species/{species_id}/enrichment", dependencies=[Depends(verify_lan_auth)])
    async def get_species_enrichment(species_id: str) -> dict[str, Any]:
        enrichment = repository.get_species_enrichment(species_id)
        if enrichment is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Species enrichment not found: {species_id}",
            )
        return enrichment.model_dump(mode="json")

    @app.get("/v1/discovery/index", dependencies=[Depends(verify_lan_auth)])
    async def get_global_discovery_index() -> dict[str, Any]:
        templates = growth_repository.list_all_species_templates()
        gdi_rows = growth_repository.list_global_discovery_index()
        return {
            "schema_version": "scanmon.global_discovery_index.v1",
            "species_count": len(templates),
            "index_entries_count": len(gdi_rows),
            "species": [
                {
                    "species_id": t.species_id,
                    "display_name": t.template_dict.get("display_name", t.species_id),
                    "object_archetype_key": t.object_archetype_key,
                    "dominant_material": t.dominant_material,
                    "rig_archetype": t.rig_archetype,
                    "chassis_form": t.chassis_form,
                    "is_canonical": t.is_canonical,
                    "parent_species_id": t.parent_species_id,
                    "first_discoverer_player_id": t.first_discoverer_player_id,
                    "discovered_utc": t.discovered_utc,
                    "discovery_count": t.discovery_count,
                    "shell_torso_sha256": t.shell_torso_sha256,
                    "shell_crest_sha256": t.shell_crest_sha256,
                }
                for t in templates
            ],
        }

    @app.get("/v1/creatures/{specimen_id}", dependencies=[Depends(verify_lan_auth)])
    async def get_creature(specimen_id: str) -> dict[str, Any]:
        bp = repository.get_specimen_blueprint(specimen_id)
        if bp is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Specimen not found: {specimen_id}",
            )
        payload: dict[str, Any] = {
            "specimen_id": bp.specimen_id,
            "m1_playable_rig": resolve_m1_playable_rig(bp.taxonomy.rig_archetype),
            "blueprint": bp.model_dump(mode="json"),
        }
        enrichment = repository.get_species_enrichment(bp.species_id)
        if enrichment is not None:
            payload["enrichment"] = enrichment.model_dump(mode="json")
        return payload

    async def _execute_scan(
        *,
        precheck: ImagePrecheckResult,
        player_id: str,
        scale_cm_hint: float | None,
        sensor_depth_available: bool,
        origin_h3_cell: str | None,
        m1_rig_compat: bool,
        raw_async_hdr: str | None,
        target_room_code: str | None,
        on_stage: Callable[[str], None] | None = None,
        on_seen: Callable[[dict[str, Any]], None] | None = None,
        on_partial_seen: Callable[[dict[str, Any]], None] | None = None,
        on_mark: Callable[..., int] | None = None,
        on_species_preview: Callable[[dict[str, Any] | None], None] | None = None,
        on_species_body: Callable[[dict[str, Any]], None] | None = None,
        on_stream_restart: Callable[[str], None] | None = None,
        seed_reading: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        """Run one scan from a checked image to the reply. Raises HTTPException on every refusal.

        `seed_reading` is a typed reading of the object, used in place of the photo reading
        (seeding from a list of kinds). Its picture is a drawing, so it is never matched
        against photos seen before; everything after the reading is the path every scan takes.

        `on_mark(name, at_ms=None)` hears the moments inside the slow steps of a first discovery.
        `on_species_preview` hears what is final about the species before the creature is ready;
        None withdraws what was said.
        `on_species_body` hears a new species' own body once it is built and saved, which is
        after this call has returned.
        """
        nonlocal in_flight_reserved_micro_usd
        # When this scan will be stopped. Model calls read it before each attempt. Set for the
        # task the scan runs in (the job's own, or the request's), which ends with the scan.
        scan_deadline.set(time.monotonic() + cfg.scan_job_timeout_s)

        def _stage(stage_id: str) -> None:
            if on_stage is not None:
                on_stage(stage_id)

        scan_id = f"scn_{generate_uuidv7()}"
        scale_band = scale_band_from_cm(scale_cm_hint)
        repository.ensure_player(player_id)

        # P1-A: Enforce H3 opt-in privacy flag BEFORE both RE_ENCOUNTER and NOVEL_HATCH persistence!
        if origin_h3_cell is not None and not repository.is_player_h3_opt_in(player_id):
            origin_h3_cell = None

        # 2. 24h per-player RE_ENCOUNTER deduplication ($0, preserves novel daily cap)
        re_hit = repository.find_recent_player_re_encounter(
            player_id=player_id,
            pdq_hash_hex=precheck.pdq_hash_hex,
            aspect_bucket=precheck.aspect_bucket,
            dominant_lab_bucket=precheck.dominant_lab_bucket,
            scale_band=scale_band,
        )
        if re_hit is not None and seed_reading is None:
            _stage("recognised")
            updated = repository.record_re_encounter(
                scan_id=scan_id,
                player_id=player_id,
                specimen_id=re_hit.specimen_id,
                pdq_hash_hex=precheck.pdq_hash_hex,
                aspect_bucket=precheck.aspect_bucket,
                dominant_lab_bucket=precheck.dominant_lab_bucket,
                scale_band=scale_band,
                origin_h3_cell=origin_h3_cell,
            )
            re_payload: dict[str, Any] = {
                "scan_id": scan_id,
                "encounter_mode": "RE_ENCOUNTER",
                "cache_hit": True,
                "encounter_count": updated.encounter_count,
                "m1_playable_rig": resolve_m1_playable_rig(
                    updated.blueprint.taxonomy.rig_archetype
                ),
                "provider_meta": {
                    "provider_name": "cache_re_encounter",
                    "model_id": "none",
                    "is_mock": False,
                    "cost_micro_usd": 0,
                    "latency_ms": 0,
                },
                "blueprint": updated.blueprint.model_dump(mode="json"),
            }
            re_enrichment = repository.get_species_enrichment(updated.blueprint.species_id)
            if re_enrichment is not None:
                re_payload["enrichment"] = re_enrichment.model_dump(mode="json")
            return re_payload

        # 3. Collision-safe IR Cache Lookup & atomic in-flight quota/spend reservation
        cached = repository.find_cached_ir(
            pdq_hash_hex=precheck.pdq_hash_hex,
            aspect_bucket=precheck.aspect_bucket,
            dominant_lab_bucket=precheck.dominant_lab_bucket,
            scale_band=scale_band,
        )
        if seed_reading is not None:
            cached = None
        cache_hit = False
        known_kind: str | None = None
        reserved_player_slot = False
        reserved_spend_micro = 0

        async with quota_lock:
            novel_today = (
                repository.count_player_novel_scans_today(player_id)
                + in_flight_player_scans[player_id]
                + paid_failed_scans.get((player_id, _utc_day()), 0)
            )
            if novel_today >= cfg.daily_novel_scan_cap:
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail=(
                        f"Daily novel scan cap reached ({novel_today}/{cfg.daily_novel_scan_cap}). "
                        "Re-scanning previously discovered objects within 24h remains free in RE_ENCOUNTER mode."
                    ),
                )
            if cached is None:
                today_spend_micro = (
                    repository.get_daily_spend_micro_usd() + in_flight_reserved_micro_usd
                )
                budget_micro = cfg.daily_budget_micro_usd
                if budget_micro <= 0 or today_spend_micro >= budget_micro:
                    raise HTTPException(
                        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                        detail=(
                            f"Daily spend kill-switch tripped: today_spend_usd="
                            f"{today_spend_micro / 1_000_000:.6f} >= daily_budget_usd="
                            f"{budget_micro / 1_000_000:.6f}"
                        ),
                    )
                reserved_spend_micro = (
                    0 if vision_provider.is_mock else estimated_scan_reserve_micro_usd
                )
                in_flight_reserved_micro_usd += reserved_spend_micro
            in_flight_player_scans[player_id] += 1
            reserved_player_slot = True

        # Model calls this scan has paid for that no saved row carries yet. Whatever is still
        # here when the scan ends, however it ends, goes on the ledger.
        unsaved_spend: list[ProviderMeta] = []

        def _record_spend(spent: ProviderMeta) -> None:
            repository.record_cost_entry(meta=spent, scan_id=None)

        def _spend_saved(spent: ProviderMeta | None) -> None:
            if spent is not None and spent in unsaved_spend:
                unsaved_spend.remove(spent)

        # Attempts that were cut and replies that could not be used are charged as they happen.
        sink_token = spend_sink.set(_record_spend)
        scan_saved = False
        scan_designer: _ScanSpeciesDesigner | None = None
        try:
            _stage("looking")
            if cached is not None:
                cache_hit = True
                # A photo read before is the kind of object it turned out to be then, whatever
                # the label says, so it never starts a second species for the same thing.
                species_of_scan = getattr(repository, "species_id_for_scan", None)
                earlier_species = (
                    species_of_scan(cached.source_scan_id) if species_of_scan is not None else None
                )
                if earlier_species and growth_repository is not None:
                    earlier_tpl = growth_repository.get_species_template(earlier_species)
                    if earlier_tpl is not None:
                        known_kind = earlier_tpl.object_archetype_key
                # Clone cached IR with fresh scan_id and current PDQ hash -> $0 inference, unique specimen identity!
                ir = cached.ir.model_copy(
                    update={
                        "scan_id": scan_id,
                        "integrity_attestation": cached.ir.integrity_attestation.model_copy(
                            update={
                                "pdq_hash_hex": precheck.pdq_hash_hex,
                                "origin_h3_cell": origin_h3_cell,
                            }
                        ),
                    }
                )
                meta = ProviderMeta(
                    provider_name="ir_cache",
                    model_id=cached.ir.pipeline_versions.vision_extractor,
                    is_mock=vision_provider.is_mock,
                    input_tokens=0,
                    output_tokens=0,
                    cache_read_tokens=0,
                    cache_creation_tokens=0,
                    cost_micro_usd=0,
                    latency_ms=0,
                    request_id=f"cache_from_{cached.source_scan_id}",
                )
            elif seed_reading is not None:
                try:
                    ir = ir_from_reading(
                        seed_reading,
                        scan_id=scan_id,
                        precheck=precheck,
                        scale_cm_hint=scale_cm_hint,
                    )
                except (ValueError, TypeError) as exc:
                    raise HTTPException(
                        status_code=422, detail=f"Invalid seed reading: {exc}"
                    ) from exc
                meta = ProviderMeta(
                    provider_name="seed_reading",
                    model_id=SEED_READING_MODEL_ID,
                    is_mock=vision_provider.is_mock,
                    input_tokens=0,
                    output_tokens=0,
                    cache_read_tokens=0,
                    cache_creation_tokens=0,
                    cost_micro_usd=0,
                    latency_ms=0,
                )
            else:
                extra_kwargs: dict[str, Any] = {}
                index_records: list[Any] = []
                if getattr(vision_provider, "supports_known_kinds", False):
                    index_records = growth_repository.list_global_discovery_index()
                    extra_kwargs["known_kinds"] = known_kinds_for_prompt(index_records)
                if (on_partial_seen is not None or on_species_preview is not None) and getattr(
                    vision_provider, "supports_partial", False
                ):
                    shown_kinds = {key for key, _words in extra_kwargs.get("known_kinds", [])}
                    species_by_kind = {
                        (rec.object_archetype_key, rec.dominant_material): rec.species_id
                        for rec in index_records
                    }
                    species_cache: dict[tuple[str, str], dict[str, Any] | None] = {}
                    preview_said = False
                    preview_named = False
                    preview_skipped = False

                    def _species_of_kind(kind: str, material: str) -> dict[str, Any] | None:
                        # The species an exact kind and material match will compile from. Read
                        # once per scan: one row by primary key.
                        if (kind, material) not in species_cache:
                            found: dict[str, Any] | None = None
                            species_id = species_by_kind.get((kind, material))
                            row = (
                                growth_repository.get_species_template(species_id)
                                if species_id is not None
                                else None
                            )
                            if row is not None:
                                found = {
                                    "species_id": row.species_id,
                                    "display_name": row.template_dict.get("display_name"),
                                    "body_family": resolve_m1_playable_rig(row.rig_archetype),
                                }
                            species_cache[(kind, material)] = found
                        return species_cache[(kind, material)]

                    def _on_partial(fields: dict[str, Any]) -> None:
                        nonlocal preview_said, preview_named, preview_skipped
                        if on_partial_seen is not None:
                            early = partial_seen_from_wire(fields, precheck)
                            if early is not None:
                                on_partial_seen(early)
                        if (
                            on_species_preview is not None
                            and shown_kinds
                            and not preview_named
                            and not preview_skipped
                        ):
                            try:
                                preview = known_species_preview(
                                    fields,
                                    known_kinds=shown_kinds,
                                    species_of_kind=_species_of_kind,
                                )
                            except Exception:  # noqa: BLE001 - the preview is a nicety
                                # A lookup failed in the middle of the read. The scan goes on
                                # without naming the species early; the result still does.
                                preview_skipped = True
                                logging.getLogger("scanmon_gateway.scan_jobs").warning(
                                    "scan %s: the species preview was skipped after a lookup "
                                    "failed",
                                    scan_id,
                                    exc_info=True,
                                )
                                return
                            if preview is not None:
                                preview_said = True
                                preview_named = preview["species_id"] is not None
                                on_species_preview(preview)
                            elif preview_said and "known_kind" in fields:
                                # The reply was started again and no longer picks that kind.
                                on_species_preview(None)

                    def _on_vision_restart() -> None:
                        # The read was started again: what the broken one shared is taken back
                        # and the new one is shared from its first field on.
                        nonlocal preview_said, preview_named, preview_skipped
                        preview_said = False
                        preview_named = False
                        preview_skipped = False
                        if on_stream_restart is not None:
                            on_stream_restart("vision")

                    extra_kwargs["on_partial"] = _on_partial
                    if getattr(vision_provider, "supports_restart", False):
                        extra_kwargs["on_restart"] = _on_vision_restart
                try:
                    vision_result = await vision_provider.extract_ir(
                        precheck.exif_stripped_bytes,
                        scan_id,
                        precheck,
                        scale_cm_hint=scale_cm_hint,
                        sensor_depth_available=sensor_depth_available,
                        origin_h3_cell=origin_h3_cell,
                        **extra_kwargs,
                    )
                except SpendLimitReachedError as exc:
                    raise HTTPException(status_code=503, detail=str(exc)) from exc
                except ProviderAuthError as exc:
                    raise HTTPException(status_code=502, detail=str(exc)) from exc
                except ProviderTransientError as exc:
                    raise HTTPException(status_code=503, detail=str(exc)) from exc
                except ProviderSchemaError as exc:
                    raise HTTPException(status_code=502, detail=str(exc)) from exc

                ir = vision_result.ir
                meta = vision_result.meta
                if meta.cost_micro_usd > 0:
                    unsaved_spend.append(meta)
                known_kind = getattr(vision_result, "known_kind", None)

            # 6. Inline Safety & IP Verdict Gate (zero image bytes ever persisted)
            if (
                ir.integrity_attestation.safety_verdict != "safe"
                or ir.integrity_attestation.ip_risk_level == "protected_character"
            ):
                repository.save_rejected_scan(
                    player_id=player_id,
                    ir=ir,
                    aspect_bucket=precheck.aspect_bucket,
                    dominant_lab_bucket=precheck.dominant_lab_bucket,
                    scale_band=scale_band,
                    meta=meta,
                )
                _spend_saved(meta)
                raise HTTPException(
                    status_code=422,
                    detail={
                        "error": "scan_rejected_policy",
                        "safety_verdict": ir.integrity_attestation.safety_verdict,
                        "ip_risk_level": ir.integrity_attestation.ip_risk_level,
                    },
                )

            # The facts read off the photo are shared only once the scan has passed the gate above.
            seen = seen_facts_from_ir(ir)
            if on_seen is not None:
                on_seen(seen)

            # 7. Compounding Species Dual-Space 3-Branch Routing & Deterministic Compilation (UUIDv7)
            specimen_id = f"spc_{generate_uuidv7()}"
            growth_branch = "CORE_SPECIES_MATCH"
            pioneer_player_id = "system_canonical"
            discovery_count = 1
            genesis_meta_out: ProviderMeta | None = None
            shell_maturation_status = "ready"
            use_async_shell = (
                cfg.async_shell_synthesis
                if raw_async_hdr is None
                else raw_async_hdr.strip().lower() not in {"0", "false", "no"}
            )

            # P1-B: Gate Branch 3 Opus 5.5 Genesis strictly by remaining daily spend budget!
            effective_genesis_provider = active_genesis_provider
            if effective_genesis_provider is not None:
                async with quota_lock:
                    cur_spend_micro = (
                        repository.get_daily_spend_micro_usd()
                        + in_flight_reserved_micro_usd
                        + meta.cost_micro_usd
                    )
                    if cfg.daily_budget_micro_usd <= 0 or cur_spend_micro >= cfg.daily_budget_micro_usd:
                        effective_genesis_provider = None
            # Bodies started before their species was saved. One the routing does not claim
            # (the design failed, or gave another answer) is forgotten when the routing ends.
            early_body_ids: list[str] = []

            def _start_body_early(body_spec: dict[str, Any]) -> None:
                if shell_worker.start_early(shell_spec_payload=body_spec, on_event=on_mark):
                    early_body_ids.append(str(body_spec["species_id"]))

            if effective_genesis_provider is not None:
                effective_genesis_provider = _ScanSpeciesDesigner(
                    effective_genesis_provider,
                    on_mark=on_mark,
                    on_paid=unsaved_spend.append,
                    on_species_preview=on_species_preview,
                    on_restart=(
                        (lambda: on_stream_restart("design"))
                        if on_stream_restart is not None
                        else None
                    ),
                    existing_species_ids=lambda: {
                        r.species_id for r in growth_repository.list_all_species_templates()
                    },
                    on_body_spec=(
                        _start_body_early if use_async_shell and cfg.early_body_build else None
                    ),
                )
                scan_designer = effective_genesis_provider

            try:
                _stage("matching")
                growth_res = await route_and_compile_species(
                    ir=ir,
                    player_id=player_id,
                    repo=growth_repository,
                    genesis_provider=effective_genesis_provider,
                    shell_synthesizer=shell_synthesizer,
                    shells_out_dir=cfg.shells_dir,
                    specimen_id=specimen_id,
                    m1_rig_compat=m1_rig_compat,
                    defer_shell_synthesis=use_async_shell,
                    on_stage=_stage,
                    known_kind=known_kind,
                )
                compiled_bp = growth_res.blueprint
                compiled_m1_rig = growth_res.m1_playable_rig
                growth_branch = growth_res.branch
                pioneer_player_id = growth_res.pioneer_player_id
                discovery_count = growth_res.discovery_count
                genesis_meta_out = growth_res.genesis_meta
                shell_maturation_status = growth_res.shell_maturation_status
                if growth_res.shell_output is not None:
                    register_shell_path(
                        growth_res.shell_output.torso.shell_sha256,
                        growth_res.shell_output.torso.file_path,
                    )
                    register_shell_path(
                        growth_res.shell_output.crest.shell_sha256,
                        growth_res.shell_output.crest.file_path,
                    )
                if growth_res.pending_shell_spec is not None:
                    shell_worker.enqueue(
                        shell_spec_payload=growth_res.pending_shell_spec,
                        room_code=target_room_code,
                        on_event=on_mark,
                        on_ready=on_species_body,
                    )
            except ValueError:
                # Offline fixture mode or budget-capped genesis gracefully falls back
                if (
                    on_species_preview is not None
                    and isinstance(effective_genesis_provider, _ScanSpeciesDesigner)
                    and effective_genesis_provider.shared_name
                ):
                    # The name was shared while the design was still being written, and the
                    # finished design was rejected: the creature will be another, so the name
                    # is taken back now and not only when the result lands.
                    on_species_preview(None)
                _stage("building_body")
                compiled = compile_creature_blueprint(
                    ir,
                    specimen_id=specimen_id,
                    m1_rig_compat=m1_rig_compat,
                )
                compiled_bp = compiled.blueprint
                compiled_m1_rig = compiled.m1_playable_rig
            finally:
                for early_id in early_body_ids:
                    shell_worker.drop_early(early_id)

            # 8. Local-First Persistence (SQLite WAL STRICT + SHA-256 JSON Blob Store)
            _stage("saving")
            repository.save_novel_scan_and_specimen(
                player_id=player_id,
                ir=ir,
                blueprint=compiled_bp,
                aspect_bucket=precheck.aspect_bucket,
                dominant_lab_bucket=precheck.dominant_lab_bucket,
                scale_band=scale_band,
                cache_hit=cache_hit,
                meta=meta,
            )
            _spend_saved(meta)
            scan_saved = True
            # P1-B: Meter any Branch 3 Opus 5.5 Genesis call in cost_ledger so kill-switch tracks true spend!
            if genesis_meta_out is not None:
                repository.record_cost_entry(meta=genesis_meta_out, scan_id=scan_id)
                _spend_saved(genesis_meta_out)
        finally:
            spend_sink.reset(sink_token)
            if not scan_saved and scan_designer is not None and scan_designer.paid_attempts:
                # Paid for a design and saved no creature: it still was one of the player's
                # new scans of the day.
                today = _utc_day()
                for stale in [key for key in paid_failed_scans if key[1] != today]:
                    del paid_failed_scans[stale]
                paid_failed_scans[(player_id, today)] += 1
            for spent in unsaved_spend:
                try:
                    _record_spend(spent)
                except Exception:  # noqa: BLE001 - the scan's own outcome matters more
                    logging.getLogger("scanmon_gateway.scan_jobs").exception(
                        "model spend of scan %s could not be recorded", scan_id
                    )
            async with quota_lock:
                if reserved_player_slot:
                    in_flight_player_scans[player_id] = max(
                        0, in_flight_player_scans[player_id] - 1
                    )
                if reserved_spend_micro > 0:
                    in_flight_reserved_micro_usd = max(
                        0, in_flight_reserved_micro_usd - reserved_spend_micro
                    )

        response_payload: dict[str, Any] = {
            "scan_id": scan_id,
            "encounter_mode": "NOVEL_HATCH",
            "growth_branch": growth_branch,
            "first_discovery": growth_branch == "FIRST_DISCOVERY_GENESIS",
            "shell_maturation_status": shell_maturation_status,
            "pioneer_player_id": pioneer_player_id,
            "discovery_count": discovery_count,
            "cache_hit": cache_hit,
            "encounter_count": 1,
            "m1_playable_rig": compiled_m1_rig,
            "provider_meta": asdict(meta),
            "genesis_meta": asdict(genesis_meta_out) if genesis_meta_out is not None else None,
            "blueprint": compiled_bp.model_dump(mode="json"),
            "seen": seen,
        }
        cached_enrichment = repository.get_species_enrichment(compiled_bp.species_id)
        if cached_enrichment is not None:
            response_payload["enrichment"] = cached_enrichment.model_dump(mode="json")

        return response_payload

    async def _run_scan_job(job: ScanJob, scan_kwargs: dict[str, Any]) -> None:
        """Run a polled scan to its end. Every outcome lands in the job, never in a lost task."""
        try:
            # The limit stops the scan where it stands; its `finally` blocks give the player's
            # place and the reserved spend back.
            result = await asyncio.wait_for(
                _execute_scan(
                    **scan_kwargs,
                    on_stage=job.enter_stage,
                    on_seen=job.set_seen,
                    on_partial_seen=job.set_partial_seen,
                    on_mark=job.mark,
                    on_species_preview=job.set_species_preview,
                    on_species_body=job.set_species_body,
                    on_stream_restart=job.restart_stream,
                ),
                timeout=cfg.scan_job_timeout_s,
            )
        except TimeoutError:
            logging.getLogger("scanmon_gateway.scan_jobs").warning(
                "scan job %s stopped after %.0f s", job.job_id, cfg.scan_job_timeout_s
            )
            job.fail(504, SCAN_TOO_LONG_DETAIL)
        except HTTPException as exc:
            job.fail(exc.status_code, exc.detail)
        except Exception:  # noqa: BLE001 - the client must be told, whatever went wrong
            logging.getLogger("scanmon_gateway.scan_jobs").exception(
                "scan job %s failed", job.job_id
            )
            job.fail(500, "The server hit an unexpected error while making this creature.")
        else:
            job.finish(result)

    @app.post("/v1/scans", dependencies=[Depends(verify_lan_auth)])
    async def create_scan(request: Request) -> JSONResponse:
        content_type = request.headers.get("content-type", "").lower()

        player_id = request.headers.get("x-player-id", "player_local_dev").strip() or "player_local_dev"
        scale_cm_hint: float | None = None
        sensor_depth_available = (
            request.headers.get("x-sensor-depth-available", "false").strip().lower()
            in {"1", "true", "yes"}
        )
        # Default NULL per privacy contract
        origin_h3_cell: str | None = request.headers.get("x-origin-h3-cell") or None
        m1_rig_compat = (
            request.headers.get("x-m1-rig-compat", "false").strip().lower()
            in {"1", "true", "yes"}
        )

        raw_scale_hdr = request.headers.get("x-scale-cm-hint")
        if raw_scale_hdr:
            try:
                scale_cm_hint = float(raw_scale_hdr)
            except ValueError as exc:
                raise HTTPException(status_code=422, detail="Invalid x-scale-cm-hint") from exc

        seed_reading: dict[str, Any] | None = None
        if content_type.startswith("multipart/form-data"):
            form = await request.form()
            raw_reading = form.get("seed_reading")
            if raw_reading is not None:
                if not cfg.seeding:
                    raise HTTPException(
                        status_code=status.HTTP_403_FORBIDDEN,
                        detail=(
                            "This server takes no seed readings. Start it with "
                            "SCANMON_SEEDING=on to make species from a list of kinds."
                        ),
                    )
                try:
                    seed_reading = json.loads(str(raw_reading))
                except ValueError as exc:
                    raise HTTPException(
                        status_code=422, detail="Invalid seed reading: not JSON"
                    ) from exc
            upload = form.get("file")
            if upload is None or not hasattr(upload, "read"):
                raise HTTPException(status_code=422, detail="Multipart upload requires 'file' field")
            try:
                image_bytes = await upload.read()
            finally:
                if hasattr(upload, "close"):
                    await upload.close()
            if form.get("player_id"):
                player_id = str(form.get("player_id")).strip()
            if form.get("scale_cm_hint"):
                try:
                    scale_cm_hint = float(str(form.get("scale_cm_hint")))
                except ValueError as exc:
                    raise HTTPException(status_code=422, detail="Invalid scale_cm_hint") from exc
            if form.get("sensor_depth_available") is not None:
                sensor_depth_available = str(form.get("sensor_depth_available")).strip().lower() in {
                    "1",
                    "true",
                    "yes",
                }
            if form.get("origin_h3_cell"):
                origin_h3_cell = str(form.get("origin_h3_cell")).strip()
            if form.get("m1_rig_compat") is not None:
                m1_rig_compat = str(form.get("m1_rig_compat")).strip().lower() in {"1", "true", "yes"}
        else:
            image_bytes = await request.body()

        # 1. Image precheck (size cap, decompression bomb guard, 784x784 check, EXIF strip, PDQ+CIELAB)
        try:
            precheck = run_image_precheck(
                image_bytes,
                require_exact_784=cfg.require_exact_784,
            )
        except PayloadTooLargeError as exc:
            raise HTTPException(status_code=413, detail=str(exc)) from exc
        except DecompressionBombError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        except ImagePrecheckError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc

        scan_kwargs: dict[str, Any] = {
            "precheck": precheck,
            "player_id": player_id,
            "scale_cm_hint": scale_cm_hint,
            "sensor_depth_available": sensor_depth_available,
            "origin_h3_cell": origin_h3_cell,
            "m1_rig_compat": m1_rig_compat,
            "raw_async_hdr": request.headers.get("x-async-shell"),
            "target_room_code": request.headers.get("x-room-code") or None,
        }
        if seed_reading is not None:
            # Refused now, with the reason, and not as a scan that fails later.
            try:
                ir_from_reading(
                    seed_reading,
                    scan_id=f"scn_{generate_uuidv7()}",
                    precheck=precheck,
                    scale_cm_hint=scale_cm_hint,
                )
            except (ValueError, TypeError) as exc:
                raise HTTPException(
                    status_code=422, detail=f"Invalid seed reading: {exc}"
                ) from exc
            scan_kwargs["seed_reading"] = seed_reading
        wants_job = request.headers.get("x-scan-job", "false").strip().lower() in {"1", "true", "yes"}
        if wants_job:
            # The reply comes at once; the client polls GET /v1/scans/jobs/{job_id} for stages.
            job = scan_jobs.create(player_id)
            task = asyncio.create_task(_run_scan_job(job, scan_kwargs))
            scan_job_tasks.add(task)
            task.add_done_callback(scan_job_tasks.discard)
            return JSONResponse(status_code=202, content=job.to_public())

        try:
            payload = await asyncio.wait_for(
                _execute_scan(**scan_kwargs), timeout=cfg.scan_job_timeout_s
            )
        except TimeoutError as exc:
            raise HTTPException(
                status_code=status.HTTP_504_GATEWAY_TIMEOUT, detail=SCAN_TOO_LONG_DETAIL
            ) from exc
        return JSONResponse(status_code=200, content=payload)

    @app.get("/v1/scans/jobs/{job_id}", dependencies=[Depends(verify_lan_auth)])
    async def get_scan_job(job_id: str) -> JSONResponse:
        job = scan_jobs.get(job_id)
        if job is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Scan job not found: {job_id}",
            )
        return JSONResponse(status_code=200, content=job.to_public())

    return app
