"""Scan jobs: a scan that reports its real stages while the client polls.

A first discovery takes most of a minute (one vision call, one species design call, one body
build). A client that waits on a single HTTP reply cannot tell that apart from a dead server, so
`POST /v1/scans` with `x-scan-job: true` answers at once with a job id and the client polls
`GET /v1/scans/jobs/{job_id}`. Every stage in the reply was really entered by the pipeline; none
is a timer.

Jobs live in memory only. They hold no image bytes, only the stage log, the facts the vision
model read off the photo and the final reply.
"""

from __future__ import annotations

import logging
import time
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Any

from scanmon_gateway.domain.color_math import (
    cielab_to_xyz,
    linear_to_srgb_gamma,
    srgb_to_hex,
    xyz_to_linear_srgb,
)
from scanmon_gateway.domain.models import MaterialFamilyDist, PhysicalIR
from scanmon_gateway.providers.anthropic_claude import normalized_material_dist
from scanmon_gateway.storage.uuidv7 import generate_uuidv7

# Stage ids in pipeline order, with the plain sentence a client can show as is.
SCAN_STAGES: dict[str, str] = {
    "received": "Photo received",
    "recognised": "You have scanned this object before",
    "looking": "Looking at your object",
    "seen": "Object understood",
    "matching": "Checking the species index",
    "designing_species": "Designing a brand new species",
    "building_body": "Building the body",
    "saving": "Saving your creature",
    "done": "Creature ready",
}

PHYSICAL_AXIS_IDS: tuple[str, ...] = (
    "rigidity",
    "elasticity",
    "inertia_mass",
    "conductivity",
    "thermal_responsiveness",
    "optical_reflectivity",
    "acoustic_resonance",
)

JOB_TTL_S: float = 900.0
# What a player is told when a scan was stopped for running too long.
SCAN_TOO_LONG_DETAIL = "This scan took too long and was stopped. Please scan again."
MAX_JOBS: int = 512


def _top_materials(dist: dict[str, Any]) -> list[dict[str, Any]]:
    return [
        {"family": family, "share": round(float(share), 3)}
        for family, share in sorted(dist.items(), key=lambda kv: kv[1], reverse=True)
        if float(share) >= 0.05
    ][:3]


def _palette_entry(lab_l: float, lab_a: float, lab_b: float, weight: float) -> dict[str, Any]:
    x, y, z = cielab_to_xyz(lab_l, lab_a, lab_b)
    r, g, b = xyz_to_linear_srgb(x, y, z)
    rgb = tuple(linear_to_srgb_gamma(max(0.0, min(1.0, c))) for c in (r, g, b))
    return {"hex": srgb_to_hex(rgb), "weight": round(weight, 3)}


def _unit(value: Any) -> float:
    return max(0.0, min(1.0, float(value)))


def _axis_field(axis: dict[str, Any], long_key: str, short_key: str) -> Any:
    """A trait's field under its long name or the short one the live reply uses."""
    return axis.get(long_key, axis.get(short_key, 0.5))


