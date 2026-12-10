"""S3-Compatible Object Blob Store Adapter (AWS S3 / Cloudflare R2 / MinIO / GCS Interop).

Implements 100% contract parity with local `ContentAddressedBlobStore` (zero raw image
bytes ever persisted!) plus immutable SHA-256 content-addressed `.glb` shell storage
for global CDN streaming (`GET /v1/shells/{sha256}.glb`).
"""

from __future__ import annotations

import hashlib
import hmac
import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Protocol, runtime_checkable

from scanmon_gateway.storage.blob_store import (
    ALLOWED_JSON_MEDIA_TYPES,
    _FORBIDDEN_IMAGE_MAGICS,
    ForbiddenBlobTypeError,
    StoredBlob,
)

MAX_SHELL_GLB_BYTES = 400_000
GLB_MAGIC = b"glTF\x02\x00\x00\x00"
SHA256_HEX_RE = re.compile(r"^[0-9a-f]{64}$")


@runtime_checkable
class BlobStoreProtocol(Protocol):
    """Portable content-addressed JSON blob store seam (local filesystem or S3/R2)."""

    def put_bytes(self, data: bytes, *, media_type: str = "application/json") -> StoredBlob: ...

    def put_json(self, obj: Any, *, media_type: str = "application/json") -> StoredBlob: ...

    def get_bytes(self, sha256: str) -> bytes | None: ...

    def get_json(self, sha256: str) -> Any | None: ...


@runtime_checkable
class S3ClientProtocol(Protocol):
    """Minimal S3 client surface matching boto3 `client('s3')` or test doubles."""

    def put_object(
        self,
        *,
        Bucket: str,
        Key: str,
        Body: bytes,
        ContentType: str,
        CacheControl: str = ...,
        Metadata: dict[str, str] | None = ...,
    ) -> dict[str, Any]: ...

    def get_object(self, *, Bucket: str, Key: str) -> dict[str, Any]: ...

    def head_object(self, *, Bucket: str, Key: str) -> dict[str, Any]: ...


class InMemoryS3Client:
    """Zero-network S3-compatible client double for deterministic contract-parity tests."""

    def __init__(self) -> None:
        self._objects: dict[tuple[str, str], dict[str, Any]] = {}
        self.put_calls: int = 0
        self.get_calls: int = 0

    def put_object(
        self,
        *,
        Bucket: str,
        Key: str,
        Body: bytes,
        ContentType: str,
        CacheControl: str = "public, max-age=31536000, immutable",
        Metadata: dict[str, str] | None = None,
    ) -> dict[str, Any]:
        self.put_calls += 1
        etag = hashlib.md5(Body, usedforsecurity=False).hexdigest()
        self._objects[(Bucket, Key)] = {
            "BodyBytes": bytes(Body),
            "ContentType": ContentType,
            "CacheControl": CacheControl,
            "Metadata": dict(Metadata or {}),
            "ETag": f'"{etag}"',
            "ContentLength": len(Body),
        }
        return {"ETag": f'"{etag}"'}

    def head_object(self, *, Bucket: str, Key: str) -> dict[str, Any]:
        entry = self._objects.get((Bucket, Key))
        if entry is None:
            raise KeyError(f"NoSuchKey: s3://{Bucket}/{Key}")
        return {
            "ContentType": entry["ContentType"],
            "CacheControl": entry["CacheControl"],
            "Metadata": dict(entry["Metadata"]),
            "ContentLength": entry["ContentLength"],
            "ETag": entry["ETag"],
        }

    def get_object(self, *, Bucket: str, Key: str) -> dict[str, Any]:
        self.get_calls += 1
        entry = self._objects.get((Bucket, Key))
        if entry is None:
            raise KeyError(f"NoSuchKey: s3://{Bucket}/{Key}")

        class _BodyReader:
            def __init__(self, payload: bytes) -> None:
                self._payload = payload

            def read(self) -> bytes:
                return self._payload

        return {
            "Body": _BodyReader(entry["BodyBytes"]),
            "ContentType": entry["ContentType"],
            "CacheControl": entry["CacheControl"],
            "Metadata": dict(entry["Metadata"]),
            "ContentLength": entry["ContentLength"],
            "ETag": entry["ETag"],
        }

    def list_keys(self, bucket: str) -> list[str]:
        return sorted(k for (b, k) in self._objects.keys() if b == bucket)


@dataclass(frozen=True, slots=True)
class S3Config:
    bucket: str
    prefix: str = "scanmon"
    endpoint_url: str | None = None
    region_name: str = "auto"


