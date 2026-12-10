"""Async Background Genesis Shell Maturation Worker ().

Allows Branch 3 First-Discovery scans to return a playable creature on its canonical
living rig in < 3 s while headless Blender 5.2 rigid Object-DNA shell synthesis +
6-Gate QA executes asynchronously in a bounded worker pool, persists verified SHA-256
shells to SQLite/Postgres (and S3 blob store when configured), and broadcasts
`species_shell_ready` over `/v1/rooms/{code}/ws` for zero-rebuild live hot-swap!
"""

from __future__ import annotations

import asyncio
import hashlib
import logging
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable

from scanmon_gateway.domain.species_growth import (
    DEFAULT_SHELLS_OUT_DIR,
    ShellSynthesisOutput,
    ShellSynthesizerFn,
    run_blender_shell_synthesizer,
)
from scanmon_gateway.storage.s3_blob_store import GLB_MAGIC, MAX_SHELL_GLB_BYTES, S3CompatibleBlobStore
from scanmon_gateway.storage.uuidv7 import utc_now_iso

logger = logging.getLogger(__name__)
# One line per body build, next to the `vision timing` and `species design timing` lines.
_TIMING_LOG = logging.getLogger("uvicorn.error")


@dataclass
class ShellMaturationJob:
    species_id: str
    species_slug: str
    display_name: str
    status: str = "queued"  # queued | synthesizing | ready | failed
    room_code: str | None = None
    torso_shell_id: str | None = None
    torso_shell_sha256: str | None = None
    crest_shell_id: str | None = None
    crest_shell_sha256: str | None = None
    error: str | None = None
    enqueued_utc: str = field(default_factory=utc_now_iso)
    completed_utc: str | None = None
    notified_peers: int = 0

    def to_dict(self) -> dict[str, Any]:
        return {
            "species_id": self.species_id,
            "species_slug": self.species_slug,
            "display_name": self.display_name,
            "status": self.status,
            "room_code": self.room_code,
            "torso_shell_id": self.torso_shell_id,
            "torso_shell_sha256": self.torso_shell_sha256,
            "torso_shell_url": f"/v1/shells/{self.torso_shell_sha256}.glb"
            if self.torso_shell_sha256
            else None,
            "crest_shell_id": self.crest_shell_id,
            "crest_shell_sha256": self.crest_shell_sha256,
            "crest_shell_url": f"/v1/shells/{self.crest_shell_sha256}.glb"
            if self.crest_shell_sha256
            else None,
            "error": self.error,
            "enqueued_utc": self.enqueued_utc,
            "completed_utc": self.completed_utc,
            "notified_peers": self.notified_peers,
        }


@dataclass
class _EarlyBuild:
    """A body being built before its species is saved. Nothing of it is kept until it is claimed."""

    spec_payload: dict[str, Any]
    task: "asyncio.Task[tuple[ShellSynthesisOutput, float, float]]"


