"""First-run data: two-level categories with boards & scoring dims, AI rubric, admin account."""
from .ai.scoring import DEFAULT_RUBRIC
from .config import get_settings
from .db import session_scope
from .groups import DEFAULT_CATEGORIES, GROUPS, LEGACY, LEGACY_GROUPS, get_group
from .models import AISettings, Category, Shop, SyncVersion, User
from .security import hash_password
from .sync_state import bump_categories


def _seed_fresh_categories(db) -> None:
    for i, (group_key, name, emoji) in enumerate(DEFAULT_CATEGORIES):
        g = GROUPS[group_key]
        db.add(
            Category(
                name=name,
                emoji=emoji,
                group=group_key,
                color="",
                ai_hint="",
                dims=list(g["dims"]),
                sort=i,
            )
        )


def _upgrade_legacy_categories(db) -> None:
    """Handles databases upgraded from v1.1 (flat 12 categories tagged with group='legacy')."""
    legacy_rows = db.query(Category).filter(Category.group == LEGACY).all()
    if not legacy_rows:
        return
    has_shops = db.query(Shop).count() > 0
    if not has_shops:
        # Clean upgrade when no places exist yet: replace flat v1 categories with the new two-level set
        db.query(Category).delete()
        db.flush()
        _seed_fresh_categories(db)
        bump_categories(db)
        return

    # Existing places present: keep every legacy category id intact, map its board, and add missing boards (e.g. source)
    for c in legacy_rows:
        c.group = LEGACY_GROUPS.get(c.name, "life")
    existing_names = {c.name for c in db.query(Category).all()}
    next_sort = (max((c.sort for c in db.query(Category).all()), default=0)) + 1
    for group_key, name, emoji in DEFAULT_CATEGORIES:
        if group_key == "source" and name not in existing_names:
            g = GROUPS[group_key]
            db.add(Category(name=name, emoji=emoji, group=group_key, dims=list(g["dims"]), sort=next_sort))
            next_sort += 1
    bump_categories(db)


def seed() -> None:
    s = get_settings()
    with session_scope() as db:
        if db.query(Category).count() == 0:
            _seed_fresh_categories(db)
        else:
            _upgrade_legacy_categories(db)
        # Ensure every category has a valid group key and Android-8-compatible emoji
        compat_emoji = {"🧭": "🎡", "🧰": "🔧", "🛖": "🎪", "🧸": "🎠", "🧺": "📦"}
        emoji_changed = False
        for c in db.query(Category).all():
            if c.group not in GROUPS:
                c.group = get_group(c.group)["key"]
            if c.emoji in compat_emoji:
                c.emoji = compat_emoji[c.emoji]
                emoji_changed = True
        if emoji_changed:
            bump_categories(db)
        if db.get(SyncVersion, "categories") is None:
            db.add(SyncVersion(scope="categories", version=1))
        if db.get(AISettings, 1) is None:
            db.add(
                AISettings(
                    id=1,
                    rubric=DEFAULT_RUBRIC,
                    model=s.ai_model,
                    base_url=s.ai_base_url,
                    temperature=0.2,
                )
            )
        if db.query(User).filter(User.is_admin.is_(True)).count() == 0:
            if db.query(User).filter(User.username == s.admin_username).first() is None:
                db.add(
                    User(
                        username=s.admin_username,
                        password_hash=hash_password(s.admin_password),
                        nickname="管理员",
                        real_name="管理员",
                        is_admin=True,
                    )
                )
            else:
                db.query(User).filter(User.username == s.admin_username).update({"is_admin": True})