class S3CompatibleBlobStore:
    """S3/R2/MinIO content-addressed store enforcing zero-raw-image policy."""

    def __init__(
        self,
        *,
        config: S3Config,
        client: S3ClientProtocol | None = None,
    ) -> None:
        self._config = config
        self._prefix = config.prefix.strip("/")
        if client is not None:
            self._client: S3ClientProtocol = client
        else:
            try:
                import boto3  # type: ignore[import-untyped]
            except ImportError as exc:
                raise RuntimeError(
                    "boto3 is required when instantiating S3CompatibleBlobStore without an explicit client"
                ) from exc
            self._client = boto3.client(
                "s3",
                endpoint_url=config.endpoint_url,
                region_name=config.region_name,
            )

    @property
    def bucket(self) -> str:
        return self._config.bucket

    @property
    def prefix(self) -> str:
        return self._prefix

    def _key_for_json(self, sha256: str) -> str:
        base = f"blobs/{sha256[:2]}/{sha256}.json"
        return f"{self._prefix}/{base}" if self._prefix else base

    def _key_for_shell(self, sha256: str) -> str:
        base = f"shells/{sha256[:2]}/{sha256}.glb"
        return f"{self._prefix}/{base}" if self._prefix else base

    @staticmethod
    def _validate_json_policy(data: bytes, media_type: str) -> None:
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
        try:
            decoded = data.decode("utf-8")
            parsed = json.loads(decoded)
        except (UnicodeDecodeError, ValueError) as exc:
            raise ForbiddenBlobTypeError(f"Blob store accepts valid UTF-8 JSON only: {exc}") from exc
        if not isinstance(parsed, (dict, list)):
            raise ForbiddenBlobTypeError("Blob store JSON root must be an object or array")

    def put_bytes(self, data: bytes, *, media_type: str = "application/json") -> StoredBlob:
        self._validate_json_policy(data, media_type)
        digest = hashlib.sha256(data).hexdigest()
        rel_path = f"{digest[:2]}/{digest}.json"
        key = self._key_for_json(digest)
        self._client.put_object(
            Bucket=self._config.bucket,
            Key=key,
            Body=data,
            ContentType=media_type,
            CacheControl="public, max-age=31536000, immutable",
            Metadata={"sha256": digest},
        )
        return StoredBlob(
            sha256=digest,
            media_type=media_type,
            byte_size=len(data),
            rel_path=rel_path,
            abs_path=Path(f"s3://{self._config.bucket}/{key}"),
        )

    def put_json(self, obj: Any, *, media_type: str = "application/json") -> StoredBlob:
        canonical = json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode(
            "utf-8"
        )
        return self.put_bytes(canonical, media_type=media_type)

    def get_bytes(self, sha256: str) -> bytes | None:
        if not SHA256_HEX_RE.match(sha256):
            return None
        key = self._key_for_json(sha256)
        try:
            resp = self._client.get_object(Bucket=self._config.bucket, Key=key)
        except Exception:
            return None
        body = resp["Body"].read()
        if hashlib.sha256(body).hexdigest() != sha256:
            return None
        return body

    def get_json(self, sha256: str) -> Any | None:
        raw = self.get_bytes(sha256)
        if raw is None:
            return None
        return json.loads(raw.decode("utf-8"))

    def put_shell_glb(self, data: bytes, *, expected_sha256: str | None = None) -> StoredBlob:
        """Persist a verified glTF 2.0 binary rigid shell (<= 400 KB) content-addressed by SHA-256."""
        if not data.startswith(GLB_MAGIC):
            raise ForbiddenBlobTypeError("Shell blob must begin with valid glTF 2.0 binary magic header")
        if len(data) > MAX_SHELL_GLB_BYTES:
            raise ForbiddenBlobTypeError(
                f"Shell GLB exceeds {MAX_SHELL_GLB_BYTES} byte cap ({len(data)} bytes)"
            )
        digest = hashlib.sha256(data).hexdigest()
        if expected_sha256 is not None:
            clean_expected = expected_sha256.strip().lower()
            if not SHA256_HEX_RE.match(clean_expected) or not hmac.compare_digest(digest, clean_expected):
                raise ForbiddenBlobTypeError(
                    f"Shell GLB SHA-256 mismatch (expected {clean_expected!r}, got {digest!r})"
                )
        key = self._key_for_shell(digest)
        self._client.put_object(
            Bucket=self._config.bucket,
            Key=key,
            Body=data,
            ContentType="model/gltf-binary",
            CacheControl="public, max-age=31536000, immutable",
            Metadata={"sha256": digest},
        )
        return StoredBlob(
            sha256=digest,
            media_type="model/gltf-binary",
            byte_size=len(data),
            rel_path=f"shells/{digest[:2]}/{digest}.glb",
            abs_path=Path(f"s3://{self._config.bucket}/{key}"),
        )

    def get_shell_glb(self, sha256: str) -> bytes | None:
        if not SHA256_HEX_RE.match(sha256):
            return None
        key = self._key_for_shell(sha256)
        try:
            resp = self._client.get_object(Bucket=self._config.bucket, Key=key)
        except Exception:
            return None
        body = resp["Body"].read()
        if len(body) > MAX_SHELL_GLB_BYTES or not body.startswith(GLB_MAGIC):
            return None
        if not hmac.compare_digest(hashlib.sha256(body).hexdigest(), sha256):
            return None
        return body