def partial_seen_from_wire(fields: dict[str, Any], precheck: Any) -> dict[str, Any] | None:
    """Facts to share while the vision reply is still being written, or None for nothing yet.

    `fields` holds the top-level fields of the model's reply that are already whole. Nothing is
    shared until both verdicts are in and the object passes, the same gate the full reply meets.
    The result has the shape of `seen_facts_from_ir` with only the facts known so far, plus
    `"partial": True`.
    """
    if fields.get("safety_verdict") != "safe":
        return None
    if fields.get("ip_risk_level") not in ("none", "brand_logo"):
        return None
    seen: dict[str, Any] = {"partial": True}
    try:
        seen["palette"] = [
            _palette_entry(
                round(float(c.L), 2),
                round(float(c.a), 2),
                round(float(c.b), 2),
                round(float(c.area_weight), 4),
            )
            for c in list(getattr(precheck, "palette_cielab", []))[:4]
        ]
        label = fields.get("object_category_generic")
        if isinstance(label, str) and label.strip():
            seen["object_label"] = label.strip()
        if "estimated_longest_axis_cm" in fields:
            seen["longest_axis_cm"] = round(
                max(1.0, min(500.0, float(fields["estimated_longest_axis_cm"]))), 1
            )
        surface: dict[str, Any] = {}
        if isinstance(fields.get("translucency_class"), str):
            surface["translucency"] = fields["translucency_class"]
        if isinstance(fields.get("pattern_kind"), str):
            surface["pattern"] = fields["pattern_kind"]
        if surface:
            seen["surface"] = surface
        raw_materials = fields.get("material_family_dist")
        if isinstance(raw_materials, dict) and raw_materials:
            shares = {k: max(0.0, float(v)) for k, v in raw_materials.items()}
            total = sum(shares.values()) or 1.0
            seen["materials"] = _top_materials({k: round(v / total, 4) for k, v in shares.items()})
        raw_axes = fields.get("physical_axes")
        if isinstance(raw_axes, dict) and all(axis in raw_axes for axis in PHYSICAL_AXIS_IDS):
            seen["traits"] = [
                {
                    "id": axis,
                    "value": round(round(_unit(_axis_field(raw_axes[axis], "value", "v")), 4), 3),
                    "confidence": round(
                        round(_unit(_axis_field(raw_axes[axis], "confidence", "c")), 4), 3
                    ),
                }
                for axis in PHYSICAL_AXIS_IDS
            ]
    except (TypeError, ValueError, AttributeError):
        # A reply that is still being written can hold a value of the wrong kind: wait for the
        # whole reply, which is checked in full.
        return None
    return seen


def known_species_preview(
    fields: dict[str, Any],
    *,
    known_kinds: set[str],
    species_of_kind: Callable[[str, str], dict[str, Any] | None],
) -> dict[str, Any] | None:
    """What is already final about the species while the vision reply is still being written.

    `fields` holds the top-level fields of the reply that are whole. Nothing is shared until both
    verdicts are in and the object passes, the same gate `partial_seen_from_wire` applies.

    Once the model's `known_kind` pick is whole and is one of the kinds it was shown, the object
    is a known kind and never a first discovery. Which species of that kind it is depends on its
    dominant material, so the id, name and body family are added only once the material shares
    are whole and the index holds that kind in that material (`species_of_kind(kind, material)`
    returns them). A known kind in a new material becomes a new variant species, whose id and
    name are not final yet and are left out.
    """
    if fields.get("safety_verdict") != "safe":
        return None
    if fields.get("ip_risk_level") not in ("none", "brand_logo"):
        return None
    kind = fields.get("known_kind")
    if not isinstance(kind, str) or kind not in known_kinds:
        return None
    preview: dict[str, Any] = {
        "first_discovery": False,
        "object_kind": kind,
        "species_id": None,
        "display_name": None,
        "body_family": None,
    }
    raw_materials = fields.get("material_family_dist")
    if isinstance(raw_materials, dict) and raw_materials:
        try:
            material = MaterialFamilyDist(
                **normalized_material_dist(raw_materials)
            ).dominant_family()
        except (TypeError, ValueError):
            # A half-written value of the wrong kind: the kind stands, the species waits.
            return preview
        species = species_of_kind(kind, material)
        if species is not None:
            for key in ("species_id", "display_name", "body_family"):
                preview[key] = species.get(key)
    return preview


def seen_facts_from_ir(ir: PhysicalIR) -> dict[str, Any]:
    """The facts the vision model read off the photo, in a shape a client can reveal one by one."""
    materials = _top_materials(ir.inferred.material_family_dist.model_dump())
    palette: list[dict[str, Any]] = []
    for entry in ir.observed.palette_cielab:
        lab = entry.model_dump()
        palette.append(
            _palette_entry(
                float(lab["L"]), float(lab["a"]), float(lab["b"]), float(lab["area_weight"])
            )
        )
    axes = ir.inferred.physical_axes
    traits = []
    for axis_id in PHYSICAL_AXIS_IDS:
        est = getattr(axes, axis_id)
        traits.append(
            {
                "id": axis_id,
                "value": round(float(est.value), 3),
                "confidence": round(float(est.confidence), 3),
            }
        )
    return {
        "object_label": ir.observed.object_category_generic,
        "longest_axis_cm": round(float(ir.observed.scale_cues.estimated_longest_axis_cm), 1),
        "materials": materials,
        "palette": palette,
        "traits": traits,
        "surface": {
            "translucency": ir.observed.surface_appearance.translucency_class,
            "pattern": ir.observed.procedural_motif.pattern_kind,
        },
    }


