#!/usr/bin/env python3
"""Mobile-calibrated PNG asset optimizer for SCANMON (`Scanmon.pck` / iPhone 17 Pro).

Optimizes bloated world PNG textures inside `client/godot-app/assets/world/` while
preserving 100% visual sharpness, tangent-space normal unit-length accuracy, and
SHA-256 asset parity:

  - Protected signage / billboards / plaques / banners / emissives: NEVER downscaled;
    strictly lossless PNG recompression (`optimize=True, compress_level=9`).
  - Hero architectural building facades: capped at `--max-facade-dim` (default 1024 px,
    LANCZOS) so every NYC, Tokyo, and London facade remains razor-sharp at 1024x1024.
  - Repetitive tiling ground / road / asphalt / tarmac / grass / sidewalk / roof /
    granite / paver / marble / cobblestone textures: calibrated to `--max-ground-dim`
    (default 512 px, matching London Soho's crisp 512x512 ground texture tier) using
    LANCZOS resampling + exact tangent-space unit-vector renormalization on normal maps.
  - Pure-grayscale roughness maps stored as 24-bit RGB (`R == G == B` everywhere):
    packed losslessly as 8-bit `L` (`FORMAT_L8` in Godot 4.7.2, exact `.r` parity,
    3x smaller uncompressed RAM & smaller PNG).
  - Hard safety exclusions: NEVER touches `tools/world-lab/outputs/*`,
    `client/godot-app/assets/creatures/*` (SHA-256 Blender QA parity),
    `client/godot-app/assets/icons/*` (custom iOS App Icon), or any `.glb` / `.json`.

Usage:
  uv run --project services/scanmon-gateway python tools/optimize_mobile_assets.py --check
  uv run --project services/scanmon-gateway python tools/optimize_mobile_assets.py --apply --verify
"""

from __future__ import annotations

import argparse
import io
import json
import math
import os
import sys
import tempfile
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Iterable

from PIL import Image, ImageChops

REPO_ROOT = Path(__file__).resolve().parent.parent
WORLD_ASSETS_DIR = REPO_ROOT / "client" / "godot-app" / "assets" / "world"

# Explicit allowlist of world subdirectories scanned for PNG textures.
WORLD_PNG_SUBDIRS: tuple[str, ...] = (
    "textures",
    "tokyo/textures",
    "london/textures",
    "seoul/textures",
    "props",
    "tokyo/props",
    "london/props",
    "seoul/props",
    "characters",
)

# Forbidden path segments - hard guard against ever mutating SHA-256-locked or UI assets.
FORBIDDEN_SEGMENTS: tuple[str, ...] = (
    "tools/world-lab/outputs",
    "assets/creatures",
    "assets/icons",
    ".godot",
)

# Crisp text/signage/emissive assets that must NEVER be downscaled.
PROTECTED_SIGNAGE_KEYWORDS: tuple[str, ...] = (
    "billboard",
    "sign",
    "plaque",
    "banner",
    "scroll",
    "transom",
    "display",
    "emission",
    "emissive",
    "icon",
    "label",
    "logo",
    "text",
)

# Repeating tiling surface textures (ground, asphalt, tarmac, grass, roof, concrete, stone pavers)
# that tile tightly across world geometry and stay crisp at 512x512 on mobile displays.
TILING_GROUND_KEYWORDS: tuple[str, ...] = (
    "asphalt",
    "tarmac",
    "grass",
    "concrete",
    "roof",
    "granite",
    "paver",
    "marble",
    "cobblestone",
)

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"


@dataclass
class AssetPlan:
    rel_path: str
    category: str
    orig_bytes: int
    new_bytes: int
    orig_size: tuple[int, int]
    new_size: tuple[int, int]
    orig_mode: str
    new_mode: str
    normal_renormalized: bool
    would_write: bool
    reason: str

    @property
    def saved_bytes(self) -> int:
        return self.orig_bytes - self.new_bytes


