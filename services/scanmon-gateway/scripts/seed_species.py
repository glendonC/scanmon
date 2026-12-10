#!/usr/bin/env python3
"""Make the species for everyday objects before an event, so a guest's first scan of one is fast.

It is a client of a running SCANMON server: it posts one photo per object to `POST /v1/scans`,
exactly as the game does. The species a photo makes is therefore the species a guest's scan of
that kind of object will match: the same vision model reads the photo, names the kind and picks
the materials, and the same species design call designs it. Nothing is written past the server.

Why photos and not a typed description: the kind key, the dominant material and the shape tags
all come from the vision model's reading of a real photo, and a later scan matches on exactly
those. A description would have a person guess them, and the species could sit in the index
under a key or material no real scan arrives at.

Photos: one folder. `phone.jpg` seeds the object "phone". Any `phone-<anything>.jpg` is a check
photo: another photo of the same kind of object (another phone, another angle) that must come
back as a known kind. Use an underscore inside an object name (`water_bottle.jpg`).
JPEG, PNG or WebP; an iPhone HEIC photo has to be exported as JPEG first.

    uv run python scripts/seed_species.py --url http://127.0.0.1:8080 --token <room token> \
        --photos ~/Pictures/scanmon-seed --dry-run
    uv run python scripts/seed_species.py --url http://127.0.0.1:8080 --token <room token> \
        --photos ~/Pictures/scanmon-seed --paid

Money: about $0.127 for an object the index has never held (one species design call and one
photo reading), about $0.002 for an object that is already known and for a check photo that
matches. A check photo the model reads as another kind makes that other species and costs
$0.127. `--dry-run` prints the plan and the worst-case cost and sends no photo. Without
`--paid` nothing is sent to a server that can reach the real model.

Every seeding scan is timed like `measure_new_species.py` does, so a seeding run is also the
measurement of the new-species path.
"""

from __future__ import annotations

import argparse
import asyncio
import os
import sys
from pathlib import Path
from typing import Any

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parent))

import measure_new_species as measure  # noqa: E402

DEFAULT_OBJECTS: tuple[str, ...] = (
    "phone",
    "laptop",
    "water_bottle",
    "badge",
    "coffee_cup",
    "keys",
    "headphones",
    "pen",
    "wallet",
)
PHOTO_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp"}
# Read by nothing here: an iPhone HEIC photo has to be exported as JPEG first.
UNREADABLE_SUFFIXES = {".heic", ".heif"}
KNOWN_BRANCHES = {"CORE_SPECIES_MATCH", "MATERIAL_FORM_VARIANT"}


def find_photos(folder: Path) -> dict[str, dict[str, list[Path]]]:
    """Photos in a folder by object name: {"phone": {"seed": [..], "check": [..]}}."""
    found: dict[str, dict[str, list[Path]]] = {}
    for path in sorted(folder.iterdir()):
        if not path.is_file() or path.suffix.lower() not in PHOTO_SUFFIXES:
            continue
        name, dash, _rest = path.stem.partition("-")
        name = name.strip().lower()
        if not name:
            continue
        entry = found.setdefault(name, {"seed": [], "check": []})
        entry["check" if dash else "seed"].append(path)
    return found


def plan_lines(found: dict[str, dict[str, list[Path]]], wanted: tuple[str, ...]) -> list[str]:
    lines = []
    for name in wanted:
        entry = found.get(name)
        if entry is None or not entry["seed"]:
            lines.append(f"  {name}: NO seed photo ({name}.jpg is missing), skipped")
            continue
        lines.append(
            f"  {name}: seed {entry['seed'][0].name}, "
            f"{len(entry['check'])} check photo(s)"
            + ("" if len(entry["seed"]) == 1 else f", extra seed photos ignored: {len(entry['seed']) - 1}")
        )
    return lines


async def fetch_index(client: httpx.AsyncClient, token: str | None) -> dict[str, dict[str, Any]]:
    """The species index by species id: kind key, material, how often discovered, body ready."""
    resp = await client.get("/v1/discovery/index", headers=measure.auth_headers(token))
    resp.raise_for_status()
    return {s["species_id"]: s for s in resp.json().get("species", [])}


