#!/usr/bin/env python3
"""Time the new-species path of a running SCANMON server, one scan after another.

It is a client: it posts photos to `POST /v1/scans` the way the game does (a polled scan job)
and reads the stage log and the timing marks the server keeps on each job. Nothing is read
from the server's files and no model is called from here.

A run counts only when the server has never seen that kind of object, so pass photos of
objects that are not in the species index yet. A photo of a known kind still gets a row; it
is marked as not a new species.

Money: a new species costs about $0.12 (one species design call) plus about $0.002 (the photo
reading). Against a server that can reach the real model the script prints the plan and the
cost and stops unless `--paid` is given.

    uv run python scripts/measure_new_species.py --url http://127.0.0.1:8080 \
        --photo ~/Pictures/stapler.jpg --photo ~/Pictures/kettle.jpg --paid

`--drawn N` uses N drawn shapes instead of photos. That checks the plumbing against a server
with a stand-in model; a real model reads every drawn shape as the same kind of thing.
"""

from __future__ import annotations

import argparse
import asyncio
import io
import ipaddress
import os
import statistics
import sys
import time
import uuid
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

import httpx
from PIL import Image, ImageColor, ImageDraw, ImageOps

PHOTO_DIM = 784
MAX_UPLOAD_BYTES = 262_144
# Measured once on the live server: $0.124 for the design call of one new species.
EXPECTED_NEW_SPECIES_USD = 0.125
# One photo reading by the vision model, with its prompt cached.
EXPECTED_VISION_USD = 0.002
TOKEN_ENV = "SCANMON_LAN_TOKEN"

EXIT_OK = 0
EXIT_FAILED_RUNS = 1
EXIT_NEEDS_PAID = 2
EXIT_CANNOT_RUN = 3


def prepare_photo(path: Path) -> bytes:
    """A photo file as the game sends it: centre square, 784 x 784, JPEG at or under 256 KiB."""
    with Image.open(path) as raw:
        img = ImageOps.exif_transpose(raw).convert("RGB")
    side = min(img.size)
    left = (img.width - side) // 2
    top = (img.height - side) // 2
    img = img.crop((left, top, left + side, top + side)).resize(
        (PHOTO_DIM, PHOTO_DIM), Image.Resampling.LANCZOS
    )
    return _encode_jpeg(img)


def _encode_jpeg(img: Image.Image) -> bytes:
    for quality in (88, 80, 72, 64, 56, 48, 40):
        buf = io.BytesIO()
        img.save(buf, format="JPEG", quality=quality)
        if buf.tell() <= MAX_UPLOAD_BYTES:
            return buf.getvalue()
    raise ValueError("photo does not fit in 256 KiB even at the lowest quality")


def drawn_photo(index: int) -> bytes:
    """A drawn shape, different for every index, for plumbing checks without a camera."""
    hue = (index * 67) % 360
    body = ImageColor.getrgb(f"hsl({hue}, 70%, 55%)")
    img = Image.new("RGB", (PHOTO_DIM, PHOTO_DIM), (126, 128, 131))
    draw = ImageDraw.Draw(img)
    inset = 150 + (index * 23) % 90
    draw.rounded_rectangle(
        [inset, 170, PHOTO_DIM - inset, 640], radius=30 + (index * 17) % 90, fill=body
    )
    for k in range(1 + index % 5):
        y = 220 + k * 70
        draw.rectangle([inset + 30, y, PHOTO_DIM - inset - 30, y + 18], fill=(238, 240, 244))
    draw.ellipse([330, 60 + (index * 11) % 60, 450, 180 + (index * 11) % 60], fill=body)
    return _encode_jpeg(img)


def auth_headers(token: str | None) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"} if token else {}


async def fetch_health(client: httpx.AsyncClient) -> dict[str, Any]:
    resp = await client.get("/health")
    resp.raise_for_status()
    return resp.json()


def is_local_url(url: str) -> bool:
    """Whether the server is on this machine: `localhost` or a loopback address, nothing else."""
    try:
        host = urlsplit(url).hostname
    except ValueError:
        return False
    if not host:
        return False
    if host.lower() == "localhost":
        return True
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return False


def remote_refusal(url: str, allow_remote: bool) -> str | None:
    """Why this URL is not used, or None when it may be. Checked before anything is sent."""
    if allow_remote or is_local_url(url):
        return None
    return (
        f"{url} is not on this machine. The room token and the photos would be sent to it, "
        "and its model calls may be billed. Nothing was sent. Run again with --allow-remote "
        "if that server is the one you mean."
    )


