#!/usr/bin/env python3
"""Make the species for everyday objects before an event, so a guest's first scan of one is fast.

It is a client of a running SCANMON server and has two ways to work.

From a list of kinds (`--kinds`, no photos needed). The list is `scripts/seed_kinds.json`: for
each everyday object a typical reading written by hand (its plain label, main material, shape
tags, colour and size). The tool sends that reading to `POST /v1/scans` in place of the photo
reading, with a plain drawing in the object's colour, and the server does everything else as
for a first scan: the same species design call, the same save, the same body build. The
server takes a typed reading only when it was started with `SCANMON_SEEDING=on`.

    uv run python scripts/seed_species.py --token <room token> --kinds --dry-run
    uv run python scripts/seed_species.py --token <room token> --kinds --only "pen,marker" --paid
    uv run python scripts/seed_species.py --token <room token> --kinds --paid

Why a later scan matches a species made this way: the photo reading is shown the kinds the
index holds and picks the key of the same kind, so only the key has to be right. The key of
every entry is formed here with the server's own function and the entry is refused if the
list states another, so a key is never a guess. A scan in another material than the list's
becomes a variant of the species, with no design call.

Money, list mode: about $0.125 for a kind the index has never held (one species design call;
no photo is read), at most two paid attempts per kind. A kind the index already holds is
reported and skipped at no cost; the same kind in a second material becomes a variant at no
cost. Time: about 45 s per new kind and about 4 s for its body; the server builds two bodies
at a time. Run it again to retry what failed: what is in the index is skipped.

From photos (`--photos`). It posts one photo per object, exactly as the game does: the vision
model reads the photo, names the kind and picks the materials.

Photos: one folder. `phone.jpg` seeds the object "phone". Any `phone-<anything>.jpg` is a check
photo: another photo of the same kind of object (another phone, another angle) that must come
back as a known kind. Use an underscore inside an object name (`water_bottle.jpg`).
JPEG, PNG or WebP; an iPhone HEIC photo has to be exported as JPEG first.

    uv run python scripts/seed_species.py --url http://127.0.0.1:8080 --token <room token> \
        --photos ~/Pictures/scanmon-seed --dry-run
    uv run python scripts/seed_species.py --url http://127.0.0.1:8080 --token <room token> \
        --photos ~/Pictures/scanmon-seed --paid

Money, photo mode: about $0.127 for an object the index has never held (one species design
call and one photo reading), about $0.002 for an object that is already known and for a check
photo that matches. A check photo the model reads as another kind makes that other species
and costs $0.127.

Both: `--dry-run` prints the plan and the worst-case cost and sends nothing. Without `--paid`
nothing is sent to a server that can reach the real model.

Every seeding scan is timed like `measure_new_species.py` does, so a seeding run is also the
measurement of the new-species path.
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import sys
from pathlib import Path
from typing import Any

import httpx
from PIL import Image, ImageColor, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))

import measure_new_species as measure  # noqa: E402

from scanmon_gateway.domain.species_growth import normalize_object_archetype  # noqa: E402
from scanmon_gateway.providers.anthropic_claude import reading_schema  # noqa: E402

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


# ---------------------------------------------------------------------------
# From a list of kinds
# ---------------------------------------------------------------------------

DEFAULT_KINDS_FILE = Path(__file__).resolve().parent / "seed_kinds.json"
# The server cuts a label at this length.
MAX_LABEL_CHARS = 80
_READING = reading_schema()["properties"]
MATERIAL_FAMILIES: tuple[str, ...] = tuple(_READING["material_family_dist"]["required"])
SHAPE_TAGS: tuple[str, ...] = tuple(_READING["topology_tags"]["items"]["enum"])
PATTERNS: tuple[str, ...] = tuple(_READING["pattern_kind"]["enum"])
TRANSLUCENCIES: tuple[str, ...] = tuple(_READING["translucency_class"]["enum"])
AXES: tuple[str, ...] = tuple(_READING["physical_axes"]["required"])
# What an object mostly made of each material is typically like, each from 0 to 1. In the
# order of AXES: rigidity, elasticity, inertia (mass), conductivity, thermal responsiveness,
# optical reflectivity, acoustic resonance. Then how shiny and how rough its surface is.
MATERIAL_TYPICAL: dict[str, tuple[tuple[float, ...], float, float]] = {
    "ceramic_mineral": ((0.90, 0.05, 0.60, 0.10, 0.40, 0.45, 0.55), 0.50, 0.40),
    "metal_alloy": ((0.90, 0.15, 0.75, 0.90, 0.80, 0.75, 0.70), 0.75, 0.30),
    "glass_crystalline": ((0.85, 0.05, 0.55, 0.10, 0.35, 0.85, 0.60), 0.90, 0.10),
    "polymer_plastic": ((0.60, 0.30, 0.30, 0.10, 0.30, 0.45, 0.30), 0.50, 0.40),
    "elastomer_rubber": ((0.20, 0.90, 0.35, 0.05, 0.25, 0.20, 0.15), 0.20, 0.70),
    "organic_fibrous": ((0.35, 0.40, 0.30, 0.10, 0.30, 0.20, 0.30), 0.15, 0.80),
    "composite_hybrid": ((0.65, 0.25, 0.50, 0.40, 0.45, 0.50, 0.40), 0.40, 0.50),
}
# Scarcity, craft, precious material, uniqueness, each out of 100: an everyday object.
EVERYDAY_RARITY: tuple[int, int, int, int] = (15, 25, 10, 10)
MAX_AT_ONCE = 3


def kind_label(entry: dict[str, Any]) -> str:
    """The label the server reads: the plain label, then its other names after a comma.

    The server forms the kind key from the words before the first comma, and keeps the other
    names as describing words that a photo reading is shown next to the key.
    """
    return ", ".join([str(entry["label"]).strip(), *(str(a).strip() for a in entry.get("also", []))])


def load_kinds(path: Path) -> list[dict[str, Any]]:
    """The entries of a kinds file, each with the kind key the server forms from its label.

    Raises ValueError naming every entry that cannot be used, a key that is not the server's
    included.
    """
    raw = json.loads(path.read_text(encoding="utf-8"))
    entries = raw.get("kinds") if isinstance(raw, dict) else raw
    if not isinstance(entries, list) or not entries:
        raise ValueError(f"{path.name} holds no list of kinds")
    problems: list[str] = []
    kinds: list[dict[str, Any]] = []
    for number, entry in enumerate(entries, 1):
        if not isinstance(entry, dict) or len(str(entry.get("label", "")).strip()) < 2:
            problems.append(f"entry {number}: no label")
            continue
        where = f"{entry['label']}"
        if entry.get("material") not in MATERIAL_FAMILIES:
            problems.append(f"{where}: material is not one of {', '.join(MATERIAL_FAMILIES)}")
        if entry.get("second") is not None and entry["second"] not in MATERIAL_FAMILIES:
            problems.append(f"{where}: second material is not a material family")
        tags = entry.get("tags") or []
        if not tags or any(tag not in SHAPE_TAGS for tag in tags):
            problems.append(f"{where}: tags must be one or more of {', '.join(SHAPE_TAGS)}")
        if entry.get("pattern", "solid") not in PATTERNS:
            problems.append(f"{where}: pattern is not one of {', '.join(PATTERNS)}")
        if entry.get("translucency", "opaque") not in TRANSLUCENCIES:
            problems.append(f"{where}: translucency is not one of {', '.join(TRANSLUCENCIES)}")
        try:
            ImageColor.getrgb(str(entry.get("colour")))
        except ValueError:
            problems.append(f"{where}: colour is not a colour such as #2b3440")
        try:
            if not 0 < float(entry.get("size_cm")) <= 500:
                raise ValueError
        except (TypeError, ValueError):
            problems.append(f"{where}: size_cm is not a length from 1 to 500")
        label = kind_label(entry)
        if len(label) > MAX_LABEL_CHARS:
            problems.append(
                f"{where}: the label and its other names are longer than {MAX_LABEL_CHARS} characters"
            )
        key, _words = normalize_object_archetype(label)
        if key != entry.get("key"):
            problems.append(
                f"{where}: the server files this under the key {key!r}, the list says "
                f"{entry.get('key')!r}"
            )
        kinds.append({**entry, "key": key})
    if problems:
        raise ValueError("\n".join(problems))
    return kinds


def reading_for(entry: dict[str, Any]) -> dict[str, Any]:
    """The typical reading of a kind, in the format a photo reading comes back in."""
    material = entry["material"]
    second = entry.get("second")
    shares = dict.fromkeys(MATERIAL_FAMILIES, 0.0)
    shares[material] = 0.8 if second else 1.0
    if second:
        shares[second] = 0.2
    typical, shine, roughness = MATERIAL_TYPICAL[material]
    return {
        "safety_verdict": "safe",
        "ip_risk_level": "none",
        "screen_recapture_risk": 0.0,
        "object_category_generic": kind_label(entry),
        "known_kind": "none",
        "topology_tags": list(entry["tags"]),
        "specular_proxy": shine,
        "micro_roughness_proxy": roughness,
        "translucency_class": entry.get("translucency", "opaque"),
        "patina_wear_cues": ["clean_factory"],
        "pattern_kind": entry.get("pattern", "solid"),
        "estimated_longest_axis_cm": float(entry["size_cm"]),
        "material_family_dist": shares,
        # "class": inferred from the kind of object, which is what a typical reading is.
        "physical_axes": {
            axis: {"v": value, "c": 0.6, "e": "class"}
            for axis, value in zip(AXES, typical, strict=True)
        },
        "rarity_scores_4": list(entry.get("rarity", EVERYDAY_RARITY)),
        "rarity_rationale": "A common everyday object, made into a species before the event.",
        "unknown_flags": [],
    }


def kind_picture(entry: dict[str, Any]) -> bytes:
    """A plain drawing in the kind's colour, the same for a kind every time.

    The server takes the colours and outline of a reading from its picture, as it does for a
    photo. The drawing is checked like a photo and, like a photo, never stored.
    """
    seed = int(hashlib.sha256(str(entry["key"]).encode()).hexdigest()[:8], 16)
    side = measure.PHOTO_DIM
    img = Image.new("RGB", (side, side), (126, 128, 131))
    draw = ImageDraw.Draw(img)
    inset = 150 + seed % 90
    draw.rounded_rectangle(
        [inset, 150 + (seed >> 8) % 60, side - inset, 640],
        radius=30 + (seed >> 16) % 90,
        fill=ImageColor.getrgb(str(entry["colour"])),
    )
    return measure._encode_jpeg(img)


def plan_kinds(
    kinds: list[dict[str, Any]], index: dict[str, dict[str, Any]]
) -> list[dict[str, Any]]:
    """What seeding each kind will do, in list order.

    "new": the index does not hold the key, so the species is designed (one paid call).
    "variant": the key is held in another material, so a variant is made with no model call.
    "known": the key is held in this material, so nothing is sent.
    """
    held: dict[str, set[str]] = {}
    for species in index.values():
        held.setdefault(str(species.get("object_archetype_key")), set()).add(
            str(species.get("dominant_material"))
        )
    plan: list[dict[str, Any]] = []
    for entry in kinds:
        materials = held.setdefault(entry["key"], set())
        action = "known" if entry["material"] in materials else "variant" if materials else "new"
        materials.add(entry["material"])
        plan.append({**entry, "action": action})
    return plan


PLAN_WORDS = {
    "new": "new kind: one species design",
    "variant": "known kind in a new material: a variant, no model call",
    "known": "already known: skipped, no cost",
}


def kinds_plan_lines(plan: list[dict[str, Any]]) -> list[str]:
    return [
        f"  {entry['label']} (key {entry['key']}, {entry['material']}): "
        f"{PLAN_WORDS[entry['action']]}"
        for entry in plan
    ]


def _holds(index: dict[str, dict[str, Any]], entry: dict[str, Any]) -> bool:
    return any(
        species.get("object_archetype_key") == entry["key"]
        and species.get("dominant_material") == entry["material"]
        for species in index.values()
    )


async def seed_kinds(
    client: httpx.AsyncClient,
    kinds: list[dict[str, Any]],
    *,
    token: str | None,
    at_once: int = 1,
    timeout_s: float = 240.0,
    body_wait_s: float = 180.0,
    poll_s: float = 0.1,
    say=print,
) -> tuple[list[dict[str, Any]], dict[str, bool]]:
    """Make the species of each kind the index does not hold. Returns (timing rows, ok per label).

    One at a time, the kinds are done in the order of the list. With `at_once` above 1, that
    many keys are worked on at the same time; entries that share a key still go one after the
    other, so a variant follows its species.
    """
    rows: list[dict[str, Any]] = []
    verdicts: dict[str, bool] = {}

    async def seed_one(entry: dict[str, Any]) -> None:
        label = entry["label"]
        before = await fetch_index(client, token)
        if _holds(before, entry):
            verdicts[label] = True
            say(
                f"{label}: already known (kind key {entry['key']}, "
                f"{entry['material']}), skipped at no cost"
            )
            return
        row = await measure.scan_once(
            client,
            kind_picture(entry),
            label=label,
            player_id=f"seed_{entry['key']}",
            token=token,
            poll_s=poll_s,
            timeout_s=timeout_s,
            body_wait_s=body_wait_s,
            form={"seed_reading": json.dumps(reading_for(entry))},
        )
        after = await fetch_index(client, token)
        rows.append(row)
        ok, line = judge_seed(row, before, after)
        filed = (after.get(str(row.get("species_id"))) or {}).get("object_archetype_key")
        if ok and filed != entry["key"]:
            ok = False
            line = f"NOT under its own key: filed under {filed}, expected {entry['key']}. {line}"
        verdicts[label] = ok
        say(f"{label}: {line}")

    workers = max(1, min(MAX_AT_ONCE, at_once))
    if workers == 1:
        for entry in kinds:
            await seed_one(entry)
        return rows, verdicts

    by_key: dict[str, list[dict[str, Any]]] = {}
    for entry in kinds:
        by_key.setdefault(entry["key"], []).append(entry)
    gate = asyncio.Semaphore(workers)

    async def seed_key(entries: list[dict[str, Any]]) -> None:
        for entry in entries:
            async with gate:
                await seed_one(entry)

    await asyncio.gather(*(seed_key(entries) for entries in by_key.values()))
    return rows, verdicts


# ---------------------------------------------------------------------------
# From photos
# ---------------------------------------------------------------------------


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
    parser.add_argument("--photos", type=Path, help="folder of photos (photo mode)")
    parser.add_argument(
        "--kinds",
        type=Path,
        nargs="?",
        const=DEFAULT_KINDS_FILE,
        help="seed from a list of kinds, no photos (default list: scripts/seed_kinds.json)",
    )
    parser.add_argument(
        "--only",
        default="",
        help='list mode: seed only these labels of the list, comma-separated ("pen,marker")',
    )
    parser.add_argument(
        "--at-once",
        type=int,
        default=1,
        help=(
            f"list mode: kinds designed at the same time, 1 to {MAX_AT_ONCE} (default 1: two "
            "designs written at the same moment can pick the same name, and the second then "
            "fails after it was paid for)"
        ),
    )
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


def _print_results(rows: list[dict[str, Any]], verdicts: dict[str, bool]) -> int:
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


async def main_kinds(args: argparse.Namespace) -> int:
    """Seed from a list of kinds: plan and cost first, then one species design per new kind."""
    path = args.kinds.expanduser()
    try:
        kinds = load_kinds(path)
    except (OSError, ValueError) as exc:
        print(f"The list of kinds in {path} cannot be used:\n{exc}", file=sys.stderr)
        return measure.EXIT_CANNOT_RUN
    only = [name.strip().lower() for name in args.only.split(",") if name.strip()]
    if only:
        missing = [name for name in only if name not in {k["label"].lower() for k in kinds}]
        if missing:
            print(f"Not on the list in {path.name}: {', '.join(missing)}", file=sys.stderr)
            return measure.EXIT_CANNOT_RUN
        kinds = [kind for kind in kinds if kind["label"].lower() in only]

    refusal = measure.remote_refusal(args.url, args.allow_remote)
    if refusal is not None:
        print(refusal)
        return measure.EXIT_CANNOT_RUN

    async with measure.server_client(args.url) as client:
        try:
            health = await measure.fetch_health(client)
            index = await fetch_index(client, args.token)
        except httpx.TransportError as exc:
            print(measure.unreachable(args.url, exc))
            return measure.EXIT_CANNOT_RUN
        except httpx.HTTPStatusError as exc:
            print(f"The server refused to list its species: {exc.response.status_code}.")
            return measure.EXIT_CANNOT_RUN

        plan = plan_kinds(kinds, index)
        fresh = sum(1 for entry in plan if entry["action"] == "new")
        each = measure.EXPECTED_NEW_SPECIES_USD
        print(f"Seeding plan for {len(plan)} kinds from {path.name}:")
        print("\n".join(kinds_plan_lines(plan)))
        print(
            f"Cost: about ${fresh * each:.2f} ({fresh} new kinds at about ${each:.3f}, one "
            "species design each; no photo is read). A design is tried twice at most, so at "
            f"the very worst about ${2 * fresh * each:.2f}. A variant and a known kind cost "
            "nothing."
        )
        print(
            f"Time: about {max(1, round(fresh * 49 / 60 / max(1, min(MAX_AT_ONCE, args.at_once))))} "
            "minutes (about 45 s per design and 4 s per body; the server builds two bodies "
            "at a time)."
        )
        ok, gate = measure.paid_gate(
            health,
            calls=fresh,
            usd_each=each,
            paid=args.paid,
            what="species designs (one per new kind)",
        )
        print(gate)
        if not (health.get("species_design") or {}).get("enabled"):
            print(
                "This server designs no species (fixture mode, no key, or SCANMON_GENESIS off). "
                "Seeding needs the real server."
            )
            return measure.EXIT_CANNOT_RUN
        takes_readings = health.get("seeding") is True
        if not takes_readings:
            print(
                "This server takes no typed readings: start it with SCANMON_SEEDING=on to seed "
                "from a list, and without it for the event."
            )
        if args.dry_run:
            print("Dry run: nothing was sent.")
            return measure.EXIT_OK
        if not takes_readings:
            return measure.EXIT_CANNOT_RUN
        if not ok:
            return measure.EXIT_NEEDS_PAID

        rows, verdicts = await seed_kinds(
            client,
            kinds,
            token=args.token,
            at_once=args.at_once,
            timeout_s=args.timeout,
            body_wait_s=args.body_wait,
        )
    return _print_results(rows, verdicts)


async def main_async(argv: list[str]) -> int:
    args = _parse_args(argv)
    if args.kinds is not None:
        if args.photos is not None:
            print("Give --kinds or --photos, not both.", file=sys.stderr)
            return measure.EXIT_CANNOT_RUN
        return await main_kinds(args)
    if args.photos is None:
        print("Give --kinds (a list of kinds, no photos) or --photos <folder>.", file=sys.stderr)
        return measure.EXIT_CANNOT_RUN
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

    return _print_results(rows, verdicts)


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main_async(sys.argv[1:])))