def judge_seed(
    row: dict[str, Any], before: dict[str, dict[str, Any]], after: dict[str, dict[str, Any]]
) -> tuple[bool, str]:
    """Whether the object is in the index after its seed scan, and one line saying how."""
    if row.get("status") != "done":
        return False, f"FAILED: {row.get('error') or row.get('status')}"
    species_id = row.get("species_id")
    entry = after.get(str(species_id))
    name = row.get("display_name")
    if row.get("branch") == "RE_ENCOUNTER":
        return entry is not None, f"this photo was seeded before: {name} ({species_id})"
    if entry is None:
        return False, (
            f"NOT in the index: the server made a creature ({name}) without a species. "
            "Species design is off or the daily budget is spent."
        )
    kind = entry.get("object_archetype_key")
    if row.get("new_species"):
        body = "body ready" if row.get("body_build_ms") is not None else "BODY NOT READY"
        if row.get("body_failed"):
            body = "BODY BUILD FAILED (the species still works, on a stock body)"
        return True, f"new species {name} ({species_id}), kind key {kind}, {body}"
    earlier = before.get(str(species_id))
    if earlier is None:
        return True, f"already a known kind ({kind}); this material made the variant {name}"
    if int(entry.get("discovery_count", 0)) > int(earlier.get("discovery_count", 0)):
        return True, f"already known as {name} ({species_id}), kind key {kind}"
    return False, (
        f"NOT matched: the server answered with {name} but the index did not count a sighting. "
        "Species design is off or the daily budget is spent."
    )


def judge_check(
    row: dict[str, Any], seeded_kind: str | None, after: dict[str, dict[str, Any]]
) -> tuple[bool, str]:
    """Whether a check photo came back as the same kind the seed photo made."""
    if row.get("status") != "done":
        return False, f"FAILED: {row.get('error') or row.get('status')}"
    entry = after.get(str(row.get("species_id"))) or {}
    kind = entry.get("object_archetype_key")
    name = row.get("display_name")
    if row.get("branch") in KNOWN_BRANCHES and kind is not None and kind == seeded_kind:
        how = "same species" if row.get("branch") == "CORE_SPECIES_MATCH" else "same kind, new material"
        return True, f"matched as a known kind ({how}: {name}) in {row.get('creature_ms')} ms"
    if row.get("new_species"):
        return False, f"NOT matched: read as another kind and made a new species {name} (kind key {kind})"
    return False, f"NOT matched: came back as {name} (kind key {kind}), expected kind key {seeded_kind}"


def _parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--url", default="http://127.0.0.1:8080", help="the running server (default: the launcher's port, 8080)")
    parser.add_argument(
        "--token",
        default=os.getenv(measure.TOKEN_ENV),
        help=f"the room token (default: ${measure.TOKEN_ENV})",
    )
    parser.add_argument("--photos", type=Path, required=True, help="folder of photos")
    parser.add_argument(
        "--objects",
        default=",".join(DEFAULT_OBJECTS),
        help="comma-separated object names to seed (default: the nine event objects)",
    )
    parser.add_argument("--paid", action="store_true", help="go ahead although it costs money")
    parser.add_argument(
        "--allow-remote", action="store_true", help="use a server that is not on this machine"
    )
    parser.add_argument("--dry-run", action="store_true", help="print the plan and cost, send no photo")
    parser.add_argument("--timeout", type=float, default=240.0, help="seconds to wait for a creature")
    parser.add_argument("--body-wait", type=float, default=180.0, help="seconds to wait for a body")
    return parser.parse_args(argv)


async def seed_all(
    client: httpx.AsyncClient,
    found: dict[str, dict[str, list[Path]]],
    wanted: tuple[str, ...],
    *,
    token: str | None,
    timeout_s: float = 240.0,
    body_wait_s: float = 180.0,
    poll_s: float = 0.1,
    say=print,
) -> tuple[list[dict[str, Any]], dict[str, bool]]:
    """Seed each wanted object, then run its check photos. Returns (timing rows, ok per object)."""
    rows: list[dict[str, Any]] = []
    verdicts: dict[str, bool] = {}
    for name in wanted:
        entry = found.get(name)
        if entry is None or not entry["seed"]:
            verdicts[name] = False
            say(f"{name}: skipped, no seed photo")
            continue
        before = await fetch_index(client, token)
        row = await measure.scan_once(
            client,
            measure.prepare_photo(entry["seed"][0]),
            label=name,
            player_id=f"seed_{name}",
            token=token,
            poll_s=poll_s,
            timeout_s=timeout_s,
            body_wait_s=body_wait_s,
        )
        rows.append(row)
        after = await fetch_index(client, token)
        ok, line = judge_seed(row, before, after)
        say(f"{name}: {line}")
        seeded_kind = (after.get(str(row.get("species_id"))) or {}).get("object_archetype_key")
        for check_path in entry["check"] if ok else []:
            check_row = await measure.scan_once(
                client,
                measure.prepare_photo(check_path),
                label=check_path.stem,
                player_id=f"seedcheck_{name}",
                token=token,
                poll_s=poll_s,
                timeout_s=timeout_s,
                body_wait_s=body_wait_s,
            )
            rows.append(check_row)
            check_ok, check_line = judge_check(
                check_row, seeded_kind, await fetch_index(client, token)
            )
            say(f"  check {check_path.name}: {check_line}")
            ok = ok and check_ok
        verdicts[name] = ok
    return rows, verdicts


