"""Idempotent schema migration for existing SQLite databases (runs on startup after create_all)."""
from __future__ import annotations

import logging

from sqlalchemy import text
from sqlalchemy.engine import Engine

from .groups import LEGACY

log = logging.getLogger("xz.migrate")


def _columns(conn, table: str) -> set[str]:
    return {row[1] for row in conn.execute(text(f"PRAGMA table_info({table})")).fetchall()}


def _add_column(conn, table: str, col: str, ddl: str) -> bool:
    plain = col.strip('"')
    if plain in _columns(conn, table):
        return False
    conn.execute(text(f'ALTER TABLE {table} ADD COLUMN "{plain}" {ddl}'))
    log.info("migrated: added %s.%s", table, plain)
    return True


def migrate(engine: Engine) -> None:
    """Adds v1.2+ columns and query indexes without losing existing rows."""
    with engine.begin() as conn:
        # categories: tag pre-existing rows as 'legacy' so seed() can upgrade or map them cleanly
        _add_column(conn, "categories", '"group"', f"VARCHAR(20) NOT NULL DEFAULT '{LEGACY}'")
        _add_column(conn, "categories", "color", "VARCHAR(9) NOT NULL DEFAULT ''")
        _add_column(conn, "categories", "ai_hint", "TEXT NOT NULL DEFAULT ''")

        # shops: visibility & board-specific metadata
        _add_column(conn, "shops", "visibility", "VARCHAR(10) NOT NULL DEFAULT 'public'")
        _add_column(conn, "shops", "meta", "JSON")

        # indexes for SQL-side filtering, sorting and viewport map queries
        for stmt in (
            'CREATE INDEX IF NOT EXISTS idx_categories_group ON categories ("group", sort)',
            "CREATE INDEX IF NOT EXISTS idx_shops_active_cat ON shops (status, merged_into_id, category_id)",
            "CREATE INDEX IF NOT EXISTS idx_shops_city_vis ON shops (status, merged_into_id, city, visibility)",
            "CREATE INDEX IF NOT EXISTS idx_shops_lat_lng ON shops (status, merged_into_id, lat, lng)",
            "CREATE INDEX IF NOT EXISTS idx_shops_created ON shops (created_at)",
            "CREATE INDEX IF NOT EXISTS idx_shops_updated ON shops (updated_at)",
        ):
            conn.execute(text(stmt))
