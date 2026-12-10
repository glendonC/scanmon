"""Capability-oriented VisionToIRProvider Protocol & hardened Pillow image precheck.

Enforces:
  - MAX_UPLOAD_BYTES = 262_144 (256 KiB)
  - Image.MAX_IMAGE_PIXELS = 1_000_000 (decompression bomb defense)
  - Optional exact (784, 784) resolution check
  - Full EXIF/GPS/TIFF/ICC metadata stripping in RAM only
  - Deterministic 256-bit perceptual hash + foreground CIELAB palette + aspect/scale buckets
"""

from __future__ import annotations

import io
import logging
import math
import os
import warnings
from collections.abc import Callable
from contextvars import ContextVar
from dataclasses import dataclass
from typing import Any, Protocol, runtime_checkable

from PIL import Image, UnidentifiedImageError

from scanmon_gateway.config import EXPECTED_IMAGE_SIZE, MAX_IMAGE_PIXELS, MAX_UPLOAD_BYTES
from scanmon_gateway.domain.color_math import srgb_u8_to_cielab
from scanmon_gateway.domain.models import LabColorEntry, PhysicalIR

# Enforce Pillow decompression bomb ceiling globally at module import
Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS


DEFAULT_ANTHROPIC_MESSAGES_URL = "https://api.anthropic.com/v1/messages"
# Names another URL for every model call (a local stand-in for the model in a load test).
# The API key is sent to whatever URL this names, so it is set only by whoever runs the server.
MODEL_URL_ENV = "SCANMON_ANTHROPIC_MESSAGES_URL"


def anthropic_messages_url() -> str:
    """Where model calls are sent: the real Messages API unless the environment names another URL."""
    override = (os.getenv(MODEL_URL_ENV) or "").strip()
    if not override:
        return DEFAULT_ANTHROPIC_MESSAGES_URL
    if not override.startswith(("http://", "https://")):
        raise ValueError(f"{MODEL_URL_ENV} must be an http or https URL, got {override!r}")
    return override


# Where a scan hears of model spend that no result will carry back to it: an attempt whose
# stream was cut, or a whole reply that could not be used. Set by the scan for its own task.
spend_sink: ContextVar[Callable[["ProviderMeta"], None] | None] = ContextVar(
    "scanmon_spend_sink", default=None
)


# When the scan in progress will be stopped, on the `time.monotonic()` clock. Set by the scan
# for its own task; None outside a scan. A model call checks it before each attempt so that it
# does not start, and pay for, an attempt the scan has no time left to finish.
scan_deadline: ContextVar[float | None] = ContextVar("scanmon_scan_deadline", default=None)


def report_unreturned_spend(meta: "ProviderMeta") -> None:
    """Tell the scan in progress about a paid call whose cost no result will carry."""
    sink = spend_sink.get()
    if sink is None:
        return
    try:
        sink(meta)
    except Exception:  # noqa: BLE001 - the ledger must not turn one failure into another
        logging.getLogger("uvicorn.error").exception("model spend could not be recorded")


class GatewayProviderError(Exception):
    """Base error for vision precheck and provider failures."""


class PayloadTooLargeError(GatewayProviderError):
    """Raised when uploaded payload exceeds MAX_UPLOAD_BYTES."""


class DecompressionBombError(GatewayProviderError):
    """Raised when an image exceeds MAX_IMAGE_PIXELS (decompression bomb)."""


class ImagePrecheckError(GatewayProviderError):
    """Raised when an uploaded image fails decoding or dimension checks."""


class ProviderAuthError(GatewayProviderError):
    """Raised when a remote provider API key is missing or unauthorized."""


class SpendLimitReachedError(GatewayProviderError):
    """Raised immediately (never retried) when Anthropic returns enforced_spend_limit_reached."""


class ProviderTransientError(GatewayProviderError):
    """Raised when a remote provider fails after exhausting bounded retries."""


class ProviderSchemaError(GatewayProviderError):
    """Raised when provider output fails strict PhysicalIR schema validation."""


def complete_text_or_raise(body_json: dict[str, Any], *, label: str) -> str:
    """Join the text blocks of a Messages API reply, refusing a reply that is not whole.

    `max_tokens` caps thinking plus visible text, so a reply that stops for that reason
    carries truncated JSON, and a declined request carries no usable JSON at all.
    """
    stop_reason = body_json.get("stop_reason")
    if stop_reason == "max_tokens":
        usage = body_json.get("usage") or {}
        raise ProviderSchemaError(
            f"{label} reply was cut off at the max_tokens limit "
            f"(output_tokens={usage.get('output_tokens')}); raise max_tokens for this call"
        )
    if stop_reason == "refusal":
        details = body_json.get("stop_details")
        category = details.get("category") if isinstance(details, dict) else None
        raise ProviderSchemaError(f"{label} request was declined by the model (category={category})")
    return "".join(
        str(block.get("text", ""))
        for block in body_json.get("content", [])
        if isinstance(block, dict) and block.get("type") == "text"
    )


