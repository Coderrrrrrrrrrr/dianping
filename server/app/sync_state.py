"""Monotonic sync-version counters for client cache invalidation (/api/sync/versions)."""
from __future__ import annotations

from sqlalchemy.orm import Session

from .models import Category, SyncVersion


def _bump(db: Session, scope: str) -> int:
    row = db.get(SyncVersion, scope)
    if row is None:
        row = SyncVersion(scope=scope, version=1)
        db.add(row)
        db.flush()
        return 1
    row.version = (row.version or 0) + 1
    db.flush()
    return row.version


def bump_categories(db: Session) -> int:
    return _bump(db, "categories")


def bump_category_data(db: Session, category_id: int | None, group_key: str | None = None) -> None:
    """Call whenever a place (or its aggregate score/review count) is created, edited, deleted or moved."""
    if category_id:
        _bump(db, f"cat:{category_id}")
        if group_key is None:
            cat = db.get(Category, category_id)
            group_key = cat.group if cat else None
    if group_key:
        _bump(db, f"group:{group_key}")


def read_versions(db: Session) -> dict:
    rows = db.query(SyncVersion).all()
    categories_ver = 1
    groups: dict[str, int] = {}
    cats: dict[str, int] = {}
    for r in rows:
        if r.scope == "categories":
            categories_ver = r.version
        elif r.scope.startswith("group:"):
            groups[r.scope[6:]] = r.version
        elif r.scope.startswith("cat:"):
            cats[r.scope[4:]] = r.version
    return {"categories": categories_ver, "groups": groups, "cats": cats}
