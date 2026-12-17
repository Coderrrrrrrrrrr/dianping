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

        # users: achievements (cached totals; the ledger itself is created by create_all)
        _add_column(conn, "users", "points", "INTEGER NOT NULL DEFAULT 0")
        _add_column(conn, "users", "board_points", "JSON")
        _add_column(conn, "users", "badges", "JSON")

        # v1.5: device whitelist + revised scoring rules
        _add_column(conn, "shops", "points_revoked", "BOOLEAN NOT NULL DEFAULT 0")
        _add_column(conn, "point_events", "ref", "VARCHAR(40)")
        _record_device_migration(conn)

        _migrate_notifications(conn)

        # indexes for SQL-side filtering, sorting and viewport map queries
        for stmt in (
            'CREATE INDEX IF NOT EXISTS idx_categories_group ON categories ("group", sort)',
            "CREATE INDEX IF NOT EXISTS idx_shops_active_cat ON shops (status, merged_into_id, category_id)",
            "CREATE INDEX IF NOT EXISTS idx_shops_city_vis ON shops (status, merged_into_id, city, visibility)",
            "CREATE INDEX IF NOT EXISTS idx_shops_lat_lng ON shops (status, merged_into_id, lat, lng)",
            "CREATE INDEX IF NOT EXISTS idx_shops_created ON shops (created_at)",
            "CREATE INDEX IF NOT EXISTS idx_shops_updated ON shops (updated_at)",
            "CREATE INDEX IF NOT EXISTS idx_point_events_lookup ON point_events (user_id, reason, shop_id)",
            "CREATE INDEX IF NOT EXISTS idx_point_events_review ON point_events (review_id)",
            "CREATE INDEX IF NOT EXISTS idx_point_events_ref ON point_events (user_id, reason, shop_id, ref)",
            "CREATE INDEX IF NOT EXISTS idx_devices_status ON devices (status, created_at)",
        ):
            conn.execute(text(stmt))
        # a once-per-place award can never be inserted twice, whatever the concurrency
        # (the ledger is written with INSERT OR IGNORE, see achievements._insert)
        from .achievements import ONCE_PER_SHOP

        for reason in ONCE_PER_SHOP:
            conn.execute(
                text(
                    f"CREATE UNIQUE INDEX IF NOT EXISTS uq_point_events_{reason} "
                    f"ON point_events (shop_id) WHERE reason = '{reason}' AND shop_id IS NOT NULL"
                )
            )


def _record_device_migration(conn) -> None:
    """Accounts that exist when the device whitelist is first deployed get their first device approved
    automatically (everyone already using the app must not be locked out). Written once, never updated, so
    accounts registered later go through the normal approval."""
    key = "device_migration_max_user_id"
    if conn.execute(text("SELECT value FROM app_meta WHERE key = :k"), {"k": key}).first() is not None:
        return
    max_id = conn.execute(text("SELECT COALESCE(MAX(id), 0) FROM users")).scalar() or 0
    conn.execute(text("INSERT INTO app_meta (key, value) VALUES (:k, :v)"), {"k": key, "v": str(int(max_id))})
    log.info("migrated: device whitelist covers accounts up to id %s without approval", max_id)


def _migrate_notifications(conn) -> None:
    """v1.3: achievement notifications have no actor and no review, so both columns become nullable
    and a short ``text`` is added. SQLite cannot relax NOT NULL in place, so the table is rebuilt."""
    info = {row[1]: row for row in conn.execute(text("PRAGMA table_info(notifications)")).fetchall()}
    if not info:
        return  # fresh database: create_all already made the v1.3 shape
    notnull_before = bool(info["actor_user_id"][3]) or bool(info["review_id"][3])
    if notnull_before:
        conn.execute(
            text(
                """
                CREATE TABLE notifications_new (
                    id INTEGER NOT NULL PRIMARY KEY,
                    user_id INTEGER NOT NULL,
                    type VARCHAR(16) NOT NULL,
                    actor_user_id INTEGER,
                    review_id INTEGER,
                    comment_id INTEGER,
                    text VARCHAR(160),
                    is_read BOOLEAN NOT NULL,
                    created_at DATETIME,
                    FOREIGN KEY(user_id) REFERENCES users (id),
                    FOREIGN KEY(actor_user_id) REFERENCES users (id),
                    FOREIGN KEY(review_id) REFERENCES reviews (id)
                )
                """
            )
        )
        conn.execute(
            text(
                """
                INSERT INTO notifications_new (id, user_id, type, actor_user_id, review_id, comment_id, text, is_read, created_at)
                SELECT id, user_id, type, actor_user_id, review_id, comment_id, text, is_read, created_at FROM notifications
                """
                if "text" in info
                else
                """
                INSERT INTO notifications_new (id, user_id, type, actor_user_id, review_id, comment_id, text, is_read, created_at)
                SELECT id, user_id, type, actor_user_id, review_id, comment_id, NULL, is_read, created_at FROM notifications
                """
            )
        )
        conn.execute(text("DROP TABLE notifications"))
        conn.execute(text("ALTER TABLE notifications_new RENAME TO notifications"))
        conn.execute(text("CREATE INDEX IF NOT EXISTS ix_notifications_user_id ON notifications (user_id)"))
        log.info("migrated: rebuilt notifications (nullable actor/review)")
    _add_column(conn, "notifications", "text", "VARCHAR(160)")