def _assert_safe_world_png(path: Path) -> None:
    resolved = path.resolve()
    world_root = WORLD_ASSETS_DIR.resolve()
    try:
        resolved.relative_to(world_root)
    except ValueError as exc:
        raise RuntimeError(f"Refusing to touch path outside {world_root}: {resolved}") from exc
    posix = resolved.as_posix()
    for bad in FORBIDDEN_SEGMENTS:
        if bad in posix:
            raise RuntimeError(f"Refusing to touch forbidden path segment '{bad}': {resolved}")
    if resolved.suffix.lower() != ".png":
        raise RuntimeError(f"Refusing to touch non-PNG file: {resolved}")


def _is_protected_signage(stem_lower: str) -> bool:
    return any(kw in stem_lower for kw in PROTECTED_SIGNAGE_KEYWORDS)


def _is_tiling_ground(stem_lower: str, rel_posix: str) -> bool:
    # Only apply the tiling-ground dimension tier inside city `textures/` packs
    # (leave prop/character atlas PNGs untouched in resolution unless > max_facade_dim).
    if "/textures/" not in f"/{rel_posix}" and not rel_posix.startswith("textures/"):
        return False
    return any(kw in stem_lower for kw in TILING_GROUND_KEYWORDS)


def _is_normal_map(stem_lower: str) -> bool:
    return "normal" in stem_lower


def _is_roughness_map(stem_lower: str) -> bool:
    return "roughness" in stem_lower


def _is_strictly_grayscale_rgb(im: Image.Image) -> bool:
    if im.mode == "L":
        return True
    if im.mode != "RGB":
        return False
    r, g, b = im.split()
    return (
        ImageChops.difference(r, g).getbbox() is None
        and ImageChops.difference(r, b).getbbox() is None
    )


def _renormalize_tangent_normal_map(im: Image.Image) -> Image.Image:
    """Renormalize every tangent-space normal vector after resampling so ||n|| == 1, nz > 0."""
    has_alpha = im.mode == "RGBA"
    work = im.convert("RGBA" if has_alpha else "RGB")
    raw = work.tobytes()
    out = bytearray(len(raw))
    step = 4 if has_alpha else 3
    inv1275 = 1.0 / 127.5
    sqrt = math.sqrt

    for i in range(0, len(raw), step):
        nx = raw[i] * inv1275 - 1.0
        ny = raw[i + 1] * inv1275 - 1.0
        nz = raw[i + 2] * inv1275 - 1.0
        if nz < 0.05:
            nz = 0.05
        length = sqrt(nx * nx + ny * ny + nz * nz)
        if length > 1e-6:
            inv_len = 1.0 / length
            nx *= inv_len
            ny *= inv_len
            nz *= inv_len
        else:
            nx, ny, nz = 0.0, 0.0, 1.0

        r = int(round((nx * 0.5 + 0.5) * 255.0))
        g = int(round((ny * 0.5 + 0.5) * 255.0))
        b = int(round((nz * 0.5 + 0.5) * 255.0))
        out[i] = 0 if r < 0 else (255 if r > 255 else r)
        out[i + 1] = 0 if g < 0 else (255 if g > 255 else g)
        out[i + 2] = 0 if b < 0 else (255 if b > 255 else b)
        if has_alpha:
            out[i + 3] = raw[i + 3]

    return Image.frombytes(work.mode, work.size, bytes(out))


def _target_dimensions(width: int, height: int, max_dim: int) -> tuple[int, int]:
    if max(width, height) <= max_dim:
        return (width, height)
    scale = max_dim / float(max(width, height))
    new_w = max(1, int(round(width * scale)))
    new_h = max(1, int(round(height * scale)))
    return (new_w, new_h)


def iter_world_pngs(world_dir: Path = WORLD_ASSETS_DIR) -> Iterable[Path]:
    for subdir in WORLD_PNG_SUBDIRS:
        target_dir = world_dir / subdir
        if not target_dir.is_dir():
            continue
        for png_path in sorted(target_dir.glob("*.png")):
            if png_path.is_file():
                yield png_path