class AsyncShellGenesisWorker:
    """Bounded async background synthesizer + room broadcaster for runtime .glb shells."""

    def __init__(
        self,
        *,
        growth_repo: Any,
        shells_out_dir: Path = DEFAULT_SHELLS_OUT_DIR,
        room_manager: Any | None = None,
        shell_synthesizer: ShellSynthesizerFn | None = None,
        blob_store: Any | None = None,
        on_shell_registered: Callable[[str, Path], None] | None = None,
        max_concurrency: int = 2,
    ) -> None:
        self._growth_repo = growth_repo
        self._shells_out_dir = shells_out_dir.resolve()
        self._shells_out_dir.mkdir(parents=True, exist_ok=True)
        self._room_manager = room_manager
        self._synth_fn: ShellSynthesizerFn = shell_synthesizer or run_blender_shell_synthesizer
        self._blob_store = blob_store
        self._on_shell_registered = on_shell_registered
        self._semaphore = asyncio.Semaphore(max(1, max_concurrency))
        self._jobs: dict[str, ShellMaturationJob] = {}
        self._tasks: dict[str, asyncio.Task[ShellMaturationJob]] = {}
        self._early: dict[str, _EarlyBuild] = {}

    def get_status(self, species_id: str) -> dict[str, Any] | None:
        job = self._jobs.get(species_id)
        return job.to_dict() if job is not None else None

    def list_jobs(self) -> list[dict[str, Any]]:
        return [j.to_dict() for j in self._jobs.values()]

    def enqueue(
        self,
        *,
        shell_spec_payload: dict[str, Any],
        room_code: str | None = None,
        on_event: Callable[[str], Any] | None = None,
        on_ready: Callable[[dict[str, Any]], Any] | None = None,
    ) -> ShellMaturationJob:
        """Queue one body build. `on_event` hears "body_start", then "body_done" or "body_failed".

        `on_ready` gets the saved body, in the shape of the room's `species_shell_ready` event.
        """
        species_id = str(shell_spec_payload["species_id"])
        species_slug = str(shell_spec_payload["species_slug"])
        display_name = str(shell_spec_payload.get("display_name", species_slug))

        existing = self._jobs.get(species_id)
        if existing is not None and existing.status in {"queued", "synthesizing", "ready"}:
            return existing

        job = ShellMaturationJob(
            species_id=species_id,
            species_slug=species_slug,
            display_name=display_name,
            status="queued",
            room_code=room_code,
        )
        self._jobs[species_id] = job
        task = asyncio.create_task(
            self._run_job(
                job,
                dict(shell_spec_payload),
                on_event,
                self._early.pop(species_id, None),
                on_ready,
            ),
            name=f"shell_genesis:{species_id}",
        )
        self._tasks[species_id] = task
        return job

    def start_early(
        self,
        *,
        shell_spec_payload: dict[str, Any],
        on_event: Callable[[str], Any] | None = None,
    ) -> bool:
        """Start building a body whose species is not saved yet: its design is still being written.

        Only the build runs. Nothing is saved, served or announced until `enqueue` is given the
        same spec, which then waits for this build instead of starting one. `enqueue` with
        another spec builds again; `drop_early` forgets the build. `on_event` hears "body_start".
        """
        species_id = str(shell_spec_payload["species_id"])
        existing = self._jobs.get(species_id)
        if species_id in self._early or (
            existing is not None and existing.status in {"queued", "synthesizing", "ready"}
        ):
            return False
        payload = dict(shell_spec_payload)
        task = asyncio.create_task(
            self._build_body(payload, on_event), name=f"shell_early:{species_id}"
        )
        # A build nobody claims may fail unseen; its error is read here so it is not reported
        # as never retrieved.
        task.add_done_callback(lambda t: None if t.cancelled() else t.exception())
        self._early[species_id] = _EarlyBuild(spec_payload=payload, task=task)
        return True

    def drop_early(self, species_id: str) -> None:
        """Forget an early build that no species will claim. Its files stay unreferenced."""
        self._early.pop(species_id, None)

    @staticmethod
    def _tell(on_event: Callable[[str], Any] | None, event: str) -> None:
        if on_event is not None:
            try:
                on_event(event)
            except Exception:  # noqa: BLE001 - a listener never breaks a body build
                logger.exception("body build listener failed on %s", event)

    async def _build_body(
        self,
        spec_payload: dict[str, Any],
        on_event: Callable[[str], Any] | None,
        job: ShellMaturationJob | None = None,
    ) -> tuple[ShellSynthesisOutput, float, float]:
        """Run one Blender build. Returns the output, seconds waited for a slot, seconds built."""
        t_queued = time.perf_counter()
        async with self._semaphore:
            if job is not None:
                job.status = "synthesizing"
            t_start = time.perf_counter()
            self._tell(on_event, "body_start")
            out: ShellSynthesisOutput = await asyncio.to_thread(
                self._synth_fn,
                spec_payload,
                self._shells_out_dir,
            )
            return out, t_start - t_queued, time.perf_counter() - t_start

    async def drain(self, timeout_s: float = 30.0) -> list[ShellMaturationJob]:
        """Await all pending synthesis tasks (primarily for deterministic integration tests)."""
        pending = [t for t in self._tasks.values() if not t.done()]
        if pending:
            await asyncio.wait_for(asyncio.gather(*pending, return_exceptions=True), timeout=timeout_s)
        return list(self._jobs.values())

    @staticmethod
    def _verify_glb_artifact(file_path: Path, expected_sha256: str) -> bytes:
        resolved = file_path.resolve()
        if not resolved.is_file():
            raise FileNotFoundError(f"Synthesized GLB missing: {resolved}")
        raw = resolved.read_bytes()
        if len(raw) > MAX_SHELL_GLB_BYTES:
            raise ValueError(
                f"Synthesized GLB exceeds {MAX_SHELL_GLB_BYTES} byte mobile cap ({len(raw)} bytes)"
            )
        if not raw.startswith(GLB_MAGIC):
            raise ValueError(f"Synthesized shell {resolved.name} does not start with glTF 2.0 magic")
        actual_sha = hashlib.sha256(raw).hexdigest()
        if actual_sha != expected_sha256:
            raise ValueError(
                f"SHA-256 mismatch on synthesized shell {resolved.name}: expected {expected_sha256}, got {actual_sha}"
            )
        return raw

    async def _run_job(
        self,
        job: ShellMaturationJob,
        spec_payload: dict[str, Any],
        on_event: Callable[[str], Any] | None = None,
        early: _EarlyBuild | None = None,
        on_ready: Callable[[dict[str, Any]], Any] | None = None,
    ) -> ShellMaturationJob:
        t_queued = time.perf_counter()
        t_built = t_queued
        wait_s = 0.0
        build_s = 0.0
        claimed_early = False
        try:
            built: tuple[ShellSynthesisOutput, float, float] | None = None
            if early is not None and early.spec_payload == spec_payload:
                # The body was started while the design was still being written.
                job.status = "synthesizing"
                claimed_early = True
                built = await early.task
            elif early is not None:
                # The reply that finished is not the one the early build read. Both builds
                # write files named by the species, so the first is left to end.
                logger.warning(
                    "early body build for %s read another spec; building again", job.species_id
                )
                await asyncio.gather(early.task, return_exceptions=True)
            if built is None:
                built = await self._build_body(spec_payload, on_event, job)
            out, wait_s, build_s = built
            t_built = time.perf_counter()
            if not (out.torso.qa_passed and out.crest.qa_passed):
                raise RuntimeError(
                    f"6-Gate QA failed for {job.species_id}: "
                    f"torso={out.torso.qa_passed}, crest={out.crest.qa_passed}"
                )

            torso_bytes = self._verify_glb_artifact(out.torso.file_path, out.torso.shell_sha256)
            crest_bytes = self._verify_glb_artifact(out.crest.file_path, out.crest.shell_sha256)

            # Optionally replicate immutable verified .glb binaries to S3/R2 object store
            if isinstance(self._blob_store, S3CompatibleBlobStore):
                self._blob_store.put_shell_glb(torso_bytes, expected_sha256=out.torso.shell_sha256)
                self._blob_store.put_shell_glb(crest_bytes, expected_sha256=out.crest.shell_sha256)

            # Register locally for zero-latency GET /v1/shells/{sha256}.glb serving
            if self._on_shell_registered is not None:
                self._on_shell_registered(out.torso.shell_sha256, out.torso.file_path.resolve())
                self._on_shell_registered(out.crest.shell_sha256, out.crest.file_path.resolve())

            # Persist updated template + shell records into SQLite/Postgres
            self._growth_repo.update_species_shells(
                species_id=job.species_id,
                torso_shell_id=out.torso.shell_id,
                torso_shell_sha256=out.torso.shell_sha256,
                torso_shell_relpath=out.torso.file_relpath,
                torso_tri_count=out.torso.tri_count,
                crest_shell_id=out.crest.shell_id,
                crest_shell_sha256=out.crest.shell_sha256,
                crest_shell_relpath=out.crest.file_relpath,
                crest_tri_count=out.crest.tri_count,
                qa_passed=True,
            )

            job.torso_shell_id = out.torso.shell_id
            job.torso_shell_sha256 = out.torso.shell_sha256
            job.crest_shell_id = out.crest.shell_id
            job.crest_shell_sha256 = out.crest.shell_sha256
            job.status = "ready"
            job.completed_utc = utc_now_iso()

            ready_event = {
                "species_id": job.species_id,
                "species_slug": job.species_slug,
                "display_name": job.display_name,
                "modular_parts": {
                    "back_shell": out.torso.shell_id,
                    "head_crest": out.crest.shell_id,
                },
                "shells": {
                    "torso": {
                        "shell_id": out.torso.shell_id,
                        "slug": f"{job.species_slug}_torso",
                        "sha256": out.torso.shell_sha256,
                        "url": f"/v1/shells/{out.torso.shell_sha256}.glb",
                        "byte_size": out.torso.byte_size,
                        "tri_count": out.torso.tri_count,
                    },
                    "crest": {
                        "shell_id": out.crest.shell_id,
                        "slug": f"{job.species_slug}_crest",
                        "sha256": out.crest.shell_sha256,
                        "url": f"/v1/shells/{out.crest.shell_sha256}.glb",
                        "byte_size": out.crest.byte_size,
                        "tri_count": out.crest.tri_count,
                    },
                },
            }
            # The scan that asked for this body hears it first, in the words the room hears.
            if on_ready is not None:
                try:
                    on_ready(dict(ready_event))
                except Exception:  # noqa: BLE001 - a listener never breaks a body build
                    logger.exception("body ready listener failed for %s", job.species_id)

            # Broadcast `species_shell_ready` to live connected multiplayer rooms!
            if self._room_manager is not None and hasattr(
                self._room_manager, "broadcast_species_shell_ready"
            ):
                job.notified_peers = await self._room_manager.broadcast_species_shell_ready(
                    ready_event,
                    room_code=job.room_code,
                )
        except Exception as exc:
            logger.exception("Async shell synthesis failed for %s", job.species_id)
            job.status = "failed"
            job.error = str(exc)
            job.completed_utc = utc_now_iso()
        t_end = time.perf_counter()
        ok = job.status == "ready"
        # total_ms runs from the species being saved to its body being ready. With early=True
        # the build began before that, so total_ms can be shorter than build_ms.
        _TIMING_LOG.info(
            "species body timing species=%s wait_ms=%d build_ms=%d save_ms=%d total_ms=%d "
            "ok=%s early=%s",
            job.species_id,
            round(wait_s * 1000),
            round(build_s * 1000),
            round((t_end - t_built) * 1000),
            round((t_end - t_queued) * 1000),
            ok,
            claimed_early,
        )
        self._tell(on_event, "body_done" if ok else "body_failed")
        return job
