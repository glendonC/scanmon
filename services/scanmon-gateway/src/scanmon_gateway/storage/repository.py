"""Unified Repository Boundary & Factory for Scanmon Gateway.

Abstracts local-first SQLite persistence (`SQLiteRepository` + `GrowthRepository`)
and cloud PostgreSQL/Supabase persistence (`PostgresDomainRepository` +
`PostgresGrowthRepository`) behind strict runtime-checkable `Protocol` interfaces.

Local SQLite remains the zero-config default (`SCANMON_DB_BACKEND=sqlite`);
switching to Supabase / PostgreSQL requires only:
  SCANMON_DB_BACKEND=postgres
  SCANMON_DATABASE_URL=postgresql://...
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.storage.growth_repo import GrowthRepository
from scanmon_gateway.storage.postgres_repo import (
    AsyncpgSyncDriver,
    GrowthRepositoryProtocol,
    PostgresDomainRepository,
    PostgresGrowthRepository,
)
from scanmon_gateway.storage.sqlite_repo import DomainRepository, SQLiteRepository

__all__ = [
    "DomainRepository",
    "GrowthRepositoryProtocol",
    "RepositoryBundle",
    "build_repositories",
]


@dataclass(frozen=True, slots=True)
class RepositoryBundle:
    """Paired domain & growth repositories for a configured persistence backend."""

    backend: str
    domain: DomainRepository
    growth: GrowthRepositoryProtocol


def build_repositories(
    cfg: GatewaySettings,
    blob_store: Any,
) -> RepositoryBundle:
    """Instantiate domain & growth repositories for SQLite (default) or Postgres/Supabase."""
    backend = (cfg.db_backend or "sqlite").strip().lower()
    if backend in {"postgres", "postgresql", "supabase"}:
        if not cfg.database_url:
            raise ValueError(
                "SCANMON_DB_BACKEND=postgres requires SCANMON_DATABASE_URL to be configured"
            )
        driver = AsyncpgSyncDriver(cfg.database_url)
        return RepositoryBundle(
            backend="postgres",
            domain=PostgresDomainRepository(driver=driver, blob_store=blob_store),
            growth=PostgresGrowthRepository(driver=driver),
        )
    if backend != "sqlite":
        raise ValueError(
            f"Unsupported SCANMON_DB_BACKEND={backend!r}; expected 'sqlite' or 'postgres'"
        )
    return RepositoryBundle(
        backend="sqlite",
        domain=SQLiteRepository(cfg.db_path, blob_store),
        growth=GrowthRepository(cfg.db_path),
    )
