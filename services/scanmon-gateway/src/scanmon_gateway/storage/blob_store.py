"""Atomic SHA-256 content-addressed store strictly for compiled JSON blueprints/IRs/manifests.

Privacy-first invariant:
  - Explicitly REFUSES raw image MIME types (image/*, application/octet-stream, etc.)
  - Explicitly inspects magic bytes and validates strict UTF-8 JSON structure so raw camera
    photos can NEVER be persisted to disk even if a caller mislabels the MIME type!
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any

ALLOWED_JSON_MEDIA_TYPES: frozenset[str] = frozenset(
    {
        "application/json",
        "application/scanmon-ir+json",
        "application/scanmon-blueprint+json",
        "application/scanmon-manifest+json",
    }
)

_FORBIDDEN_IMAGE_MAGICS: tuple[bytes, ...] = (
    b"\xff\xd8\xff",  # JPEG
    b"\x89PNG\r\n\x1a\n",  # PNG
    b"GIF87a",
    b"GIF89a",
    b"RIFF",  # WebP / AVI
    b"II*\x00",  # TIFF little-endian
    b"MM\x00*",  # TIFF big-endian
    b"BM",  # BMP
    b"\x00\x00\x00\x18ftyp",  # HEIF / HEIC / AVIF
    b"\x00\x00\x00\x1cftyp",
)


class ForbiddenBlobTypeError(ValueError):
    """Raised whenever code attempts to persist a raw image or non-JSON binary blob."""


@dataclass(frozen=True, slots=True)
class StoredBlob:
    sha256: str
    media_type: str
    byte_size: int
    rel_path: str
    abs_path: Path


class ContentAddressedBlobStore:
    """Atomic SHA-256 sharded blob store for JSON domain artifacts only."""

    def __init__(self, root_dir: Path) -> None:
        self._root = root_dir.resolve()
        self._root.mkdir(parents=True, exist_ok=True)

    @property
    def root_dir(self) -> Path:
        return self._root

    def _validate_policy(self, data: bytes, media_type: str) -> None:
        normalized_mime = media_type.split(";")[0].strip().lower()
        if normalized_mime.startswith("image/"):
            raise ForbiddenBlobTypeError(
                f"Refusing to persist raw image MIME type {media_type!r} (zero raw pixel retention policy)"
            )
        if normalized_mime not in ALLOWED_JSON_MEDIA_TYPES:
            raise ForbiddenBlobTypeError(
                f"Media type {media_type!r} not in allowed JSON media types {sorted(ALLOWED_JSON_MEDIA_TYPES)}"
            )
        for magic in _FORBIDDEN_IMAGE_MAGICS:
            if data.startswith(magic):
                raise ForbiddenBlobTypeError(
                    "Refusing to persist payload containing binary image magic header"
                )
        # Verify payload is valid UTF-8 JSON object/array
        try:
            decoded = data.decode("utf-8")
            parsed = json.loads(decoded)
        except (UnicodeDecodeError, ValueError) as exc:
            raise ForbiddenBlobTypeError(f"Blob store accepts valid UTF-8 JSON only: {exc}") from exc
        if not isinstance(parsed, (dict, list)):
            raise ForbiddenBlobTypeError("Blob store JSON root must be an object or array")

    def put_bytes(self, data: bytes, *, media_type: str = "application/json") -> StoredBlob:
        """Atomically store validated JSON bytes under <root>/<sha[:2]>/<sha>.json."""
        self._validate_policy(data, media_type)
        digest = hashlib.sha256(data).hexdigest()
        shard_dir = self._root / digest[:2]
        shard_dir.mkdir(parents=True, exist_ok=True)
        rel_path = f"{digest[:2]}/{digest}.json"
        dest_path = shard_dir / f"{digest}.json"

        if not dest_path.exists():
            # Atomic write via temp file in same directory + fsync + os.replace
            fd, tmp_name = tempfile.mkstemp(prefix=".tmp_", suffix=".json", dir=shard_dir)
            tmp_path = Path(tmp_name)
            try:
                with os.fdopen(fd, "wb") as fh:
                    fh.write(data)
                    fh.flush()
                    os.fsync(fh.fileno())
                os.replace(tmp_path, dest_path)
            except Exception:
                tmp_path.unlink(missing_ok=True)
                raise

        return StoredBlob(
            sha256=digest,
            media_type=media_type,
            byte_size=len(data),
            rel_path=rel_path,
            abs_path=dest_path,
        )

    def put_json(self, obj: Any, *, media_type: str = "application/json") -> StoredBlob:
        """Canonicalize a JSON-serializable object and store it atomically."""
        canonical = json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode(
            "utf-8"
        )
        return self.put_bytes(canonical, media_type=media_type)

    def get_bytes(self, sha256: str) -> bytes | None:
        if not re.fullmatch(r"[0-9a-f]{64}", sha256):
            return None
        path = self._root / sha256[:2] / f"{sha256}.json"
        if not path.is_file():
            return None
        return path.read_bytes()

    def get_json(self, sha256: str) -> Any | None:
        raw = self.get_bytes(sha256)
        if raw is None:
            return None
        return json.loads(raw.decode("utf-8"))