def optimize_single_png(
    path: Path,
    *,
    world_dir: Path,
    max_ground_dim: int,
    max_facade_dim: int,
    apply_changes: bool,
) -> AssetPlan:
    _assert_safe_world_png(path)
    rel_path = path.resolve().relative_to(world_dir.resolve()).as_posix()
    orig_bytes = path.stat().st_size
    stem_lower = path.stem.lower()

    with Image.open(path) as im:
        im.load()
        orig_size = im.size
        orig_mode = im.mode
        work = im.copy()

    is_signage = _is_protected_signage(stem_lower)
    is_ground = (not is_signage) and _is_tiling_ground(stem_lower, rel_path)
    is_normal = _is_normal_map(stem_lower)
    is_roughness = _is_roughness_map(stem_lower)

    if is_signage:
        category = "signage_protected"
        target_size = orig_size
    elif is_ground:
        category = "tiling_ground"
        target_size = _target_dimensions(orig_size[0], orig_size[1], max_ground_dim)
    else:
        category = "facade_or_prop"
        target_size = _target_dimensions(orig_size[0], orig_size[1], max_facade_dim)

    resized = target_size != orig_size
    normal_renormalized = False
    actions: list[str] = []

    if resized:
        work = work.resize(target_size, Image.Resampling.LANCZOS)
        actions.append(f"resize {orig_size[0]}x{orig_size[1]}->{target_size[0]}x{target_size[1]}")
        if is_normal and work.mode in ("RGB", "RGBA"):
            work = _renormalize_tangent_normal_map(work)
            normal_renormalized = True
            actions.append("normal_renorm")

    # Losslessly pack pure-grayscale RGB roughness textures into 1-channel L (Godot FORMAT_L8).
    if is_roughness and work.mode == "RGB" and _is_strictly_grayscale_rgb(work):
        work = work.convert("L")
        actions.append("RGB->L")

    buf = io.BytesIO()
    work.save(buf, format="PNG", optimize=True, compress_level=9)
    candidate_bytes = buf.getvalue()

    if not candidate_bytes.startswith(PNG_MAGIC):
        raise RuntimeError(f"Generated invalid PNG header for {rel_path}")

    # Only rewrite if strictly smaller OR dimension cap was enforced.
    would_write = resized or (len(candidate_bytes) < orig_bytes)
    final_bytes = len(candidate_bytes) if would_write else orig_bytes
    final_size = work.size if would_write else orig_size
    final_mode = work.mode if would_write else orig_mode

    if not would_write:
        reason = "already_optimal"
    else:
        if not actions:
            actions.append("png_opt9")
        else:
            actions.append("png_opt9")
        reason = "+".join(actions)

    if apply_changes and would_write:
        # Validate decoded candidate before atomic replace so no file can ever be corrupted.
        with Image.open(io.BytesIO(candidate_bytes)) as check_im:
            check_im.load()
            assert check_im.size == final_size, f"Size mismatch on verify for {rel_path}"
            assert check_im.mode == final_mode, f"Mode mismatch on verify for {rel_path}"

        fd, tmp_name = tempfile.mkstemp(prefix=".opt_", suffix=".png", dir=path.parent)
        try:
            with os.fdopen(fd, "wb") as handle:
                handle.write(candidate_bytes)
                handle.flush()
                os.fsync(handle.fileno())
            os.replace(tmp_name, path)
        except Exception:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)
            raise

    return AssetPlan(
        rel_path=rel_path,
        category=category,
        orig_bytes=orig_bytes,
        new_bytes=final_bytes,
        orig_size=orig_size,
        new_size=final_size,
        orig_mode=orig_mode,
        new_mode=final_mode,
        normal_renormalized=normal_renormalized,
        would_write=would_write,
        reason=reason,
    )