@dataclass
class ScanJob:
    job_id: str
    player_id: str
    created_monotonic: float
    status: str = "running"
    stages: list[dict[str, Any]] = field(default_factory=list)
    seen: dict[str, Any] | None = None
    result: dict[str, Any] | None = None
    error: dict[str, Any] | None = None
    finished_monotonic: float | None = None
    # Named moments inside the slow steps, in milliseconds since the photo was received. Unlike
    # stages they may be added after the job has finished: the body is built after the creature
    # is returned.
    marks: dict[str, int] = field(default_factory=dict)
    # What is final about the species before the creature is ready; see `set_species_preview`.
    species_preview: dict[str, Any] | None = None
    preview_withdrawn: bool = False
    # A new species' own body once it is built and saved, which is after the creature is ready.
    species_body: dict[str, Any] | None = None

    def _elapsed_ms(self) -> int:
        end = self.finished_monotonic if self.finished_monotonic is not None else time.monotonic()
        return int((end - self.created_monotonic) * 1000.0)

    def now_ms(self) -> int:
        """Milliseconds since the photo was received, still counting after the job finished."""
        return int((time.monotonic() - self.created_monotonic) * 1000.0)

    def mark(self, name: str, at_ms: int | None = None) -> int:
        """Record a named moment once and return it; a second mark of the same name is ignored.

        Without `at_ms` the moment is now. A job that failed records nothing more; the moment
        is still returned, for a caller that counts from it.
        """
        moment = int(at_ms) if at_ms is not None else self.now_ms()
        if self.status == "failed":
            return self.marks.get(name, moment)
        if name not in self.marks:
            self.marks[name] = moment
        return self.marks[name]

    def enter_stage(self, stage_id: str) -> None:
        """Record that the pipeline entered a stage. Repeats and unknown ids are ignored."""
        if self.status != "running" or stage_id not in SCAN_STAGES:
            return
        if any(s["id"] == stage_id for s in self.stages):
            return
        self.stages.append(
            {"id": stage_id, "label": SCAN_STAGES[stage_id], "at_ms": self._elapsed_ms()}
        )

    def set_partial_seen(self, seen: dict[str, Any]) -> None:
        """Facts known while the vision reply is still being written. The whole set replaces them."""
        if self.status == "running" and not any(s["id"] == "seen" for s in self.stages):
            self.seen = seen

    def set_seen(self, seen: dict[str, Any]) -> None:
        if self.status != "running":
            return
        self.seen = seen
        self.enter_stage("seen")

    def set_species_preview(self, preview: dict[str, Any] | None) -> None:
        """Share what is final about the species. Facts are only ever added, never changed.

        A preview that contradicts the one already shared, or None, withdraws it for good: the
        model's reply was started again and gave another answer, so only the result is the truth.
        """
        if self.status != "running" or self.preview_withdrawn:
            return
        current = self.species_preview
        if preview is None:
            if current is not None:
                self._withdraw_species_preview()
            return
        if current is None:
            self.species_preview = dict(preview)
            self.mark("species_preview")
        else:
            for key, value in preview.items():
                if current.get(key) is not None and value is not None and current[key] != value:
                    self._withdraw_species_preview()
                    return
            for key, value in preview.items():
                if current.get(key) is None and value is not None:
                    current[key] = value
        if self.species_preview.get("species_id") is not None:
            self.mark("species_named")

    def restart_stream(self, which: str) -> None:
        """A model reply that was being shared (`"vision"` or `"design"`) was started again.

        What the broken reply gave is taken back at once. Unlike a contradiction, this is not
        for good: the new reply is shared as it arrives.
        """
        if self.status != "running":
            return
        if which == "vision" and not any(s["id"] == "seen" for s in self.stages):
            self.seen = None
        if self.species_preview is not None:
            self.species_preview = None
            self.mark("species_preview_withdrawn")

    def set_species_body(self, body: dict[str, Any]) -> None:
        """The new species' own body is saved. The same words go to the room as an event.

        A client that reads it here cannot miss it, whenever the event went out. The body is
        built after the scan has answered, so it may arrive on a job that is already done; a
        job that failed takes nothing more.
        """
        if self.status != "failed":
            self.species_body = dict(body)

    def _withdraw_species_preview(self) -> None:
        self.species_preview = None
        self.preview_withdrawn = True
        self.mark("species_preview_withdrawn")

    def finish(self, result: dict[str, Any]) -> None:
        if self.status != "running":
            # Already failed (stopped for running too long, say): it stays failed.
            return
        preview = self.species_preview
        if preview is not None:
            final_id = (result.get("blueprint") or {}).get("species_id")
            wrong_species = preview.get("species_id") not in (None, final_id)
            wrong_kind = "first_discovery" in result and bool(result["first_discovery"]) != bool(
                preview.get("first_discovery")
            )
            if wrong_species or wrong_kind:
                # Which facts disagreed, never their values: a preview holds the model's words
                # for what is in the photo.
                disagreed = [
                    name
                    for name, wrong in (
                        ("species_id", wrong_species),
                        ("first_discovery", wrong_kind),
                    )
                    if wrong
                ]
                logging.getLogger("scanmon_gateway.scan_jobs").error(
                    "scan job %s: the species preview disagrees with the result on %s",
                    self.job_id,
                    ", ".join(disagreed),
                )
                self.species_preview = None
                self.preview_withdrawn = True
        self.enter_stage("done")
        self.result = result
        self.status = "done"
        self.finished_monotonic = time.monotonic()

    def fail(self, status_code: int, detail: Any) -> None:
        """A job that failed shows nothing that was read from the photo: the photo may be one
        that was refused, on this read or on a later one. Only a running job can fail: a
        failure keeps its first reason, and a finished job keeps its creature."""
        if self.status != "running":
            return
        self.seen = None
        self.species_preview = None
        self.species_body = None
        self.error = {"status_code": int(status_code), "detail": detail}
        self.status = "failed"
        self.finished_monotonic = time.monotonic()

    def to_public(self) -> dict[str, Any]:
        return {
            "job_id": self.job_id,
            "status": self.status,
            "stage": self.stages[-1]["id"] if self.stages else "received",
            "stages": list(self.stages),
            "elapsed_ms": self._elapsed_ms(),
            "seen": self.seen,
            "species_preview": dict(self.species_preview) if self.species_preview else None,
            "result": self.result,
            "species_body": self.species_body,
            "error": self.error,
            "timing": dict(self.marks),
        }


