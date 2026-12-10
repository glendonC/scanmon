#!/usr/bin/env python3
"""Load test for scans: many virtual players each send a photo and wait for their creature.

Every virtual player does what the game does: it posts a 784x784 WebP to `POST /v1/scans` with
`x-scan-job: true`, then asks `GET /v1/scans/jobs/{job_id}` four times a second until the job
ends, gives up after 180 s, and calls the server lost after six missed answers in a row.

Run from `services/scanmon-gateway`, against a server started with
`tools/start_lan_room.sh --fixture --port 8791`:

  SCANMON_LAN_TOKEN=<the launcher's token> \\
    uv run python scripts/load_scans.py --url http://127.0.0.1:8791 --players 300 --arrival burst

Arrival shapes: `burst` (everyone at once, or spread over `--burst-seconds`), `steady`
(`--rate` players a second), `ramp` (the rate climbs from zero over `--ramp-seconds`).

Mix (`--mix repeat=0.1,known=0.7,unseen=0.2`):
  repeat  a photo the server has read before (no model call)
  known   a new photo of a kind of object the species index already has (one model call)
  unseen  a new photo of a kind the index does not have (a model call plus a species design)
Which new photos count as unseen is decided by the server's provider, so tell the tool which
provider is running with `--predict fixture` or `--predict stub` and the share that provider was
started with (`--server-unseen-share`). With `--predict off` every new photo is just a new photo.

The photos are generated here from random shapes and noise. No real photo is ever used.
The tool refuses any target that is not this machine unless `--allow-remote` is passed.
"""

from __future__ import annotations

import argparse
import asyncio
import base64
import concurrent.futures
import importlib.util
import io
import json
import math
import os
import random
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

PHOTO_SIZE = (784, 784)
MAX_PHOTO_BYTES = 262_144
PHOTO_CLASSES = ("repeat", "known", "unseen")
LOCAL_HOSTS = frozenset({"localhost", "127.0.0.1", "::1"})

# The game's own limits (client/godot-app/platform/platform_bridge.gd).
GAME_POLL_INTERVAL_S = 0.25
GAME_POLL_TIMEOUT_S = 8.0
GAME_SUBMIT_TIMEOUT_S = 90.0
GAME_SCAN_DEADLINE_S = 180.0
GAME_MAX_POLL_FAILURES = 6

STAGE_ORDER = (
    "received",
    "recognised",
    "looking",
    "seen",
    "matching",
    "designing_species",
    "building_body",
    "saving",
    "done",
)


# ---------------------------------------------------------------------------
# Pure parts (covered by tests/test_load_tools.py)
# ---------------------------------------------------------------------------


def is_local_target(url: str) -> bool:
    """True when the URL points at this machine."""
    host = (urlsplit(url).hostname or "").lower()
    return host in LOCAL_HOSTS or host.endswith(".localhost")


def parse_mix(text: str) -> dict[str, float]:
    """`repeat=0.1,known=0.7,unseen=0.2` as shares that add up to one."""
    shares = {name: 0.0 for name in PHOTO_CLASSES}
    for part in text.split(","):
        part = part.strip()
        if not part:
            continue
        name, sep, raw = part.partition("=")
        name = name.strip().lower()
        if not sep or name not in shares:
            raise ValueError(f"mix entry {part!r} is not one of {', '.join(PHOTO_CLASSES)}=<share>")
        value = float(raw)
        if value < 0.0 or not math.isfinite(value):
            raise ValueError(f"mix share for {name} must be zero or more")
        shares[name] = value
    total = sum(shares.values())
    if total <= 0.0:
        raise ValueError("mix needs at least one share above zero")
    return {name: value / total for name, value in shares.items()}


def plan_classes(count: int, mix: dict[str, float], rng: random.Random) -> list[str]:
    """`count` photo classes in the mix's proportions (exact to the nearest scan), shuffled."""
    exact = {name: mix.get(name, 0.0) * count for name in PHOTO_CLASSES}
    counts = {name: int(math.floor(value)) for name, value in exact.items()}
    leftovers = sorted(PHOTO_CLASSES, key=lambda n: (exact[n] - counts[n], n), reverse=True)
    for name in leftovers[: count - sum(counts.values())]:
        counts[name] += 1
    plan = [name for name in PHOTO_CLASSES for _ in range(counts[name])]
    rng.shuffle(plan)
    return plan


def arrival_offsets(
    shape: str,
    count: int,
    *,
    rate: float = 0.0,
    ramp_seconds: float = 0.0,
    burst_seconds: float = 0.0,
) -> list[float]:
    """Seconds after the start at which each player presses the shutter, in order."""
    if count <= 0:
        return []
    if shape == "burst":
        if burst_seconds <= 0.0 or count == 1:
            return [0.0] * count
        return [burst_seconds * i / (count - 1) for i in range(count)]
    if shape == "steady":
        if rate <= 0.0:
            raise ValueError("a steady arrival needs --rate above zero")
        return [i / rate for i in range(count)]
    if shape == "ramp":
        if ramp_seconds <= 0.0:
            raise ValueError("a ramp needs --ramp-seconds above zero")
        # The arrival rate climbs in a straight line from zero, so arrivals so far grow with t squared.
        return [ramp_seconds * math.sqrt((i + 1) / count) for i in range(count)]
    raise ValueError(f"unknown arrival shape {shape!r}")


