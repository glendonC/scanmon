#!/usr/bin/env python3
"""
Scanmon World Lab - Verified CC0 PBR Texture Fetcher ()
==============================================================
Downloads strictly verified CC0 1.0 (Public Domain) 1K PBR texture sets
from Poly Haven and ambientCG via HTTPS, logs exact SHA-256 hashes,
source URLs, and author metadata for client/godot-app/assets/ATTRIBUTION.md,
and stages raw 1024x1024 PNGs into a cache directory for Blender compilation
and luminance calibration.

Usage:
  python3 tools/world-lab/scripts/fetch_cc0_assets.py \
      --cache-dir /tmp/scanmon_cc0_cache \
      --textures-out client/godot-app/assets/world/textures
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import shutil
import sys
import time
import urllib.request
import zipfile
from pathlib import Path
from typing import Dict, List, Optional, Tuple


USER_AGENT = "ScanmonWorldLab/1.0 (+https://github.com/scanmon; CC0 PBR asset pipeline)"

POLYHAVEN_ASSETS: List[Dict[str, str]] = [
    {
        "slot": "plaza_granite",
        "asset_id": "granite_tile",
        "usage": "Washington Square Plaza granite paving tiles (luminance calibrated to ~0.60 sRGB)",
        "export_to_world_textures": "true",
    },
    {
        "slot": "nyc_asphalt",
        "asset_id": "asphalt_02",
        "usage": "Weathered Manhattan roadway asphalt aggregate (calibrated dark warm charcoal #52565E)",
        "export_to_world_textures": "true",
    },
    {
        "slot": "sidewalk_concrete",
        "asset_id": "concrete_pavement_02",
        "usage": "NYC brushed concrete sidewalk slabs with expansion joints",
        "export_to_world_textures": "true",
    },
    {
        "slot": "roof_tar_gravel",
        "asset_id": "gravel_concrete",
        "usage": "Urban Manhattan gravel and tar roof deck material",
        "export_to_world_textures": "true",
    },
    {
        "slot": "base_red_brick",
        "asset_id": "red_brick_03",
        "usage": "Base masonry layer for Greenwich Village brownstone_facade PBR atlas",
        "export_to_world_textures": "false",
    },
    {
        "slot": "base_sandstone",
        "asset_id": "white_sandstone_blocks_02",
        "usage": "Base ashlar stone layer for limestone_civic_facade PBR atlas & stone planters",
        "export_to_world_textures": "false",
    },
    {
        "slot": "base_metal_plate",
        "asset_id": "metal_plate",
        "usage": "Base cast-iron grain for soho_cast_iron_facade & NYC street ironwork props",
        "export_to_world_textures": "false",
    },
    {
        "slot": "tree_bark_platanus",
        "asset_id": "bark_platanus",
        "usage": "London Plane (Platanus) furrowed bark packed into nyc_leafy_tree_a/b.glb",
        "export_to_world_textures": "false",
    },
    {
        "slot": "bench_wood_planks",
        "asset_id": "brown_planks_04",
        "usage": "Painted cedar/wood slat grain packed into nyc_park_bench.glb",
        "export_to_world_textures": "false",
    },
    {
        "slot": "pedestrian_wool",
        "asset_id": "caban",
        "usage": "Woven wool overcoat fabric normal/roughness/albedo packed into nyc_pedestrian.glb",
        "export_to_world_textures": "false",
    },
    {
        "slot": "pedestrian_denim",
        "asset_id": "denim_fabric_03",
        "usage": "Twill trouser fabric packed into nyc_pedestrian.glb",
        "export_to_world_textures": "false",
    },
]

AMBIENTCG_ASSETS: List[Dict[str, str]] = [
    {
        "slot": "park_grass",
        "asset_id": "Grass004",
        "usage": "Washington Square Park lush muted lawn grass with soil micro-detail",
        "export_to_world_textures": "true",
    },
    {
        "slot": "limestone_marble",
        "asset_id": "Travertine009",
        "usage": "Carved warm travertine/limestone marble for Washington Square Arch, Fountain & facades",
        "export_to_world_textures": "true",
    },
]


def http_get_bytes(url: str, timeout: int = 45) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return resp.read()
        except Exception as exc:
            if attempt == 2:
                raise
            print(f"  [retry {attempt + 1}] {url}: {exc}", file=sys.stderr)
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"Unreachable download failure for {url}")


def http_get_json(url: str, timeout: int = 25) -> Dict:
    return json.loads(http_get_bytes(url, timeout=timeout).decode("utf-8"))


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_png(data: bytes, label: str) -> None:
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError(f"Expected PNG signature for {label}, got {data[:12]!r}")


def fetch_polyhaven_asset(spec: Dict[str, str], cache_dir: Path) -> Dict:
    slot = spec["slot"]
    asset_id = spec["asset_id"]
    slot_dir = cache_dir / slot
    slot_dir.mkdir(parents=True, exist_ok=True)

    info_url = f"https://api.polyhaven.com/info/{asset_id}"
    files_url = f"https://api.polyhaven.com/files/{asset_id}"
    info = http_get_json(info_url)
    files = http_get_json(files_url)

    authors = sorted(list(info.get("authors", {}).keys()))
    map_spec = [
        ("albedo", "Diffuse"),
        ("normal", "nor_gl"),
        ("roughness", "Rough"),
    ]

    recorded_files: Dict[str, Dict] = {}
    for out_kind, ph_key in map_spec:
        if ph_key not in files or "1k" not in files[ph_key]:
            raise RuntimeError(f"Poly Haven asset {asset_id} missing 1k {ph_key}")
        res_block = files[ph_key]["1k"]
        fmt = "png" if "png" in res_block else "jpg"
        dl_url = res_block[fmt]["url"]
        out_path = slot_dir / f"{slot}_{out_kind}.{fmt}"

        if out_path.exists() and out_path.stat().st_size > 1024:
            digest = sha256_file(out_path)
            size = out_path.stat().st_size
            print(f"  [cached] {slot}_{out_kind}.{fmt} ({size // 1024} KB)")
        else:
            print(f"  [fetch]  Poly Haven {asset_id} ({ph_key} 1k {fmt}) -> {out_path.name}")
            raw = http_get_bytes(dl_url)
            if fmt == "png":
                verify_png(raw, out_path.name)
            out_path.write_bytes(raw)
            digest = sha256_bytes(raw)
            size = len(raw)

        recorded_files[out_kind] = {
            "path": str(out_path),
            "filename": out_path.name,
            "url": dl_url,
            "sha256": digest,
            "bytes": size,
            "format": fmt,
        }

    return {
        "slot": slot,
        "provider": "Poly Haven",
        "asset_id": asset_id,
        "name": info.get("name", asset_id),
        "authors": authors,
        "license": "CC0 1.0 Universal (Public Domain)",
        "license_url": "https://polyhaven.com/license",
        "source_url": f"https://polyhaven.com/a/{asset_id}",
        "usage": spec["usage"],
        "export_to_world_textures": spec["export_to_world_textures"] == "true",
        "files": recorded_files,
    }


def fetch_ambientcg_asset(spec: Dict[str, str], cache_dir: Path) -> Dict:
    slot = spec["slot"]
    asset_id = spec["asset_id"]
    slot_dir = cache_dir / slot
    slot_dir.mkdir(parents=True, exist_ok=True)

    api_url = f"https://ambientcg.com/api/v2/full_json?id={asset_id}&include=downloadData"
    meta = http_get_json(api_url)
    found = meta.get("foundAssets", [])
    if not found:
        raise RuntimeError(f"ambientCG asset not found: {asset_id}")
    asset = found[0]
    downloads = (
        asset.get("downloadFolders", {})
        .get("default", {})
        .get("downloadFiletypeCategories", {})
        .get("zip", {})
        .get("downloads", [])
    )
    dl1k = next((d for d in downloads if d.get("attribute") == "1K-PNG"), None)
    if dl1k is None:
        raise RuntimeError(f"ambientCG asset {asset_id} missing 1K-PNG zip")
    zip_url = dl1k["downloadLink"]

    expected_paths = {
        "albedo": slot_dir / f"{slot}_albedo.png",
        "normal": slot_dir / f"{slot}_normal.png",
        "roughness": slot_dir / f"{slot}_roughness.png",
    }

    zip_sha = ""
    if all(p.exists() and p.stat().st_size > 1024 for p in expected_paths.values()):
        print(f"  [cached] ambientCG {asset_id} (all 3 maps present)")
        zip_meta_file = slot_dir / ".zip_sha256"
        if zip_meta_file.exists():
            zip_sha = zip_meta_file.read_text().strip()
    else:
        print(f"  [fetch]  ambientCG {asset_id} 1K-PNG zip -> {zip_url}")
        zip_bytes = http_get_bytes(zip_url, timeout=90)
        zip_sha = sha256_bytes(zip_bytes)
        (slot_dir / ".zip_sha256").write_text(zip_sha)

        with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
            names = zf.namelist()
            match_map = {
                "albedo": next((n for n in names if n.endswith("_Color.png")), None),
                "normal": next((n for n in names if n.endswith("_NormalGL.png")), None),
                "roughness": next((n for n in names if n.endswith("_Roughness.png")), None),
            }
            for kind, member in match_map.items():
                if not member:
                    raise RuntimeError(f"ambientCG {asset_id} zip missing {kind} in {names}")
                raw = zf.read(member)
                verify_png(raw, member)
                expected_paths[kind].write_bytes(raw)

    recorded_files: Dict[str, Dict] = {}
    for kind, out_path in expected_paths.items():
        recorded_files[kind] = {
            "path": str(out_path),
            "filename": out_path.name,
            "url": zip_url,
            "zip_sha256": zip_sha,
            "sha256": sha256_file(out_path),
            "bytes": out_path.stat().st_size,
            "format": "png",
        }

    return {
        "slot": slot,
        "provider": "ambientCG",
        "asset_id": asset_id,
        "name": asset.get("displayName", asset_id),
        "authors": ["Lennart Demes (ambientCG)"],
        "license": "CC0 1.0 Universal (Public Domain)",
        "license_url": "https://docs.ambientcg.com/license/",
        "source_url": f"https://ambientcg.com/view?id={asset_id}",
        "usage": spec["usage"],
        "export_to_world_textures": spec["export_to_world_textures"] == "true",
        "files": recorded_files,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Fetch verified CC0 PBR textures for Scanmon NYC.")
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=Path("/tmp/scanmon_cc0_cache"),
        help="Local cache directory for raw CC0 downloads and manifest JSON.",
    )
    parser.add_argument(
        "--textures-out",
        type=Path,
        default=Path("client/godot-app/assets/world/textures"),
        help="Destination directory for exported world textures.",
    )
    args = parser.parse_args()

    cache_dir = args.cache_dir.resolve()
    textures_out = args.textures_out.resolve()
    cache_dir.mkdir(parents=True, exist_ok=True)
    textures_out.mkdir(parents=True, exist_ok=True)

    print(f"[fetch_cc0_assets] Cache: {cache_dir}")
    print(f"[fetch_cc0_assets] Output textures: {textures_out}")

    manifest_entries: List[Dict] = []

    for spec in POLYHAVEN_ASSETS:
        entry = fetch_polyhaven_asset(spec, cache_dir)
        manifest_entries.append(entry)

    for spec in AMBIENTCG_ASSETS:
        entry = fetch_ambientcg_asset(spec, cache_dir)
        manifest_entries.append(entry)

    # Copy direct world textures (build_nyc_assets.py will further calibrate sRGB luminance)
    copied = 0
    for entry in manifest_entries:
        if not entry["export_to_world_textures"]:
            continue
        for kind in ("albedo", "normal", "roughness"):
            src = Path(entry["files"][kind]["path"])
            dst = textures_out / f"{entry['slot']}_{kind}.png"
            shutil.copy2(src, dst)
            copied += 1

    manifest = {
        "schema": "scanmon.cc0_asset_manifest.v1",
        "generated_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "license_policy": "CC0 1.0 Universal (Public Domain) ONLY",
        "asset_count": len(manifest_entries),
        "assets": manifest_entries,
    }
    manifest_path = cache_dir / "cc0_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    print(f"[fetch_cc0_assets] Done: {len(manifest_entries)} CC0 sets fetched, {copied} world PNGs staged.")
    print(f"[fetch_cc0_assets] Manifest written to {manifest_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