class ScanJobStore:
    """In-memory job table with a time limit and a size limit."""

    def __init__(
        self,
        *,
        ttl_s: float = JOB_TTL_S,
        max_jobs: int = MAX_JOBS,
        running_limit_s: float | None = None,
    ) -> None:
        """`running_limit_s`: a job still running after this long is marked failed when the
        table is pruned. The scan itself is stopped by its own limit; this is the backstop."""
        self._jobs: dict[str, ScanJob] = {}
        self._ttl_s = ttl_s
        self._max_jobs = max_jobs
        self._running_limit_s = running_limit_s

    def create(self, player_id: str) -> ScanJob:
        self.prune()
        job = ScanJob(
            job_id=f"job_{generate_uuidv7()}",
            player_id=player_id,
            created_monotonic=time.monotonic(),
        )
        job.enter_stage("received")
        self._jobs[job.job_id] = job
        return job

    def get(self, job_id: str) -> ScanJob | None:
        return self._jobs.get(job_id)

    def __len__(self) -> int:
        return len(self._jobs)

    def prune(self, now: float | None = None) -> None:
        """Drop finished jobs past the time limit, then the oldest finished ones over the cap."""
        now = time.monotonic() if now is None else now
        if self._running_limit_s is not None:
            for job in self._jobs.values():
                if (
                    job.finished_monotonic is None
                    and now - job.created_monotonic > self._running_limit_s
                ):
                    job.fail(504, SCAN_TOO_LONG_DETAIL)
                    # Kept for the usual time from now, so the client can still read why.
                    job.finished_monotonic = now
        for job_id, job in list(self._jobs.items()):
            if job.finished_monotonic is not None and now - job.finished_monotonic > self._ttl_s:
                del self._jobs[job_id]
        overflow = len(self._jobs) - (self._max_jobs - 1)
        if overflow > 0:
            finished = sorted(
                (j for j in self._jobs.values() if j.finished_monotonic is not None),
                key=lambda j: j.finished_monotonic or 0.0,
            )
            for job in finished[:overflow]:
                del self._jobs[job.job_id]
