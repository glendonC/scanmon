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

import time
from dataclasses import dataclass, field
from typing import Any

from scanmon_gateway.domain.color_math import (
    cielab_to_xyz,
    linear_to_srgb_gamma,
    srgb_to_hex,
    xyz_to_linear_srgb,
)
from scanmon_gateway.domain.models import PhysicalIR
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

    def _elapsed_ms(self) -> int:
        end = self.finished_monotonic if self.finished_monotonic is not None else time.monotonic()
        return int((end - self.created_monotonic) * 1000.0)

    def now_ms(self) -> int:
        """Milliseconds since the photo was received, still counting after the job finished."""
        return int((time.monotonic() - self.created_monotonic) * 1000.0)

    def mark(self, name: str, at_ms: int | None = None) -> int:
        """Record a named moment once and return it; a second mark of the same name is ignored.

        Without `at_ms` the moment is now.
        """
        if name not in self.marks:
            self.marks[name] = int(at_ms) if at_ms is not None else self.now_ms()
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
        self.seen = seen
        self.enter_stage("seen")

    def finish(self, result: dict[str, Any]) -> None:
        self.enter_stage("done")
        self.result = result
        self.status = "done"
        self.finished_monotonic = time.monotonic()

    def fail(self, status_code: int, detail: Any) -> None:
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
            "result": self.result,
            "error": self.error,
            "timing": dict(self.marks),
        }


class ScanJobStore:
    """In-memory job table with a time limit and a size limit."""

    def __init__(self, *, ttl_s: float = JOB_TTL_S, max_jobs: int = MAX_JOBS) -> None:
        self._jobs: dict[str, ScanJob] = {}
        self._ttl_s = ttl_s
        self._max_jobs = max_jobs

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