def server_client(url: str) -> httpx.AsyncClient:
    """The one way these tools talk to a server: straight to `url`, nowhere else.

    Proxy settings in the environment are ignored (a proxy would be handed the room token and
    the photos, and could answer "not billed" in the server's place), and a redirect to
    another address is not followed.
    """
    return httpx.AsyncClient(base_url=url, timeout=30.0, trust_env=False, follow_redirects=False)


def unreachable(url: str, exc: Exception) -> str:
    return f"Cannot reach the server at {url}: {exc}. Nothing was sent."


def paid_gate(
    health: dict[str, Any], *, calls: int, usd_each: float, paid: bool, what: str
) -> tuple[bool, str]:
    """Whether the run may start, and the plan and cost to print either way.

    A server is taken as billed unless it plainly says `model_calls_billed: false`: one that
    says nothing, or says null, could be the real thing.
    """
    billed = health.get("model_calls_billed") is not False
    total = calls * usd_each
    left = float(health.get("daily_budget_usd", 0.0)) - float(health.get("today_spend_usd", 0.0))
    lines = [
        f"Plan: {calls} {what}, about ${usd_each:.3f} each, about ${total:.2f} in all.",
        f"Server: vision {health.get('provider')} ({health.get('model_id')}), species design "
        f"{'on' if (health.get('species_design') or {}).get('enabled') else 'off'}, "
        f"calls {'billed to the real model' if billed else 'not billed (stand-in or fixture)'}.",
        f"Server budget left today: ${left:.2f}.",
    ]
    design = health.get("species_design") or {}
    if design.get("enabled"):
        knobs = design.get("settings") or {}
        lines.insert(
            2,
            f"Species design: {design.get('model_id')}, effort {knobs.get('effort', 'default')}, "
            f"speed {knobs.get('speed', 'standard')}, thinking {knobs.get('thinking', 'default')}, "
            f"prompt cache {knobs.get('cache_ttl', '5m')}, early body start "
            f"{'on' if design.get('early_body_build') else 'off'}.",
        )
    if billed and total > left:
        lines.append(
            "The budget left is smaller than this plan: once it is spent the server stops "
            "designing species. Raise SCANMON_DAILY_BUDGET_USD on the server first."
        )
    if billed and not paid:
        lines.append("Nothing was sent. This costs real money: run again with --paid to go ahead.")
        return False, "\n".join(lines)
    return True, "\n".join(lines)


def _stage_at(job: dict[str, Any], stage_id: str) -> int | None:
    for stage in job.get("stages") or []:
        if stage.get("id") == stage_id:
            return int(stage["at_ms"])
    return None


def _span(marks: dict[str, Any], start: str, end: str) -> int | None:
    if start in marks and end in marks:
        return int(marks[end]) - int(marks[start])
    return None


def row_from_job(label: str, job: dict[str, Any], *, wall_ms: int) -> dict[str, Any]:
    """One table row from a finished job: where the time of this scan went."""
    marks = job.get("timing") or {}
    result = job.get("result") or {}
    blueprint = result.get("blueprint") or {}
    looking = _stage_at(job, "looking")
    seen = _stage_at(job, "seen")
    done = _stage_at(job, "done")
    vision_meta = result.get("provider_meta") or {}
    design_meta = result.get("genesis_meta") or {}
    cost_micro = int(vision_meta.get("cost_micro_usd") or 0) + int(
        design_meta.get("cost_micro_usd") or 0
    )
    error = job.get("error")
    return {
        "label": label,
        "status": job.get("status"),
        "error": None if error is None else f"{error.get('status_code')}: {error.get('detail')}",
        "branch": result.get("growth_branch") or result.get("encounter_mode"),
        "new_species": result.get("growth_branch") == "FIRST_DISCOVERY_GENESIS",
        "species_id": blueprint.get("species_id"),
        "display_name": blueprint.get("display_name"),
        "creature_ms": done if done is not None else job.get("elapsed_ms"),
        "wall_ms": wall_ms,
        "vision_ms": (seen - looking) if seen is not None and looking is not None else None,
        "preview_ms": marks.get("species_preview"),
        "named_ms": marks.get("species_named"),
        "first_byte_ms": _span(marks, "design_sent", "design_first_byte"),
        "thinking_ms": _span(marks, "design_sent", "design_first_text"),
        "name_ms": _span(marks, "design_sent", "design_name"),
        "body_spec_ms": _span(marks, "design_sent", "design_body_spec"),
        "design_ms": _span(marks, "design_sent", "design_done"),
        "body_build_ms": _span(marks, "body_start", "body_done"),
        # How long before the design reply was whole Blender began (early body start only).
        "body_head_start_ms": (
            int(marks["design_done"]) - int(marks["body_start"])
            if "design_done" in marks
            and "body_start" in marks
            and int(marks["body_start"]) < int(marks["design_done"])
            else None
        ),
        "body_after_creature_ms": (
            int(marks["body_done"]) - done if "body_done" in marks and done is not None else None
        ),
        "body_failed": "body_failed" in marks,
        "design_output_tokens": design_meta.get("output_tokens"),
        "cost_usd": round(cost_micro / 1_000_000, 4),
    }