async def main_async(argv: list[str]) -> int:
    args = _parse_args(argv)
    folder = args.photos.expanduser()
    if not folder.is_dir():
        print(f"Not a folder: {folder}", file=sys.stderr)
        return measure.EXIT_CANNOT_RUN
    wanted = tuple(n.strip().lower() for n in args.objects.split(",") if n.strip())
    found = find_photos(folder)
    with_seed = [n for n in wanted if found.get(n, {}).get("seed")]
    checks = sum(len(found[n]["check"]) for n in with_seed)

    print(f"Seeding plan for {len(wanted)} objects from {folder}:")
    print("\n".join(plan_lines(found, wanted)))
    unreadable = sorted(
        p.name for p in folder.iterdir() if p.suffix.lower() in UNREADABLE_SUFFIXES
    )
    if unreadable:
        print(f"  cannot read HEIC, export as JPEG first: {', '.join(unreadable)}")
    unknown = sorted(set(found) - set(wanted))
    if unknown:
        print(f"  not asked for, ignored: {', '.join(unknown)} (add them with --objects)")
    if not with_seed:
        print("No seed photo found, nothing to do.")
        return measure.EXIT_CANNOT_RUN
    worst = len(with_seed) * (measure.EXPECTED_NEW_SPECIES_USD + measure.EXPECTED_VISION_USD)
    worst += checks * measure.EXPECTED_VISION_USD
    print(
        f"Cost: at most about ${worst:.2f} "
        f"({len(with_seed)} objects at about $0.127 if all are new kinds, "
        f"{checks} check photos at about $0.002). An object the index already holds costs "
        "about $0.002 instead. A check photo read as another kind costs $0.127."
    )

    refusal = measure.remote_refusal(args.url, args.allow_remote)
    if refusal is not None:
        print(refusal)
        return measure.EXIT_CANNOT_RUN

    async with measure.server_client(args.url) as client:
        try:
            health = await measure.fetch_health(client)
        except httpx.TransportError as exc:
            print(measure.unreachable(args.url, exc))
            return measure.EXIT_CANNOT_RUN
        ok, gate = measure.paid_gate(
            health,
            calls=len(with_seed),
            usd_each=measure.EXPECTED_NEW_SPECIES_USD + measure.EXPECTED_VISION_USD,
            paid=args.paid,
            what="seed scans (worst case, every object new)",
        )
        print(gate)
        if not (health.get("species_design") or {}).get("enabled"):
            print(
                "This server designs no species (fixture mode, no key, or SCANMON_GENESIS off). "
                "Seeding needs the real server."
            )
            return measure.EXIT_CANNOT_RUN
        if args.dry_run:
            print("Dry run: no photo was sent.")
            return measure.EXIT_OK
        if not ok:
            return measure.EXIT_NEEDS_PAID

        rows, verdicts = await seed_all(
            client,
            found,
            wanted,
            token=args.token,
            timeout_s=args.timeout,
            body_wait_s=args.body_wait,
        )

    print()
    print(measure.format_table(rows))
    print()
    print(measure.LEGEND)
    print()
    print(measure.summarize(rows))
    print()
    good = [n for n, v in verdicts.items() if v]
    bad = [n for n, v in verdicts.items() if not v]
    print(f"In the index and matching: {', '.join(good) or 'none'}")
    if bad:
        print(f"NOT done: {', '.join(bad)}")
    return measure.EXIT_OK if not bad else measure.EXIT_FAILED_RUNS


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main_async(sys.argv[1:])))