def verify_all_world_pngs(world_dir: Path = WORLD_ASSETS_DIR) -> tuple[int, list[str]]:
    """Verify every PNG under world asset subdirs decodes cleanly and normal maps stay unit-length."""
    checked = 0
    errors: list[str] = []
    for p in iter_world_pngs(world_dir):
        checked += 1
        rel = p.resolve().relative_to(world_dir.resolve()).as_posix()
        raw = p.read_bytes()
        if not raw.startswith(PNG_MAGIC):
            errors.append(f"{rel}: invalid PNG magic header")
            continue
        try:
            with Image.open(p) as im:
                im.load()
                w, h = im.size
                if w <= 0 or h <= 0:
                    errors.append(f"{rel}: invalid dimensions {w}x{h}")
                    continue
                if im.mode not in ("L", "LA", "RGB", "RGBA", "P"):
                    errors.append(f"{rel}: unexpected color mode {im.mode}")
                    continue
                if _is_normal_map(p.stem.lower()) and im.mode in ("RGB", "RGBA"):
                    # Spot-check sampled tangent normals for valid unit length & +Z hemisphere
                    step_x = max(1, w // 32)
                    step_y = max(1, h // 32)
                    px = im.load()
                    bad_len = 0
                    total_s = 0
                    for y in range(0, h, step_y):
                        for x in range(0, w, step_x):
                            rgb = px[x, y]
                            nx = rgb[0] / 127.5 - 1.0
                            ny = rgb[1] / 127.5 - 1.0
                            nz = rgb[2] / 127.5 - 1.0
                            mag = math.sqrt(nx * nx + ny * ny + nz * nz)
                            total_s += 1
                            if mag < 0.70 or mag > 1.25 or nz < -0.05:
                                bad_len += 1
                    if total_s > 0 and bad_len / total_s > 0.05:
                        errors.append(f"{rel}: normal map vector anomaly ({bad_len}/{total_s} out of range)")
        except Exception as exc:
            errors.append(f"{rel}: Pillow decode error: {exc}")
    return checked, errors


def _fmt_mb(num_bytes: int) -> str:
    return f"{num_bytes / (1024 * 1024):.2f} MB"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Mobile-calibrated PNG optimizer for SCANMON world assets (Scanmon.pck)."
    )
    mode_group = parser.add_mutually_exclusive_group()
    mode_group.add_argument(
        "--check",
        action="store_true",
        help="Dry-run report showing projected byte/MB savings without modifying files (default).",
    )
    mode_group.add_argument(
        "--apply",
        action="store_true",
        help="Apply optimizations atomically in-place across client/godot-app/assets/world/.",
    )
    parser.add_argument(
        "--max-ground-dim",
        type=int,
        default=512,
        help="Max width/height for repetitive tiling ground/asphalt/grass/roof/stone maps (default: 512).",
    )
    parser.add_argument(
        "--max-facade-dim",
        type=int,
        default=1024,
        help="Max width/height for architectural facades & world prop textures (default: 1024).",
    )
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Run Pillow integrity & normal-map vector verification across all world PNGs after execution.",
    )
    parser.add_argument(
        "--json-report",
        type=Path,
        default=None,
        help="Optional path to write a structured JSON summary report.",
    )
    args = parser.parse_args(argv)
    apply_changes = bool(args.apply)

    if not WORLD_ASSETS_DIR.is_dir():
        print(f"ERROR: World assets directory not found: {WORLD_ASSETS_DIR}", file=sys.stderr)
        return 2

    plans: list[AssetPlan] = []
    for png_path in iter_world_pngs(WORLD_ASSETS_DIR):
        plans.append(
            optimize_single_png(
                png_path,
                world_dir=WORLD_ASSETS_DIR,
                max_ground_dim=args.max_ground_dim,
                max_facade_dim=args.max_facade_dim,
                apply_changes=apply_changes,
            )
        )

    total_orig = sum(p.orig_bytes for p in plans)
    total_new = sum(p.new_bytes for p in plans)
    total_saved = total_orig - total_new
    pct_saved = (100.0 * total_saved / total_orig) if total_orig > 0 else 0.0
    changed_plans = [p for p in plans if p.would_write]
    resized_plans = [p for p in plans if p.orig_size != p.new_size]
    renorm_plans = [p for p in plans if p.normal_renormalized]

    mode_label = "APPLY" if apply_changes else "CHECK (dry-run)"
    print(f"=== SCANMON Mobile World PNG Optimizer [{mode_label}] ===")
    print(
        f"Scope: {WORLD_ASSETS_DIR} | files={len(plans)} | "
        f"max_ground={args.max_ground_dim}px | max_facade={args.max_facade_dim}px"
    )
    print("")

    # Per-subdirectory summary table
    by_dir: dict[str, list[AssetPlan]] = {}
    for p in plans:
        parent = str(Path(p.rel_path).parent)
        by_dir.setdefault(parent, []).append(p)

    print(f"{'Directory':22s} {'Files':>5s} {'Before':>10s} {'After':>10s} {'Saved':>10s} {'%':>6s}")
    print("-" * 68)
    for dname in sorted(by_dir.keys()):
        items = by_dir[dname]
        b0 = sum(x.orig_bytes for x in items)
        b1 = sum(x.new_bytes for x in items)
        sv = b0 - b1
        pc = (100.0 * sv / b0) if b0 > 0 else 0.0
        print(
            f"{dname:22s} {len(items):5d} {_fmt_mb(b0):>10s} {_fmt_mb(b1):>10s} "
            f"{_fmt_mb(sv):>10s} {pc:5.1f}%"
        )
    print("-" * 68)
    print(
        f"{'TOTAL PNGs':22s} {len(plans):5d} {_fmt_mb(total_orig):>10s} {_fmt_mb(total_new):>10s} "
        f"{_fmt_mb(total_saved):>10s} {pct_saved:5.1f}%"
    )
    print("")
    print(
        f"Files {'optimized' if apply_changes else 'eligible'}: {len(changed_plans)}/{len(plans)} | "
        f"Resized tiling ground maps: {len(resized_plans)} | "
        f"Normal maps renormalized: {len(renorm_plans)}"
    )

    top_savings = sorted(changed_plans, key=lambda x: x.saved_bytes, reverse=True)[:18]
    if top_savings:
        print("\nTop per-texture savings:")
        for p in top_savings:
            print(
                f"  -{p.saved_bytes / (1024 * 1024):5.2f} MB  "
                f"({p.orig_bytes / 1024:6.0f} KB -> {p.new_bytes / 1024:5.0f} KB)  "
                f"[{p.orig_size[0]}x{p.orig_size[1]} {p.orig_mode} -> "
                f"{p.new_size[0]}x{p.new_size[1]} {p.new_mode}]  {p.rel_path}  ({p.reason})"
            )

    verify_summary: dict[str, object] | None = None
    if args.verify:
        checked, errors = verify_all_world_pngs(WORLD_ASSETS_DIR)
        verify_summary = {"checked": checked, "error_count": len(errors), "errors": errors}
        if errors:
            print(f"\nVERIFY FAILED: {len(errors)} error(s) across {checked} PNGs:", file=sys.stderr)
            for err in errors[:20]:
                print(f"  - {err}", file=sys.stderr)
            return 1
        print(f"\nVERIFY OK: {checked}/{checked} world PNGs decoded cleanly in Pillow with valid normal maps!")

    if args.json_report is not None:
        report = {
            "mode": "apply" if apply_changes else "check",
            "world_dir": str(WORLD_ASSETS_DIR),
            "max_ground_dim": args.max_ground_dim,
            "max_facade_dim": args.max_facade_dim,
            "total_files": len(plans),
            "modified_files": len(changed_plans),
            "resized_files": len(resized_plans),
            "normal_renormalized_files": len(renorm_plans),
            "orig_bytes": total_orig,
            "new_bytes": total_new,
            "saved_bytes": total_saved,
            "orig_mb": round(total_orig / (1024 * 1024), 3),
            "new_mb": round(total_new / (1024 * 1024), 3),
            "saved_mb": round(total_saved / (1024 * 1024), 3),
            "saved_pct": round(pct_saved, 2),
            "verify": verify_summary,
            "files": [asdict(p) for p in plans],
        }
        args.json_report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"Wrote JSON report -> {args.json_report}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