async def scan_once(
    client: httpx.AsyncClient,
    photo: bytes,
    *,
    label: str,
    player_id: str,
    token: str | None = None,
    poll_s: float = 0.1,
    timeout_s: float = 240.0,
    body_wait_s: float = 120.0,
    form: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Post one photo as a polled scan and wait for the creature, then for its body.

    `form` sends the picture as a form upload with these extra fields beside it.
    """
    headers = {
        "X-Player-Id": player_id,
        "X-Scan-Job": "true",
        **auth_headers(token),
    }
    t0 = time.perf_counter()
    if form is None:
        started = await client.post(
            "/v1/scans", content=photo, headers={"Content-Type": "image/jpeg", **headers}
        )
    else:
        started = await client.post(
            "/v1/scans",
            files={"file": ("picture.jpg", photo, "image/jpeg")},
            data=form,
            headers=headers,
        )
    if started.status_code != 202:
        return {
            "label": label,
            "status": "refused",
            "error": f"{started.status_code}: {started.text[:200]}",
            "new_species": False,
        }
    job_id = started.json()["job_id"]
    job: dict[str, Any] = started.json()
    wall_ms = 0
    while time.perf_counter() - t0 < timeout_s:
        await asyncio.sleep(poll_s)
        job = (await client.get(f"/v1/scans/jobs/{job_id}", headers=auth_headers(token))).json()
        if job.get("status") != "running":
            wall_ms = int((time.perf_counter() - t0) * 1000)
            break
    else:
        return {"label": label, "status": "timeout", "error": f"no creature in {timeout_s:.0f} s",
                "new_species": False}  # fmt: skip

    result = job.get("result") or {}
    if job.get("status") == "done" and result.get("shell_maturation_status") == "maturing":
        # The body is built after the creature is returned; its marks land on the same job.
        t_body = time.perf_counter()
        while time.perf_counter() - t_body < body_wait_s:
            marks = job.get("timing") or {}
            if "body_done" in marks or "body_failed" in marks:
                break
            await asyncio.sleep(poll_s)
            job = (
                await client.get(f"/v1/scans/jobs/{job_id}", headers=auth_headers(token))
            ).json()
    return row_from_job(label, job, wall_ms=wall_ms)


COLUMNS: tuple[tuple[str, str], ...] = (
    ("photo", "label"),
    ("path", "branch"),
    ("species", "display_name"),
    ("creature", "creature_ms"),
    ("vision", "vision_ms"),
    ("preview", "preview_ms"),
    ("named", "named_ms"),
    ("1st byte", "first_byte_ms"),
    ("thinking", "thinking_ms"),
    ("name", "name_ms"),
    ("body spec", "body_spec_ms"),
    ("design", "design_ms"),
    ("body build", "body_build_ms"),
    ("head start", "body_head_start_ms"),
    ("body after", "body_after_creature_ms"),
    ("out tok", "design_output_tokens"),
    ("cost $", "cost_usd"),
)
SHORT_BRANCH = {
    "FIRST_DISCOVERY_GENESIS": "new species",
    "CORE_SPECIES_MATCH": "known",
    "MATERIAL_FORM_VARIANT": "known, new material",
    "RE_ENCOUNTER": "same photo again",
}


def _cell(row: dict[str, Any], key: str) -> str:
    value = row.get(key)
    if key == "branch":
        if row.get("status") != "done":
            return str(row.get("status"))
        return SHORT_BRANCH.get(str(value), str(value))
    if value is None:
        return "-"
    if key == "cost_usd":
        return f"{float(value):.4f}"
    return str(value)


def format_table(rows: list[dict[str, Any]]) -> str:
    """The rows as a plain text table. Times are milliseconds."""
    cells = [[head for head, _ in COLUMNS]] + [[_cell(r, key) for _, key in COLUMNS] for r in rows]
    widths = [max(len(line[i]) for line in cells) for i in range(len(COLUMNS))]
    out = ["  ".join(c.ljust(w) for c, w in zip(line, widths)).rstrip() for line in cells]
    out.insert(1, "  ".join("-" * w for w in widths))
    return "\n".join(out)


LEGEND = """Times are milliseconds.
creature    photo received by the server to creature ready (what the player waits for)
vision      the photo reading
preview     photo received to the first species_preview (known kind or new, decided)
named       photo received to the species id and name being in species_preview
1st byte, thinking, name, body spec, design
            from the species design request being sent: first byte back, first word of the
            reply (the model has stopped thinking), name whole, body spec whole, reply whole
body build  from Blender starting on the body to the body being saved
head start  how long before the design reply was whole Blender began (early body start on)
body after  how long after the creature was ready its own body arrived"""


def summarize(rows: list[dict[str, Any]]) -> str:
    fresh = [r for r in rows if r.get("new_species")]
    lines = [f"{len(fresh)} of {len(rows)} scans made a new species."]
    for name, key in (
        ("creature", "creature_ms"),
        ("named", "named_ms"),
        ("design", "design_ms"),
        ("thinking", "thinking_ms"),
        ("name", "name_ms"),
        ("body spec", "body_spec_ms"),
        ("body after", "body_after_creature_ms"),
    ):
        values = [int(r[key]) for r in fresh if r.get(key) is not None]
        if values:
            lines.append(
                f"  {name}: median {int(statistics.median(values))} ms, "
                f"min {min(values)}, max {max(values)} (n={len(values)})"
            )
    spent = sum(float(r.get("cost_usd") or 0.0) for r in rows)
    lines.append(f"  model cost of these scans, as the server metered it: ${spent:.4f}")
    others = [r for r in rows if not r.get("new_species")]
    for r in others:
        why = r.get("error") or _cell(r, "branch")
        lines.append(f"  not a new species: {r.get('label')} ({why})")
    return "\n".join(lines)


def _parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--url", default="http://127.0.0.1:8080", help="the running server (default: the launcher's port, 8080)")
    parser.add_argument(
        "--token", default=os.getenv(TOKEN_ENV), help=f"the room token (default: ${TOKEN_ENV})"
    )
    parser.add_argument(
        "--photo", action="append", default=[], type=Path, help="a photo of an unseen kind"
    )
    parser.add_argument("--drawn", type=int, default=0, help="use N drawn shapes (plumbing only)")
    parser.add_argument("--paid", action="store_true", help="go ahead although it costs money")
    parser.add_argument(
        "--allow-remote", action="store_true", help="use a server that is not on this machine"
    )
    parser.add_argument("--dry-run", action="store_true", help="print the plan and cost, send nothing")
    parser.add_argument("--timeout", type=float, default=240.0, help="seconds to wait for a creature")
    parser.add_argument("--body-wait", type=float, default=120.0, help="seconds to wait for a body")
    return parser.parse_args(argv)


async def main_async(argv: list[str]) -> int:
    args = _parse_args(argv)
    photos: list[tuple[str, bytes]] = [(p.name, prepare_photo(p.expanduser())) for p in args.photo]
    photos += [(f"drawn_{i + 1}", drawn_photo(i)) for i in range(args.drawn)]
    if not photos:
        print("Give at least one --photo, or --drawn N for a plumbing check.", file=sys.stderr)
        return EXIT_CANNOT_RUN
    refusal = remote_refusal(args.url, args.allow_remote)
    if refusal is not None:
        print(refusal)
        return EXIT_CANNOT_RUN

    async with server_client(args.url) as client:
        try:
            health = await fetch_health(client)
        except httpx.TransportError as exc:
            print(unreachable(args.url, exc))
            return EXIT_CANNOT_RUN
        ok, plan = paid_gate(
            health,
            calls=len(photos),
            usd_each=EXPECTED_NEW_SPECIES_USD + EXPECTED_VISION_USD,
            paid=args.paid,
            what="new-species scans",
        )
        print(plan)
        if not (health.get("species_design") or {}).get("enabled"):
            print(
                "This server designs no species (fixture mode, no key, or SCANMON_GENESIS off), "
                "so the new-species path cannot run on it."
            )
            return EXIT_CANNOT_RUN
        if args.dry_run:
            return EXIT_OK
        if not ok:
            return EXIT_NEEDS_PAID

        run_id = uuid.uuid4().hex[:8]
        rows: list[dict[str, Any]] = []
        for index, (label, photo) in enumerate(photos):
            row = await scan_once(
                client,
                photo,
                label=label,
                player_id=f"measure_{run_id}_{index + 1}",
                token=args.token,
                timeout_s=args.timeout,
                body_wait_s=args.body_wait,
            )
            rows.append(row)
            print(f"[{index + 1}/{len(photos)}] {label}: {_cell(row, 'branch')}", flush=True)

    print()
    print(format_table(rows))
    print()
    print(LEGEND)
    print()
    print(summarize(rows))
    return EXIT_OK if all(r.get("status") == "done" for r in rows) else EXIT_FAILED_RUNS


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main_async(sys.argv[1:])))