@dataclass(frozen=True, slots=True)
class ProviderMeta:
    """Telemetry and cost metadata for every VisionToIRProvider invocation."""

    provider_name: str
    model_id: str
    is_mock: bool
    input_tokens: int
    output_tokens: int
    cache_read_tokens: int
    cache_creation_tokens: int
    cost_micro_usd: int
    latency_ms: int
    request_id: str | None = None


@dataclass(frozen=True, slots=True)
class ImagePrecheckResult:
    """Deterministic image features & EXIF-stripped RAM-only WebP bytes."""

    width: int
    height: int
    original_format: str
    byte_size: int
    pdq_hash_hex: str
    aspect_ratio: float
    aspect_bucket: str
    solidity: float
    symmetry_score: float
    dominant_lab: tuple[float, float, float]
    dominant_lab_bucket: str
    palette_cielab: list[LabColorEntry]
    mean_luma: float
    contrast_std: float
    specular_highlight_ratio: float
    edge_energy: float
    exif_stripped_bytes: bytes


@dataclass(frozen=True, slots=True)
class VisionToIRResult:
    """Pair of validated PhysicalIR and provider cost/latency metadata."""

    ir: PhysicalIR
    meta: ProviderMeta
    # The kind of object, by archetype key, that the model picked from the list of known kinds
    # it was given. None when it picked none, was given no list, or named a key not on it.
    known_kind: str | None = None


@runtime_checkable
class VisionToIRProvider(Protocol):
    """Capability port converting a RAM-only EXIF-stripped foreground crop into PhysicalIR."""

    provider_name: str
    model_id: str
    is_mock: bool

    async def extract_ir(
        self,
        image_bytes: bytes,
        scan_id: str,
        precheck: ImagePrecheckResult,
        *,
        scale_cm_hint: float | None = None,
        sensor_depth_available: bool = False,
        origin_h3_cell: str | None = None,
    ) -> VisionToIRResult:
        ...


def pdq_hamming_distance(hash_a_hex: str, hash_b_hex: str) -> int:
    """Compute exact 256-bit Hamming distance between two 64-hex-char PDQ hashes."""
    return (int(hash_a_hex, 16) ^ int(hash_b_hex, 16)).bit_count()


def scale_band_from_cm(estimated_longest_axis_cm: float | None) -> str:
    """Coarse metric scale band for collision-safe cache bucketing."""
    if estimated_longest_axis_cm is None:
        return "unknown"
    if estimated_longest_axis_cm < 8.0:
        return "micro_lt8cm"
    if estimated_longest_axis_cm < 20.0:
        return "handheld_8_20cm"
    if estimated_longest_axis_cm < 50.0:
        return "tabletop_20_50cm"
    if estimated_longest_axis_cm < 140.0:
        return "furniture_50_140cm"
    return "large_ge140cm"


def aspect_bucket_from_ratio(aspect_ratio: float) -> str:
    """Quantize aspect ratio into stable buckets for cache indexing."""
    if aspect_ratio < 0.65:
        return "tall_narrow"
    if aspect_ratio < 0.88:
        return "portrait"
    if aspect_ratio <= 1.15:
        return "square"
    if aspect_ratio <= 1.65:
        return "landscape"
    return "wide_elongated"