def percentile(values: list[float], pct: float) -> float | None:
    """Nearest-rank percentile; None for no values."""
    if not values:
        return None
    ordered = sorted(values)
    rank = max(1, math.ceil(pct / 100.0 * len(ordered)))
    return ordered[min(len(ordered), rank) - 1]


def spread_of(values: list[float]) -> dict[str, float | int | None]:
    return {
        "n": len(values),
        "p50": percentile(values, 50),
        "p95": percentile(values, 95),
        "p99": percentile(values, 99),
        "max": max(values) if values else None,
    }


def stage_durations(stages: list[dict[str, Any]]) -> dict[str, int]:
    """Milliseconds the server spent in each stage, from a job's stage log."""
    out: dict[str, int] = {}
    ordered = [s for s in stages if "id" in s and "at_ms" in s]
    for here, after in zip(ordered, ordered[1:]):
        out[str(here["id"])] = max(0, int(after["at_ms"]) - int(here["at_ms"]))
    return out


def classify_server_path(result: dict[str, Any] | None) -> str:
    """Which way the server took a finished scan, read from its reply."""
    if not isinstance(result, dict):
        return "none"
    if result.get("encounter_mode") == "RE_ENCOUNTER":
        return "same_player_again"
    meta = result.get("provider_meta") or {}
    if result.get("cache_hit") or meta.get("provider_name") == "ir_cache":
        return "photo_read_before"
    if result.get("genesis_meta") or result.get("first_discovery"):
        return "new_species"
    if str(meta.get("request_id") or "").startswith("fixture_slow_"):
        return "fixture_slow"
    return "model_read"


def scan_cost_micro_usd(result: dict[str, Any] | None) -> int:
    if not isinstance(result, dict):
        return 0
    total = 0
    for key in ("provider_meta", "genesis_meta"):
        meta = result.get(key)
        if isinstance(meta, dict):
            total += int(meta.get("cost_micro_usd") or 0)
    return total


def parse_cputime_seconds(text: str) -> float | None:
    """`ps -o cputime=` text (`MM:SS.cc`, `HH:MM:SS` or `D-HH:MM:SS`) as seconds."""
    text = text.strip()
    if not text:
        return None
    days = 0
    if "-" in text:
        day_text, text = text.split("-", 1)
        days = int(day_text)
    try:
        parts = [float(p) for p in text.split(":")]
    except ValueError:
        return None
    seconds = 0.0
    for part in parts:
        seconds = seconds * 60.0 + part
    return days * 86_400.0 + seconds


def parse_ps_sample(text: str) -> tuple[int, float] | None:
    """`ps -o rss=,pcpu=` text as (resident kilobytes, percent of one core)."""
    fields = text.split()
    if len(fields) < 2:
        return None
    try:
        return int(fields[0]), float(fields[1].replace(",", "."))
    except ValueError:
        return None


def make_photo(seed: int, *, detail: float = 0.12) -> bytes:
    """A generated 784x784 WebP under 256 KB that is as busy as a photo. Never a real photo.

    A random layout of soft colour patches and hard shapes gives every seed its own perceptual
    hash; `detail` (0 to 1) is the strength of the grain, which sets the file size (0 is about
    10 KB, 0.12 about 100 KB, 0.35 about 215 KB).
    """
    from PIL import Image, ImageChops, ImageDraw

    rng = random.Random(seed)
    grid = rng.randint(4, 7)
    patches = Image.frombytes("RGB", (grid, grid), rng.randbytes(grid * grid * 3))
    img = patches.resize(PHOTO_SIZE, Image.Resampling.BICUBIC)
    draw = ImageDraw.Draw(img)
    for _ in range(rng.randint(3, 6)):
        x0 = rng.randint(0, PHOTO_SIZE[0] - 120)
        y0 = rng.randint(0, PHOTO_SIZE[1] - 120)
        x1 = x0 + rng.randint(100, 460)
        y1 = y0 + rng.randint(100, 460)
        colour = (rng.randint(0, 255), rng.randint(0, 255), rng.randint(0, 255))
        if rng.random() < 0.5:
            draw.ellipse((x0, y0, x1, y1), fill=colour)
        else:
            draw.rectangle((x0, y0, x1, y1), fill=colour)
    amplitude = max(0.0, min(1.0, detail)) * 96.0
    if amplitude >= 1.0:
        grain = Image.frombytes("L", PHOTO_SIZE, rng.randbytes(PHOTO_SIZE[0] * PHOTO_SIZE[1]))
        grain = grain.point(lambda v: int(128 + (v - 128) * amplitude / 128.0))
        img = ImageChops.add(img, Image.merge("RGB", (grain, grain, grain)), 1.0, -128)
    for quality in (80, 70, 60, 45, 30, 15):
        buf = io.BytesIO()
        img.save(buf, format="WEBP", quality=quality, method=2)
        if buf.tell() <= MAX_PHOTO_BYTES - 4096:
            return buf.getvalue()
    raise ValueError("generated photo would not fit under the upload limit")


