# syntax=docker/dockerfile:1.7
# Production-ready, non-root, WebSocket-enabled container for Scanmon Gateway.
# Build from repository root:
#   docker build -f services/scanmon-gateway/Dockerfile -t scanmon-gateway .

FROM python:3.12-slim AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /build

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        libjpeg62-turbo-dev \
        libwebp-dev \
        zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

COPY services/scanmon-gateway/pyproject.toml /build/services/scanmon-gateway/
COPY services/scanmon-gateway/src /build/services/scanmon-gateway/src
COPY services/scanmon-gateway/migrations /build/services/scanmon-gateway/migrations
COPY services/scanmon-gateway/fixtures /build/services/scanmon-gateway/fixtures

RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --upgrade pip \
    && /opt/venv/bin/pip install \
        fastapi>=0.115.0 \
        httpx>=0.28.0 \
        jsonschema>=4.23.0 \
        pillow>=11.1.0 \
        pydantic>=2.10.0 \
        python-multipart>=0.0.20 \
        "uvicorn[standard]>=0.34.0" \
        websockets>=14.0 \
        asyncpg>=0.30.0 \
        boto3>=1.35.0 \
    && /opt/venv/bin/pip install --no-deps /build/services/scanmon-gateway

# -----------------------------------------------------------------------------
# Minimal hardened runtime stage (non-root `scanmon` user, zero secrets)
# -----------------------------------------------------------------------------
FROM python:3.12-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH" \
    SCANMON_HOST="0.0.0.0" \
    SCANMON_PORT="8080" \
    SCANMON_ALLOW_LAN="1" \
    SCANMON_DB_PATH="/data/scanmon.sqlite3" \
    SCANMON_BLOB_DIR="/data/blobs"

RUN apt-get update && apt-get install -y --no-install-recommends \
        libjpeg62-turbo \
        libwebp7 \
        zlib1g \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 scanmon \
    && useradd --uid 10001 --gid 10001 --shell /usr/sbin/nologin --create-home scanmon \
    && mkdir -p /app/services/scanmon-gateway /app/schemas /data/blobs \
    && chown -R scanmon:scanmon /app /data

WORKDIR /app/services/scanmon-gateway

COPY --from=builder /opt/venv /opt/venv
COPY --chown=scanmon:scanmon schemas /app/schemas
COPY --chown=scanmon:scanmon services/scanmon-gateway/src /app/services/scanmon-gateway/src
COPY --chown=scanmon:scanmon services/scanmon-gateway/migrations /app/services/scanmon-gateway/migrations
COPY --chown=scanmon:scanmon services/scanmon-gateway/fixtures /app/services/scanmon-gateway/fixtures

USER scanmon

EXPOSE 8080

HEALTHCHECK --interval=20s --timeout=5s --start-period=15s --retries=3 \
    CMD python -c "import urllib.request; r = urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=3); assert r.status == 200"

CMD ["uvicorn", "scanmon_gateway.api.app:create_app", "--factory", "--host", "0.0.0.0", "--port", "8080", "--ws", "websockets", "--ws-ping-interval", "20", "--ws-ping-timeout", "20", "--proxy-headers"]