def lab_bucket_from_lab(L: float, a: float, b: float) -> str:
    """Quantize dominant CIELAB color into coarse perceptual buckets (step 15 in L, 20 in a/b)."""
    l_bin = int(max(0, min(6, L // 15.0)))
    a_bin = int(max(-6, min(6, round(a / 20.0))))
    b_bin = int(max(-6, min(6, round(b / 20.0))))
    return f"L{l_bin}_a{a_bin}_b{b_bin}"


# Precomputed 16x32 separable DCT-II basis for genuine 256-bit PDQ perceptual hashing
_PDQ_N = 32
_PDQ_K = 16
_DCT_BASIS: tuple[tuple[float, ...], ...] = tuple(
    tuple(
        math.cos(math.pi * (2 * n + 1) * (k + 1) / (2 * _PDQ_N))
        for n in range(_PDQ_N)
    )
    for k in range(_PDQ_K)
)


def _compute_perceptual_hash_256(rgb_img: Image.Image) -> str:
    """Compute a genuine 256-bit 2D DCT PDQ perceptual hash (64 hex chars).

    Projects a 32x32 luminance downsample onto the 16x16 low-frequency AC 2D DCT
    coefficients (frequencies 1..16 in both X and Y) and thresholds against the
    median coefficient -> balanced 256-bit fingerprint resilient to compression/exposure
    jitter while separating distinct object geometries cleanly.
    """
    small = rgb_img.convert("L").resize((_PDQ_N, _PDQ_N), Image.Resampling.BILINEAR)
    raw = list(small.get_flattened_data())
    rows = [raw[y * _PDQ_N : (y + 1) * _PDQ_N] for y in range(_PDQ_N)]

    # 1D horizontal DCT: 32 rows -> 32 x 16
    horiz: list[list[float]] = []
    for y in range(_PDQ_N):
        r = rows[y]
        horiz.append(
            [sum(r[x] * basis_row[x] for x in range(_PDQ_N)) for basis_row in _DCT_BASIS]
        )

    # 1D vertical DCT: 32 x 16 -> 16 x 16 = 256 coefficients
    coeffs: list[float] = []
    for ky in range(_PDQ_K):
        b_y = _DCT_BASIS[ky]
        for kx in range(_PDQ_K):
            coeffs.append(sum(horiz[y][kx] * b_y[y] for y in range(_PDQ_N)))

    sorted_c = sorted(coeffs)
    median = 0.5 * (sorted_c[127] + sorted_c[128])
    bits = 0
    for c in coeffs:
        bits = (bits << 1) | (1 if c > median else 0)
    return f"{bits:064x}"


def _extract_foreground_stats(
    rgb_img: Image.Image,
) -> tuple[float, float, float, list[LabColorEntry], float, float, float, float]:
    """Compute silhouette cues, dominant CIELAB palette, luma/contrast, specular & edge energy."""
    # Work on deterministic 64x64 thumbnail for sub-millisecond feature extraction
    thumb = rgb_img.resize((64, 64), Image.Resampling.BILINEAR)
    pixels = list(thumb.get_flattened_data())

    # Detect neutral #808080 foreground matte pixels (within tolerance +-6 per channel)
    fg_coords: list[tuple[int, int]] = []
    fg_pixels: list[tuple[int, int, int]] = []
    for idx, (r, g, b) in enumerate(pixels):
        is_matte = abs(r - 128) <= 6 and abs(g - 128) <= 6 and abs(b - 128) <= 6
        if not is_matte:
            x = idx % 64
            y = idx // 64
            fg_coords.append((x, y))
            fg_pixels.append((r, g, b))

    # Fallback to full frame if image itself is uniformly near #808080
    if len(fg_pixels) < 32:
        fg_pixels = list(pixels)
        fg_coords = [(idx % 64, idx // 64) for idx in range(len(pixels))]

    xs = [c[0] for c in fg_coords]
    ys = [c[1] for c in fg_coords]
    bw = max(1, (max(xs) - min(xs) + 1))
    bh = max(1, (max(ys) - min(ys) + 1))
    aspect_ratio = round(max(0.1, min(10.0, bw / bh)), 4)
    solidity = round(max(0.05, min(1.0, len(fg_coords) / float(bw * bh))), 4)

    # Horizontal symmetry over foreground mask
    fg_set = set(fg_coords)
    cx2 = min(xs) + max(xs)
    sym_hits = sum(1 for (x, y) in fg_coords if (cx2 - x, y) in fg_set)
    symmetry_score = round(max(0.0, min(1.0, sym_hits / float(len(fg_coords)))), 4)

    # Quantize foreground colors into 4 coarse RGB bins -> convert exact bin centroids to CIELAB
    buckets: dict[tuple[int, int, int], list[int]] = {}
    lumas: list[float] = []
    specular_count = 0
    for r, g, b in fg_pixels:
        luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
        lumas.append(luma)
        if luma > 0.88 and max(r, g, b) - min(r, g, b) < 35:
            specular_count += 1
        key = (r >> 5, g >> 5, b >> 5)
        acc = buckets.get(key)
        if acc is None:
            buckets[key] = [r, g, b, 1]
        else:
            acc[0] += r
            acc[1] += g
            acc[2] += b
            acc[3] += 1

    ranked = sorted(buckets.values(), key=lambda v: (-v[3], -v[0], -v[1], -v[2]))[:4]
    top_total = sum(v[3] for v in ranked)
    palette: list[LabColorEntry] = []
    for r_sum, g_sum, b_sum, cnt in ranked:
        r_avg = int(round(r_sum / cnt))
        g_avg = int(round(g_sum / cnt))
        b_avg = int(round(b_sum / cnt))
        L, a, b_lab = srgb_u8_to_cielab(r_avg, g_avg, b_avg)
        weight = max(0.01, min(1.0, round(cnt / float(top_total), 4)))
        palette.append(
            LabColorEntry(
                L=round(L, 2),
                a=round(a, 2),
                b=round(b_lab, 2),
                area_weight=weight,
            )
        )

    mean_luma = sum(lumas) / len(lumas)
    var = sum((lv - mean_luma) ** 2 for lv in lumas) / len(lumas)
    contrast_std = math.sqrt(var)
    specular_ratio = specular_count / float(len(fg_pixels))

    # Gradient / edge energy on 64x64 grayscale
    gray = list(thumb.convert("L").get_flattened_data())
    edge_acc = 0
    edge_cnt = 0
    for y in range(63):
        row = y * 64
        for x in range(63):
            c = gray[row + x]
            edge_acc += abs(c - gray[row + x + 1]) + abs(c - gray[row + 64 + x])
            edge_cnt += 2
    edge_energy = min(1.0, (edge_acc / float(max(1, edge_cnt))) / 64.0)

    return (
        aspect_ratio,
        solidity,
        symmetry_score,
        palette,
        round(mean_luma, 4),
        round(contrast_std, 4),
        round(specular_ratio, 4),
        round(edge_energy, 4),
    )


def run_image_precheck(
    image_bytes: bytes,
    *,
    require_exact_784: bool = True,
) -> ImagePrecheckResult:
    """Validate upload bounds, guard against decompression bombs, strip EXIF, extract features."""
    if not image_bytes:
        raise ImagePrecheckError("Empty image payload")
    if len(image_bytes) > MAX_UPLOAD_BYTES:
        raise PayloadTooLargeError(
            f"Image payload {len(image_bytes)} bytes exceeds hard cap {MAX_UPLOAD_BYTES} bytes"
        )

    Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS

    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(image_bytes)) as img:
                orig_format = (img.format or "UNKNOWN").upper()
                width, height = img.size
                if width * height > MAX_IMAGE_PIXELS:
                    raise DecompressionBombError(
                        f"Image pixels {width}x{height}={width * height} exceeds cap {MAX_IMAGE_PIXELS}"
                    )
                if require_exact_784 and (width, height) != EXPECTED_IMAGE_SIZE:
                    raise ImagePrecheckError(
                        f"Expected exact {EXPECTED_IMAGE_SIZE[0]}x{EXPECTED_IMAGE_SIZE[1]} crop, got {width}x{height}"
                    )
                # Force full decode in RAM now (catches truncated/corrupt/bomb images)
                rgb_img = img.convert("RGB")
    except (Image.DecompressionBombError, Image.DecompressionBombWarning) as exc:
        raise DecompressionBombError(f"Decompression bomb rejected: {exc}") from exc
    except (PayloadTooLargeError, DecompressionBombError, ImagePrecheckError):
        raise
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise ImagePrecheckError(f"Invalid or corrupted image: {exc}") from exc

    # Re-encode clean pixel buffer to WebP in RAM only -> strips ALL EXIF, GPS, TIFF, XMP, ICC
    clean_img = Image.new("RGB", rgb_img.size)
    clean_img.paste(rgb_img)
    buf = io.BytesIO()
    clean_img.save(buf, format="WEBP", quality=85, method=4)
    exif_stripped_bytes = buf.getvalue()

    pdq_hex = _compute_perceptual_hash_256(clean_img)
    (
        aspect_ratio,
        solidity,
        symmetry_score,
        palette,
        mean_luma,
        contrast_std,
        specular_ratio,
        edge_energy,
    ) = _extract_foreground_stats(clean_img)

    dom = palette[0]
    dominant_lab = (dom.L, dom.a, dom.b)

    return ImagePrecheckResult(
        width=width,
        height=height,
        original_format=orig_format,
        byte_size=len(image_bytes),
        pdq_hash_hex=pdq_hex,
        aspect_ratio=aspect_ratio,
        aspect_bucket=aspect_bucket_from_ratio(aspect_ratio),
        solidity=solidity,
        symmetry_score=symmetry_score,
        dominant_lab=dominant_lab,
        dominant_lab_bucket=lab_bucket_from_lab(*dominant_lab),
        palette_cielab=palette,
        mean_luma=mean_luma,
        contrast_std=contrast_std,
        specular_highlight_ratio=specular_ratio,
        edge_energy=edge_energy,
        exif_stripped_bytes=exif_stripped_bytes,
    )