def _load_sibling(name: str) -> Any:
    """Import another script in this folder by file name (the folder is not a package)."""
    cached = sys.modules.get(name)
    if cached is not None:
        return cached
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(f"{name}.py"))
    if spec is None or spec.loader is None:
        raise ImportError(f"cannot load {name}.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def predict_photo_class(photo: bytes, predict: str, unseen_share: float) -> str:
    """Whether the server's provider will treat this new photo as a known or an unseen kind.

    Runs the server's own image check on the photo, then asks the provider's own rule:
    the fixture's slow share (by perceptual hash) or the model stand-in's unseen share (by the
    bytes the server would send it).
    """
    if predict == "off" or unseen_share <= 0.0:
        return "known"
    from scanmon_gateway.providers.base import run_image_precheck

    precheck = run_image_precheck(photo)
    if predict == "fixture":
        from scanmon_gateway.providers.deterministic_fixture import FixtureDelay

        slow = FixtureDelay(slow_share=unseen_share).takes_slow_path(precheck.pdq_hash_hex)
        return "unseen" if slow else "known"
    if predict == "stub":
        stub = _load_sibling("stub_model_server")
        sent = base64.b64encode(precheck.exif_stripped_bytes).decode("ascii")
        return "unseen" if stub.image_is_unseen_kind(sent, unseen_share) else "known"
    raise ValueError(f"unknown predictor {predict!r}")


def _candidate(args: tuple[int, float, str, float]) -> tuple[bytes, str]:
    seed, detail, predict, unseen_share = args
    photo = make_photo(seed, detail=detail)
    return photo, predict_photo_class(photo, predict, unseen_share)


def build_photo_pool(
    need: dict[str, int],
    *,
    seed: int,
    detail: float,
    predict: str,
    unseen_share: float,
    workers: int,
) -> dict[str, list[bytes]]:
    """Generate new photos until there are `need["known"]` known and `need["unseen"]` unseen ones."""
    pool: dict[str, list[bytes]] = {"known": [], "unseen": []}
    want_known, want_unseen = int(need.get("known", 0)), int(need.get("unseen", 0))
    if predict == "off" or unseen_share <= 0.0:
        if want_unseen and predict != "off":
            raise ValueError("the mix asks for unseen kinds but --server-unseen-share is zero")
        want_known, relabel = want_known + want_unseen, want_unseen
    else:
        relabel = 0
    next_seed = seed * 1_000_003
    with concurrent.futures.ProcessPoolExecutor(max_workers=max(1, workers)) as pool_exec:
        while len(pool["known"]) < want_known or len(pool["unseen"]) < want_unseen:
            missing = (want_known - len(pool["known"])) + (want_unseen - len(pool["unseen"]))
            batch = max(workers, int(missing * 1.5) + 4)
            jobs = [(next_seed + i, detail, predict, unseen_share) for i in range(batch)]
            next_seed += batch
            for photo, klass in pool_exec.map(_candidate, jobs, chunksize=4):
                limit = want_known if klass == "known" else want_unseen
                if len(pool[klass]) < limit:
                    pool[klass].append(photo)
            if next_seed - seed * 1_000_003 > 200 * (want_known + want_unseen + 10):
                raise RuntimeError("could not generate the photo mix; check --server-unseen-share")
    if relabel:
        pool["unseen"] = [pool["known"].pop() for _ in range(relabel)]
    return pool


def summarise(records: list[dict[str, Any]], poll_ms: list[float]) -> dict[str, Any]:
    """Counts and percentiles for a run's scan records."""
    outcomes: dict[str, int] = {}
    statuses: dict[str, int] = {}
    for rec in records:
        outcomes[rec["outcome"]] = outcomes.get(rec["outcome"], 0) + 1
        code = rec.get("error_status") or (
            rec.get("submit_status") if rec.get("submit_status") != 202 else None
        )
        if rec["outcome"] != "done":
            key = str(code) if code else rec["outcome"]
            statuses[key] = statuses.get(key, 0) + 1
    done = [r for r in records if r["outcome"] == "done"]
    accepted = [r["accepted_ms"] for r in records if r.get("accepted_ms") is not None]
    by_class: dict[str, Any] = {}
    for klass in PHOTO_CLASSES:
        rows = [r["total_ms"] / 1000.0 for r in done if r["planned_class"] == klass]
        if rows:
            by_class[klass] = spread_of(rows)
    by_path: dict[str, Any] = {}
    for path in sorted({r["server_path"] for r in done}):
        by_path[path] = spread_of([r["total_ms"] / 1000.0 for r in done if r["server_path"] == path])
    stage_rows: dict[str, list[float]] = {}
    for rec in done:
        for stage_id, ms in (rec.get("stage_ms") or {}).items():
            stage_rows.setdefault(stage_id, []).append(float(ms))
    first_facts = [r["first_facts_ms"] / 1000.0 for r in done if r.get("first_facts_ms") is not None]
    return {
        "scans": len(records),
        "outcomes": dict(sorted(outcomes.items())),
        "errors_by_status": dict(sorted(statuses.items())),
        "accepted_ms": spread_of(accepted),
        "total_s": spread_of([r["total_ms"] / 1000.0 for r in done]),
        "total_s_by_planned_class": by_class,
        "total_s_by_server_path": by_path,
        "first_facts_s": spread_of(first_facts),
        "server_stage_ms": {
            stage_id: spread_of(stage_rows[stage_id])
            for stage_id in STAGE_ORDER
            if stage_id in stage_rows
        },
        "poll_ms": spread_of(poll_ms),
        "poll_failures": sum(int(r.get("poll_failures") or 0) for r in records),
        "cost_usd": round(sum(int(r.get("cost_micro_usd") or 0) for r in records) / 1e6, 6),
    }


def _fmt(value: float | int | None, digits: int = 0) -> str:
    if value is None:
        return "-"
    return f"{value:.{digits}f}"


def _row(label: str, spread: dict[str, Any], digits: int) -> str:
    return (
        f"  {label:<28} n={spread['n']:<5} p50={_fmt(spread['p50'], digits):>8} "
        f"p95={_fmt(spread['p95'], digits):>8} p99={_fmt(spread['p99'], digits):>8} "
        f"max={_fmt(spread['max'], digits):>8}"
    )


def format_report(report: dict[str, Any]) -> str:
    """The run as plain text."""
    s = report["summary"]
    cfg = report["config"]
    lines = [
        f"== scan load run: {cfg['label']} ==",
        f"target {cfg['url']}  players {cfg['players']}  scans each {cfg['scans_per_player']}  "
        f"arrival {cfg['arrival']}  mix {cfg['mix_text']}",
        f"wall time {report['wall_s']:.1f} s  finished scans per second {report['done_per_s']:.2f}  "
        f"most scans in flight {report['peak_in_flight']}",
        "",
        f"outcomes: {s['outcomes']}",
        f"errors by status: {s['errors_by_status'] or 'none'}",
        "",
        "times",
        _row("accepted (ms)", s["accepted_ms"], 0),
        _row("first facts shown (s)", s["first_facts_s"], 2),
        _row("total, all finished (s)", s["total_s"], 2),
    ]
    for klass, spread in s["total_s_by_planned_class"].items():
        lines.append(_row(f"total, planned {klass} (s)", spread, 2))
    for path, spread in s["total_s_by_server_path"].items():
        lines.append(_row(f"total, server {path} (s)", spread, 2))
    lines.append("server stages (ms spent in each)")
    for stage_id, spread in s["server_stage_ms"].items():
        lines.append(_row(stage_id, spread, 0))
    lines.append(_row("poll answer (ms)", s["poll_ms"], 0))
    lines.append(f"  missed poll answers: {s['poll_failures']}")
    server = report.get("server") or {}
    if server.get("pid"):
        lines += [
            "",
            f"server process {server['pid']}: memory {server['rss_start_mb']:.0f} MB at start, "
            f"{server['rss_peak_mb']:.0f} MB peak, {server['rss_end_mb']:.0f} MB at end",
            f"  processor: {server['cpu_seconds']:.1f} s used over {report['wall_s']:.1f} s "
            f"(average {server['cpu_avg_pct']:.0f}% of one core, highest sample "
            f"{server['cpu_max_pct']:.0f}%)",
        ]
    else:
        lines += ["", "server process: not sampled"]
    lines.append(
        f"load tool: slowest event loop step {report['client_lag_max_ms']:.0f} ms over "
        f"{cfg['procs']} processes (large values mean the tool, not the server, was the limit)"
    )
    if (report.get("machine_slept_s") or 0.0) >= 1.0:
        lines.append(
            f"WARNING: this machine slept for {report['machine_slept_s']:.0f} s during the run. "
            "Throw this run away."
        )
    spend = report.get("spend") or {}
    if spend:
        lines.append(
            f"server cost ledger: {spend.get('before')} to {spend.get('after')} USD today; "
            f"cost reported in replies {s['cost_usd']} USD"
        )
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Running (talks to a server)
# ---------------------------------------------------------------------------


def _headers(player_id: str, token: str, keepalive: bool) -> dict[str, str]:
    headers = {
        "Content-Type": "image/webp",
        "x-player-id": player_id,
        "x-scale-cm-hint": "12.00",
        "x-sensor-depth-available": "false",
        "x-m1-rig-compat": "true",
        "x-scan-job": "true",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if not keepalive:
        headers["Connection"] = "close"
    return headers


async def _one_scan(
    client: Any,
    base_url: str,
    token: str,
    player_id: str,
    photo: bytes,
    opts: dict[str, Any],
    poll_ms: list[float],
    in_flight: list[int],
) -> dict[str, Any]:
    """Send one photo and poll its job to the end, the way the game does."""
    import httpx

    headers = _headers(player_id, token, opts["keepalive"])
    poll_headers = {k: v for k, v in headers.items() if k in ("Authorization", "Connection")}
    rec: dict[str, Any] = {
        "player": player_id,
        "photo_bytes": len(photo),
        "submit_status": 0,
        "accepted_ms": None,
        "outcome": "not_sent",
        "error_status": None,
        "error_detail": None,
        "first_facts_ms": None,
        "total_ms": None,
        "server_elapsed_ms": None,
        "stage_ms": {},
        "stages_seen": [],
        "server_path": "none",
        "polls": 0,
        "poll_failures": 0,
        "cost_micro_usd": 0,
    }
    t0 = time.perf_counter()
    in_flight[0] += 1
    in_flight[1] = max(in_flight[1], in_flight[0])
    try:
        try:
            resp = await client.post(
                f"{base_url}/v1/scans",
                content=photo,
                headers=headers,
                timeout=opts["submit_timeout"],
            )
        except httpx.HTTPError as exc:
            rec["outcome"] = "submit_failed"
            rec["error_detail"] = type(exc).__name__
            rec["total_ms"] = (time.perf_counter() - t0) * 1000.0
            return rec
        rec["submit_status"] = resp.status_code
        rec["accepted_ms"] = (time.perf_counter() - t0) * 1000.0
        if resp.status_code != 202:
            rec["outcome"] = "refused"
            rec["error_status"] = resp.status_code
            rec["error_detail"] = resp.text[:200]
            rec["total_ms"] = rec["accepted_ms"]
            return rec
        job_id = resp.json()["job_id"]
        misses = 0
        while True:
            await asyncio.sleep(opts["poll_interval"])
            if time.perf_counter() - t0 > opts["deadline"]:
                rec["outcome"] = "gave_up_waiting"
                break
            p0 = time.perf_counter()
            try:
                poll = await client.get(
                    f"{base_url}/v1/scans/jobs/{job_id}",
                    headers=poll_headers,
                    timeout=opts["poll_timeout"],
                )
                body = poll.json() if poll.status_code == 200 else None
            except (httpx.HTTPError, ValueError):
                poll, body = None, None
            poll_ms.append((time.perf_counter() - p0) * 1000.0)
            rec["polls"] += 1
            if body is None:
                misses += 1
                rec["poll_failures"] += 1
                if poll is not None and poll.status_code == 404:
                    rec["outcome"] = "job_gone"
                    rec["error_status"] = 404
                    break
                if misses >= opts["max_poll_failures"]:
                    rec["outcome"] = "lost_contact"
                    break
                continue
            misses = 0
            if rec["first_facts_ms"] is None and body.get("seen"):
                rec["first_facts_ms"] = (time.perf_counter() - t0) * 1000.0
            if body.get("status") == "running":
                continue
            rec["server_elapsed_ms"] = body.get("elapsed_ms")
            stages = body.get("stages") or []
            rec["stage_ms"] = stage_durations(stages)
            rec["stages_seen"] = [s.get("id") for s in stages]
            if body.get("status") == "done":
                rec["outcome"] = "done"
                rec["server_path"] = classify_server_path(body.get("result"))
                rec["cost_micro_usd"] = scan_cost_micro_usd(body.get("result"))
            else:
                error = body.get("error") or {}
                rec["outcome"] = "failed"
                rec["error_status"] = error.get("status_code")
                rec["error_detail"] = str(error.get("detail"))[:200]
            break
        rec["total_ms"] = (time.perf_counter() - t0) * 1000.0
        return rec
    finally:
        in_flight[0] -= 1


async def _lag_probe(samples: list[float], stop: asyncio.Event) -> None:
    while not stop.is_set():
        t0 = time.perf_counter()
        await asyncio.sleep(0.05)
        samples.append(max(0.0, (time.perf_counter() - t0 - 0.05) * 1000.0))


async def _player(
    client: Any,
    plan: dict[str, Any],
    opts: dict[str, Any],
    start_at: float,
    poll_ms: list[float],
    in_flight: list[int],
) -> list[dict[str, Any]]:
    await asyncio.sleep(max(0.0, start_at + plan["offset_s"] - time.time()))
    records = []
    for index, shot in enumerate(plan["shots"]):
        if index:
            await asyncio.sleep(opts["think_seconds"])
        rec = await _one_scan(
            client, opts["url"], opts["token"], plan["player_id"], shot["photo"], opts, poll_ms, in_flight
        )
        rec.update(
            planned_class=shot["klass"], scan_index=index, start_offset_s=round(plan["offset_s"], 3)
        )
        records.append(rec)
    return records


async def _run_players(plans: list[dict[str, Any]], opts: dict[str, Any], start_at: float) -> dict[str, Any]:
    import httpx

    poll_ms: list[float] = []
    lag: list[float] = []
    in_flight = [0, 0]
    stop = asyncio.Event()
    limits = httpx.Limits(max_connections=None, max_keepalive_connections=None)
    async with httpx.AsyncClient(limits=limits, verify=False) as client:
        probe = asyncio.create_task(_lag_probe(lag, stop))
        groups = await asyncio.gather(
            *(_player(client, plan, opts, start_at, poll_ms, in_flight) for plan in plans)
        )
        stop.set()
        await probe
    return {
        "records": [rec for group in groups for rec in group],
        "poll_ms": poll_ms,
        "lag_max_ms": max(lag) if lag else 0.0,
        "peak_in_flight": in_flight[1],
    }


def _worker(payload: tuple[list[dict[str, Any]], dict[str, Any], float]) -> dict[str, Any]:
    plans, opts, start_at = payload
    return asyncio.run(_run_players(plans, opts, start_at))


class ServerSampler:
    """Reads the server process's memory and processor use once a second with `ps`."""

    def __init__(self, pid: int | None, interval_s: float = 1.0) -> None:
        self.pid = pid
        self._interval_s = interval_s
        self._samples: list[tuple[int, float]] = []
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None
        self._cpu_start: float | None = None
        self._cpu_end: float | None = None
        self._began: float | None = None

    @staticmethod
    def find_listener(port: int) -> int | None:
        try:
            out = subprocess.run(
                ["lsof", "-nP", f"-iTCP:{port}", "-sTCP:LISTEN", "-t"],
                capture_output=True,
                text=True,
                timeout=5,
            ).stdout
        except (OSError, subprocess.SubprocessError):
            return None
        for line in out.split():
            if line.isdigit():
                return int(line)
        return None

    def _ps(self, columns: str) -> str:
        try:
            return subprocess.run(
                ["ps", "-o", columns, "-p", str(self.pid)], capture_output=True, text=True, timeout=5
            ).stdout
        except (OSError, subprocess.SubprocessError):
            return ""

    def _loop(self, start_at: float) -> None:
        if self._stop.wait(max(0.0, start_at - time.time())):
            return
        self._began = time.time()
        self._cpu_start = parse_cputime_seconds(self._ps("cputime="))
        first = parse_ps_sample(self._ps("rss=,pcpu="))
        if first is not None:
            self._samples.append(first)
        while not self._stop.wait(self._interval_s):
            sample = parse_ps_sample(self._ps("rss=,pcpu="))
            if sample is not None:
                self._samples.append(sample)

    def start(self, start_at: float) -> None:
        """Begin sampling at the wall clock time the players start."""
        if self.pid is None:
            return
        self._thread = threading.Thread(target=self._loop, args=(start_at,), daemon=True)
        self._thread.start()

    def stop(self) -> dict[str, Any]:
        if self.pid is None:
            return {}
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=5)
        wall_s = max(0.001, time.time() - (self._began or time.time()))
        self._cpu_end = parse_cputime_seconds(self._ps("cputime="))
        last = parse_ps_sample(self._ps("rss=,pcpu="))
        if last is not None:
            self._samples.append(last)
        if not self._samples:
            return {}
        rss = [kb / 1024.0 for kb, _ in self._samples]
        cpu_seconds = (
            self._cpu_end - self._cpu_start
            if self._cpu_start is not None and self._cpu_end is not None
            else 0.0
        )
        return {
            "pid": self.pid,
            "rss_start_mb": rss[0],
            "rss_peak_mb": max(rss),
            "rss_end_mb": rss[-1],
            "cpu_seconds": cpu_seconds,
            "cpu_avg_pct": 100.0 * cpu_seconds / wall_s,
            "cpu_max_pct": max(pct for _, pct in self._samples),
            "samples": len(self._samples),
        }


def _get_json(url: str, token: str) -> dict[str, Any] | None:
    import httpx

    try:
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        resp = httpx.get(url, headers=headers, timeout=10.0)
        return resp.json() if resp.status_code == 200 else None
    except (httpx.HTTPError, ValueError):
        return None


def player_id_for(prefix: str, run_id: str, number: int, *, shared: bool) -> str:
    """A player's id. With `shared` everyone gets the same one, which is what a room of game
    clients that all send the built-in default id looks like to the server."""
    return f"{prefix}{run_id}_shared" if shared else f"{prefix}{run_id}_{number:04d}"


def resolve_seed(seed: int, now: float) -> int:
    """The photo set for a run: the one asked for, or a new one for every second of the clock.

    The server remembers every photo it has read. A run that sent the same photos as an earlier
    run would be answered from that memory and would measure nothing.
    """
    return seed if seed > 0 else 1 + int(now) % 1_000_000


def photos_needed(classes: list[str], repeat_pool: int) -> tuple[dict[str, int], int]:
    """New photos a run needs of each kind, and how many known ones are sent before the clock starts.

    The early ones exist only so a repeat has something to repeat. A run without repeats asks for
    none, so a server on which every photo is an unseen kind can still be loaded.
    """
    repeats = classes.count("repeat")
    seed_count = min(max(1, repeat_pool), repeats) if repeats else 0
    need = {"known": classes.count("known") + seed_count, "unseen": classes.count("unseen")}
    return need, seed_count


def build_plans(args: argparse.Namespace, run_id: str) -> tuple[list[dict[str, Any]], list[bytes]]:
    """Every player's start time and photos, plus the photos to send before the clock starts."""
    rng = random.Random(args.seed)
    mix = parse_mix(args.mix)
    total = args.players * args.scans_per_player
    classes = plan_classes(total, mix, rng)
    offsets = arrival_offsets(
        args.arrival,
        args.players,
        rate=args.rate,
        ramp_seconds=args.ramp_seconds,
        burst_seconds=args.burst_seconds,
    )
    need, seed_count = photos_needed(classes, args.repeat_pool)
    pool = build_photo_pool(
        need,
        seed=args.seed,
        detail=args.photo_detail,
        predict=args.predict,
        unseen_share=args.server_unseen_share,
        workers=args.photo_workers,
    )
    seeds = [pool["known"].pop() for _ in range(seed_count)]
    plans: list[dict[str, Any]] = []
    cursor = 0
    for number in range(args.players):
        shots: list[dict[str, Any]] = []
        for index in range(args.scans_per_player):
            klass = classes[cursor]
            cursor += 1
            if klass == "repeat" and index > 0:
                photo = shots[0]["photo"]  # the player's own earlier photo
            elif klass == "repeat":
                photo = seeds[rng.randrange(len(seeds))]  # a photo someone else sent earlier
            else:
                photo = pool[klass].pop()
            shots.append({"klass": klass, "photo": photo})
        plans.append(
            {
                "player_id": player_id_for(args.player_prefix, run_id, number, shared=args.one_player_id),
                "offset_s": offsets[number],
                "shots": shots,
            }
        )
    return plans, seeds


def run(args: argparse.Namespace) -> dict[str, Any]:
    token = args.token or os.environ.get("SCANMON_LAN_TOKEN", "")
    url = args.url.rstrip("/")
    run_id = args.run_id or f"{int(time.time()) % 1_000_000:06d}"
    args.seed = resolve_seed(args.seed, time.time())
    print(f"generating photos for {args.players * args.scans_per_player} scans ...", flush=True)
    plans, seeds = build_plans(args, run_id)
    sizes = [len(shot["photo"]) for plan in plans for shot in plan["shots"]]
    opts = {
        "url": url,
        "token": token,
        "keepalive": not args.no_keepalive,
        "poll_interval": args.poll_interval,
        "poll_timeout": args.poll_timeout,
        "submit_timeout": args.submit_timeout,
        "deadline": args.deadline,
        "max_poll_failures": args.max_poll_failures,
        "think_seconds": args.think_seconds,
    }

    health_before = _get_json(f"{url}/health", token)
    if health_before is None:
        raise SystemExit(f"no answer from {url}/health; is the server running?")

    if seeds:
        print(f"sending {len(seeds)} photos first so repeats have something to repeat ...", flush=True)
        warm = [
            {"player_id": f"{args.player_prefix}{run_id}_seed{i:02d}", "offset_s": 0.0, "shots": [{"klass": "known", "photo": photo}]}
            for i, photo in enumerate(seeds)
        ]
        warmed = asyncio.run(_run_players(warm, opts, time.time()))
        bad = [r for r in warmed["records"] if r["outcome"] != "done"]
        if bad:
            raise SystemExit(f"warm up failed: {bad[0]['outcome']} {bad[0]['error_status']} {bad[0]['error_detail']}")

    port = urlsplit(url).port or 80
    pid = args.server_pid or (ServerSampler.find_listener(port) if is_local_target(url) else None)
    sampler = ServerSampler(pid)

    procs = max(1, min(args.procs, len(plans)))
    shares: list[list[dict[str, Any]]] = [plans[i::procs] for i in range(procs)]
    start_at = time.time() + 1.5 + 0.2 * procs
    sampler.start(start_at)
    clock_wall, clock_awake = time.time(), time.monotonic()
    print(f"starting {len(plans)} players over {procs} processes ...", flush=True)
    with concurrent.futures.ProcessPoolExecutor(max_workers=procs) as pool_exec:
        parts = list(pool_exec.map(_worker, [(share, opts, start_at) for share in shares]))
    wall_s = max(0.001, time.time() - start_at)
    # The wall clock keeps running while a laptop sleeps and the monotonic clock does not.
    slept_s = max(0.0, (time.time() - clock_wall) - (time.monotonic() - clock_awake))
    server = sampler.stop()
    health_after = _get_json(f"{url}/health", token)

    records = [rec for part in parts for rec in part["records"]]
    poll_ms = [ms for part in parts for ms in part["poll_ms"]]
    summary = summarise(records, poll_ms)
    done = summary["outcomes"].get("done", 0)
    return {
        "config": {
            "label": args.label,
            "url": url,
            "players": args.players,
            "scans_per_player": args.scans_per_player,
            "arrival": args.arrival
            + (f" rate={args.rate}/s" if args.arrival == "steady" else "")
            + (f" over {args.ramp_seconds}s" if args.arrival == "ramp" else "")
            + (f" over {args.burst_seconds}s" if args.arrival == "burst" and args.burst_seconds else ""),
            "mix_text": args.mix,
            "predict": args.predict,
            "server_unseen_share": args.server_unseen_share,
            "procs": procs,
            "keepalive": not args.no_keepalive,
            "poll_interval": args.poll_interval,
            "photo_bytes_mean": int(sum(sizes) / len(sizes)) if sizes else 0,
            "photo_bytes_max": max(sizes) if sizes else 0,
            "seed": args.seed,
            "run_id": run_id,
        },
        "wall_s": wall_s,
        "machine_slept_s": round(slept_s, 1),
        "done_per_s": done / wall_s,
        "peak_in_flight": sum(part["peak_in_flight"] for part in parts),
        "client_lag_max_ms": max(part["lag_max_ms"] for part in parts),
        "server": server,
        "provider": (health_before or {}).get("provider"),
        "spend": {
            "before": (health_before or {}).get("today_spend_usd"),
            "after": (health_after or {}).get("today_spend_usd"),
            "budget": (health_before or {}).get("daily_budget_usd"),
        },
        "summary": summary,
        "records": records,
    }


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="Load test for SCANMON scans (generated photos only).")
    p.add_argument("--url", default="http://127.0.0.1:8791", help="server base URL")
    p.add_argument("--allow-remote", action="store_true", help="allow a target that is not this machine")
    p.add_argument("--token", default="", help="LAN bearer token (default: SCANMON_LAN_TOKEN)")
    p.add_argument("--players", type=int, default=20)
    p.add_argument("--scans-per-player", type=int, default=1)
    p.add_argument("--think-seconds", type=float, default=5.0, help="pause between one player's scans")
    p.add_argument("--arrival", choices=("burst", "steady", "ramp"), default="burst")
    p.add_argument("--burst-seconds", type=float, default=0.0, help="spread a burst over this long")
    p.add_argument("--rate", type=float, default=1.0, help="players a second for a steady arrival")
    p.add_argument("--ramp-seconds", type=float, default=60.0, help="length of a ramp")
    p.add_argument("--mix", default="known=1", help="for example repeat=0.1,known=0.7,unseen=0.2")
    p.add_argument("--predict", choices=("off", "fixture", "stub"), default="off", help="which provider decides what an unseen kind is")
    p.add_argument("--server-unseen-share", type=float, default=0.0, help="the unseen share the provider was started with")
    p.add_argument("--repeat-pool", type=int, default=8, help="photos sent before the clock starts, for repeats")
    p.add_argument("--photo-detail", type=float, default=0.12, help="grain strength 0 to 1; 0.12 gives about 100 KB, 0.35 about 215 KB")
    p.add_argument("--photo-workers", type=int, default=min(8, os.cpu_count() or 2))
    p.add_argument("--procs", type=int, default=min(6, max(1, (os.cpu_count() or 2) // 2)), help="load processes")
    p.add_argument("--poll-interval", type=float, default=GAME_POLL_INTERVAL_S)
    p.add_argument("--poll-timeout", type=float, default=GAME_POLL_TIMEOUT_S)
    p.add_argument("--submit-timeout", type=float, default=GAME_SUBMIT_TIMEOUT_S)
    p.add_argument("--deadline", type=float, default=GAME_SCAN_DEADLINE_S, help="seconds before a player gives up")
    p.add_argument("--max-poll-failures", type=int, default=GAME_MAX_POLL_FAILURES)
    p.add_argument("--no-keepalive", action="store_true", help="open a new connection for every request")
    p.add_argument("--player-prefix", default="load_")
    p.add_argument(
        "--one-player-id",
        action="store_true",
        help="every player sends the same player id (the per-player daily cap is then shared)",
    )
    p.add_argument("--run-id", default="", help="reuse player ids from an earlier run (daily cap tests)")
    p.add_argument("--server-pid", type=int, default=0, help="server process id (default: whoever listens on the port)")
    p.add_argument(
        "--seed",
        type=int,
        default=0,
        help="photo set to generate; 0 (default) makes new photos every run, so an earlier run's "
        "photos are not answered from the server's cache",
    )
    p.add_argument("--label", default="run")
    p.add_argument("--out", default="", help="write the full result as JSON here")
    return p


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    if not is_local_target(args.url) and not args.allow_remote:
        print(
            f"refusing {args.url}: not this machine. Pass --allow-remote if you own that server.",
            file=sys.stderr,
        )
        return 2
    if args.players < 1 or args.scans_per_player < 1:
        print("--players and --scans-per-player must be at least 1", file=sys.stderr)
        return 2
    try:
        parse_mix(args.mix)
        arrival_offsets(
            args.arrival, 1, rate=args.rate, ramp_seconds=args.ramp_seconds, burst_seconds=args.burst_seconds
        )
    except ValueError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    report = run(args)
    print()
    print(format_report(report))
    if args.out:
        out_path = Path(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(report, indent=1, sort_keys=True))
        print(f"\nfull result: {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
