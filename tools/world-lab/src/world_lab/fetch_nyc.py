"""Live NYC Open Data SODA ingestion & SHA-256 provenance lock generator.

Strictly ingests permissive NYC Open Data endpoints ONLY (data.cityofnewyork.us).
Zero OpenStreetMap / ODbL mixing.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Sequence
from urllib.parse import urlparse

import httpx

from world_lab.config import (
    ALLOWED_NYC_HOST,
    HALF_CHUNK_M,
    LICENSE_MODE,
    NYC_DATASETS,
    PILOT_CHUNKS,
    RAW_DATA_DIR,
    ChunkSpec,
    NycDatasetSpec,
)
from world_lab.geometry import compute_fetch_bbox_wgs84

PROVENANCE_LOCK_FILENAME = "sources.sha256.json"
SODA_PAGE_LIMIT = 5000
SODA_RETRY_STATUSES = {429, 500, 502, 503, 504}
SODA_MAX_ATTEMPTS = 8


def _assert_pure_nyc_endpoint(url: str) -> None:
    parsed = urlparse(url)
    if parsed.scheme != "https" or parsed.hostname != ALLOWED_NYC_HOST:
        raise ValueError(
            f"Forbidden non-NYC Open Data endpoint '{url}'. "
            f"Only https://{ALLOWED_NYC_HOST} is permitted under {LICENSE_MODE}."
        )


def _build_soql_params(spec: NycDatasetSpec, bbox: dict[str, float]) -> dict[str, str]:
    min_lat = bbox["min_lat"]
    max_lat = bbox["max_lat"]
    min_lon = bbox["min_lon"]
    max_lon = bbox["max_lon"]
    bbox_wkt = (
        f"POLYGON(({min_lon} {min_lat}, {max_lon} {min_lat}, "
        f"{max_lon} {max_lat}, {min_lon} {max_lat}, {min_lon} {min_lat}))"
    )

    if spec.key == "buildings":
        where = f"intersects(the_geom, '{bbox_wkt}')"
    elif spec.key == "hydrants":
        where = f"within_box(the_geom, {max_lat}, {min_lon}, {min_lat}, {max_lon})"
    elif spec.key == "parks":
        where = f"intersects(multipolygon, '{bbox_wkt}')"
    elif spec.key == "trees":
        where = (
            f"latitude >= {min_lat} AND latitude <= {max_lat} "
            f"AND longitude >= {min_lon} AND longitude <= {max_lon}"
        )
    else:
        raise ValueError(f"Unknown dataset key: {spec.key}")

    return {
        "$where": where,
        "$order": spec.order_by,
        "$limit": str(SODA_PAGE_LIMIT),
    }


def _get_with_retry(
    client: httpx.Client,
    url: str,
    params: dict[str, str],
) -> httpx.Response:
    last_exc: Exception | None = None
    for attempt in range(1, SODA_MAX_ATTEMPTS + 1):
        try:
            resp = client.get(url, params=params)
            if resp.status_code not in SODA_RETRY_STATUSES:
                resp.raise_for_status()
                return resp
            last_exc = httpx.HTTPStatusError(
                f"HTTP {resp.status_code} from {url}",
                request=resp.request,
                response=resp,
            )
        except (httpx.TimeoutException, httpx.TransportError) as exc:
            last_exc = exc
        if attempt < SODA_MAX_ATTEMPTS:
            time.sleep(min(1.2 * attempt, 6.0))
    assert last_exc is not None
    raise last_exc


def _fetch_paginated_soda(
    client: httpx.Client,
    spec: NycDatasetSpec,
    base_params: dict[str, str],
) -> list[dict[str, Any]]:
    _assert_pure_nyc_endpoint(spec.endpoint)
    records: list[dict[str, Any]] = []
    offset = 0
    while True:
        params = dict(base_params)
        params["$offset"] = str(offset)
        resp = _get_with_retry(client, spec.endpoint, params=params)
        batch = resp.json()
        if not isinstance(batch, list):
            raise RuntimeError(f"Expected JSON list from {spec.endpoint}, got {type(batch)}")
        records.extend(batch)
        if len(batch) < SODA_PAGE_LIMIT:
            break
        offset += SODA_PAGE_LIMIT

    # Deterministic sort by primary ordering field (tie-breaking on canonical JSON)
    records.sort(
        key=lambda row: (
            str(row.get(spec.order_by, "")),
            json.dumps(row, sort_keys=True, separators=(",", ":")),
        )
    )
    return records


def sha256_bytes(payload: bytes) -> str:
    return hashlib.sha256(payload).hexdigest()


def fetch_all_nyc_sources(
    raw_dir: Path = RAW_DATA_DIR,
    margin_m: float = 80.0,
    timeout_s: float = 45.0,
    chunks: Sequence[ChunkSpec] | None = None,
) -> dict[str, Any]:
    """Fetch live NYC Open Data snapshots for specified chunks and write sources.sha256.json."""
    target_chunks = tuple(chunks) if chunks is not None else PILOT_CHUNKS
    raw_dir.mkdir(parents=True, exist_ok=True)
    origins = [(c.origin_lat, c.origin_lon) for c in target_chunks]
    bbox = compute_fetch_bbox_wgs84(origins, half_extent_m=HALF_CHUNK_M, margin_m=margin_m)
    fetched_utc = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")

    lock_datasets: dict[str, Any] = {}
    headers = {
        "User-Agent": "ScanmonWorldLab/0.1 (Pure-NYC Open Data Pipeline)",
        "Accept": "application/json",
    }

    with httpx.Client(headers=headers, timeout=timeout_s, follow_redirects=True) as client:
        for spec in NYC_DATASETS:
            params = _build_soql_params(spec, bbox)
            records = _fetch_paginated_soda(client, spec, params)
            canonical_bytes = (
                json.dumps(records, indent=2, sort_keys=True) + "\n"
            ).encode("utf-8")
            out_path = raw_dir / spec.filename
            out_path.write_bytes(canonical_bytes)
            digest = sha256_bytes(canonical_bytes)

            lock_datasets[spec.key] = {
                "dataset_id": spec.dataset_id,
                "agency": spec.agency,
                "name": spec.name,
                "endpoint": spec.endpoint,
                "query_params": params,
                "filename": spec.filename,
                "record_count": len(records),
                "bytes": len(canonical_bytes),
                "sha256": digest,
            }

    lock_doc = {
        "schema_version": "scanmon.world_sources_lock.v1",
        "license_mode": LICENSE_MODE,
        "osm_mixing": False,
        "fetched_utc": fetched_utc,
        "bbox_wgs84": bbox,
        "chunks": [
            {
                "chunk_id": c.chunk_id,
                "district": c.district,
                "origin_wgs84": {"lat": c.origin_lat, "lon": c.origin_lon},
            }
            for c in target_chunks
        ],
        "datasets": lock_datasets,
    }
    lock_path = raw_dir / PROVENANCE_LOCK_FILENAME
    lock_path.write_text(json.dumps(lock_doc, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return lock_doc


def verify_provenance_lock(raw_dir: Path = RAW_DATA_DIR) -> dict[str, Any]:
    """Verify sources.sha256.json integrity & pure-NYC provenance before offline compile."""
    lock_path = raw_dir / PROVENANCE_LOCK_FILENAME
    if not lock_path.exists():
        raise FileNotFoundError(
            f"Missing provenance lock {lock_path}. Run `uv run world-lab-fetch` first."
        )
    lock_doc = json.loads(lock_path.read_text(encoding="utf-8"))
    if lock_doc.get("license_mode") != LICENSE_MODE or lock_doc.get("osm_mixing") is not False:
        raise ValueError(
            f"Invalid provenance lock license_mode={lock_doc.get('license_mode')!r}; "
            f"strictly requires {LICENSE_MODE} with osm_mixing=false."
        )

    datasets = lock_doc.get("datasets", {})
    for spec in NYC_DATASETS:
        if spec.key not in datasets:
            raise ValueError(f"Provenance lock missing required dataset '{spec.key}'")
        entry = datasets[spec.key]
        _assert_pure_nyc_endpoint(entry["endpoint"])
        snap_path = raw_dir / entry["filename"]
        if not snap_path.exists():
            raise FileNotFoundError(f"Missing locked raw snapshot: {snap_path}")
        actual_sha = sha256_bytes(snap_path.read_bytes())
        if actual_sha != entry["sha256"]:
            raise ValueError(
                f"SHA-256 mismatch for {snap_path.name}: "
                f"expected {entry['sha256']}, got {actual_sha}"
            )
    return lock_doc


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Fetch live NYC Open Data SODA snapshots and generate sources.sha256.json."
    )
    parser.add_argument("--raw-dir", type=Path, default=RAW_DATA_DIR)
    parser.add_argument("--margin-m", type=float, default=80.0)
    parser.add_argument(
        "--raw-subdir",
        type=str,
        default=None,
        help="Optional ChunkSpec.raw_subdir filter (e.g. 'districts_ew') to fetch into raw_dir/<subdir>.",
    )
    args = parser.parse_args()

    if args.raw_subdir is not None:
        selected = [c for c in PILOT_CHUNKS if c.raw_subdir == args.raw_subdir]
        if not selected:
            raise SystemExit(f"No chunks match raw_subdir={args.raw_subdir!r}")
        target_dir = args.raw_dir / args.raw_subdir if args.raw_subdir else args.raw_dir
    else:
        selected = list(PILOT_CHUNKS)
        target_dir = args.raw_dir

    lock_doc = fetch_all_nyc_sources(raw_dir=target_dir, margin_m=args.margin_m, chunks=selected)
    print(f"Wrote provenance lock: {target_dir / PROVENANCE_LOCK_FILENAME}")
    print(f"License mode: {lock_doc['license_mode']} (osm_mixing={lock_doc['osm_mixing']})")
    for key, info in lock_doc["datasets"].items():
        print(
            f"  - {key:10s} ({info['dataset_id']}): "
            f"{info['record_count']:4d} records | {info['bytes']:7d} bytes | sha256={info['sha256'][:12]}..."
        )


if __name__ == "__main__":
    main()
