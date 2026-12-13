"""Achievements: points for recording new places, per-board titles and one-off badges.

Owner-confirmed rules (2026-12-13):

    place_new     +10   录入一个新地点（每个地点只计一次；重复、被合并、被删除的地点不计或扣回）
    place_meta     +5   该地点的板块专属信息填写完整（最多算 3 项；板块字段不足 3 项时填满即可；敏感字段不计）
    place_photos   +5   该地点第一次有照片
    first_review   +5   给一个还没有点评的地点写下第一条点评

Titles are per board and follow the points earned in that board (新手 >= 10, 达人 >= 100, 大神 >= 300);
the highest title a user holds is shown next to the nickname. Three badges honour special firsts.

Every grant and every revocation is a row in ``point_events``; a user's totals are always recomputed
from the ledger, so undoing an award is exact and nothing can be farmed by editing.
"""
from __future__ import annotations

from collections import OrderedDict
from datetime import datetime, timezone

from sqlalchemy import func
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.orm import Session, joinedload

from .db import session_scope
from .groups import GROUP_ORDER, GROUPS, group_of, sensitive_keys
from .models import Category, Favorite, Notification, PointEvent, Review, Shop, User

POINT_RULES: OrderedDict[str, int] = OrderedDict(
    [
        ("place_new", 10),
        ("place_meta", 5),
        ("place_photos", 5),
        ("first_review", 5),
    ]
)
REASON_TEXT = {
    "place_new": "录入新地点",
    "place_meta": "板块信息完整",
    "place_photos": "地点首次有照片",
    "first_review": "写下首条点评",
    "admin": "管理员调整",
    "revoked": "积分扣回",
}
META_MIN_FIELDS = 3  # a place earns the +5 bonus for up to three filled board fields
TIER_NAMES = ["新手", "达人", "大神"]
TIER_AT = [10, 100, 300]
BOARD_TITLES: dict[str, list[str]] = {
    "food": ["吃喝新手", "美食达人", "美食大神"],
    "play": ["玩乐新手", "玩乐达人", "玩乐大神"],
    "source": ["溯源新手", "供应链达人", "供应链大神"],
    "life": ["生活新手", "生活达人", "生活大神"],
}
BADGES: OrderedDict[str, dict] = OrderedDict(
    [
        ("pioneer", {"name": "开荒者", "desc": "在某座城市录入第一个地点", "emoji": "🚩"}),
        ("allrounder", {"name": "全能玩家", "desc": "吃喝、玩乐、溯源、实用四个板块都有录入", "emoji": "🎯"}),
        ("popular", {"name": "人气地点", "desc": "自己录入的地点被 5 位朋友加入清单", "emoji": "🔥"}),
    ]
)
POPULAR_FAVORITES = 5
# reasons that may be granted at most once per place (enforced by partial unique indexes, see migrate.py)
ONCE_PER_SHOP = ("place_new", "place_meta", "place_photos", "first_review")


# ---------------- pure helpers ----------------


def iso_utc(dt: datetime | None) -> str | None:
    if not dt:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc).isoformat(timespec="seconds")


def board_title(group: str, points: int) -> tuple[int, str]:
    """(tier, title) of a board; tier -1 and "" below the first threshold."""
    titles = BOARD_TITLES.get(group)
    if not titles:
        return -1, ""
    tier = -1
    for i, at in enumerate(TIER_AT):
        if points >= at:
            tier = i
    return tier, (titles[tier] if tier >= 0 else "")


def next_tier(group: str, points: int) -> tuple[str, int] | None:
    titles = BOARD_TITLES.get(group)
    if not titles:
        return None
    for i, at in enumerate(TIER_AT):
        if points < at:
            return titles[i], at
    return None


def primary_title(board_points: dict | None) -> tuple[int, str, str]:
    """Highest title a user holds: (tier, group, title). Ties go to the board with more points."""
    bp = board_points or {}

    def pts(g: str) -> int:
        try:
            return int(bp.get(g, 0) or 0)
        except (TypeError, ValueError):
            return 0

    best = (-1, "", "")
    for g in GROUP_ORDER:
        tier, title = board_title(g, pts(g))
        if tier > best[0] or (tier >= 0 and tier == best[0] and pts(g) > pts(best[1])):
            best = (tier, g, title)
    return best


def meta_threshold(group_key: str) -> int:
    """Board fields a place needs for the +5 bonus: three, or every public field when the board has fewer
    (吃喝 and 实用 have a single field). Sensitive fields never count: contacts must not be an incentive."""
    public = [f for f in GROUPS.get(group_key, GROUPS["life"])["fields"] if not f.get("sensitive")]
    return max(1, min(META_MIN_FIELDS, len(public)))


def filled_public_fields(group_key: str, meta: dict | None) -> int:
    secret = sensitive_keys(GROUPS.get(group_key, GROUPS["life"]))
    return sum(1 for k in (meta or {}) if k not in secret)


def rules() -> dict:
    return {
        "points": [{"reason": k, "delta": v, "text": REASON_TEXT[k]} for k, v in POINT_RULES.items()],
        "meta_min_fields": META_MIN_FIELDS,
        "meta_min": {g: meta_threshold(g) for g in GROUP_ORDER},  # per board: fields needed for the +5 bonus
        "tiers": [{"tier": i, "name": TIER_NAMES[i], "at": TIER_AT[i]} for i in range(len(TIER_AT))],
        "board_titles": {k: list(v) for k, v in BOARD_TITLES.items()},
        "badges": [dict(key=k, **v) for k, v in BADGES.items()],
        "popular_favorites": POPULAR_FAVORITES,
    }


def badge_list(user: User) -> list[dict]:
    """Every badge definition with an ``earned`` flag (earned ones carry note / time)."""
    mine = {b.get("key"): b for b in (user.badges or []) if isinstance(b, dict) and b.get("key")}
    out = []
    for key, d in BADGES.items():
        got = mine.get(key)
        out.append({**d, "key": key, "earned": got is not None, "note": (got or {}).get("note", ""), "at": (got or {}).get("at")})
    return out


# ---------------- ledger primitives ----------------


def _has_event(db: Session, reason: str, *, user_id: int | None = None, shop_id: int | None = None, review_id: int | None = None) -> bool:
    q = db.query(PointEvent.id).filter(PointEvent.reason == reason)
    if user_id is not None:
        q = q.filter(PointEvent.user_id == user_id)
    if shop_id is not None:
        q = q.filter(PointEvent.shop_id == shop_id)
    if review_id is not None:
        q = q.filter(PointEvent.review_id == review_id)
    return bool(db.query(q.exists()).scalar())


def _insert(
    db: Session,
    user_id: int,
    delta: int,
    reason: str,
    group: str = "",
    *,
    shop_id: int | None = None,
    review_id: int | None = None,
    note: str = "",
) -> bool:
    """Appends one ledger line. Returns False when a once-per-place award already exists (unique index)."""
    stmt = (
        sqlite_insert(PointEvent)
        .prefix_with("OR IGNORE")
        .values(
            user_id=user_id,
            delta=int(delta),
            reason=reason,
            group=group or "",
            shop_id=shop_id,
            review_id=review_id,
            note=(note or "")[:160],
        )
    )
    res = db.execute(stmt)
    return (res.rowcount or 0) > 0


def _refresh(db: Session, user: User) -> None:
    rows = db.query(PointEvent.group, func.coalesce(func.sum(PointEvent.delta), 0)).filter(PointEvent.user_id == user.id).group_by(PointEvent.group).all()
    user.points = sum(int(v) for _, v in rows)
    user.board_points = {g: int(v) for g, v in rows if g and int(v) != 0} or None


def _tiers(board_points: dict | None) -> dict[str, int]:
    bp = board_points or {}
    return {g: board_title(g, int(bp.get(g, 0) or 0))[0] for g in GROUP_ORDER}


def _has_badge(user: User, key: str) -> bool:
    return any(isinstance(b, dict) and b.get("key") == key for b in (user.badges or []))


def _empty() -> dict:
    return {"granted": 0, "total": 0, "events": [], "new_titles": [], "new_badges": []}


def _apply(
    db: Session,
    user: User,
    group: str,
    events: list[tuple[int, str, str]],
    badges: list[tuple[str, str]],
    *,
    shop_id: int | None = None,
    review_id: int | None = None,
    notify: bool = True,
) -> dict:
    """Writes the given ledger lines and badge grants for one user, then reports what changed."""
    out = _empty()
    if user is None:
        return out
    before = _tiers(user.board_points)
    for delta, reason, note in events:
        if delta == 0:
            continue
        if _insert(db, user.id, delta, reason, group, shop_id=shop_id, review_id=review_id, note=note):
            out["granted"] += delta
            out["events"].append({"delta": delta, "reason": reason, "text": REASON_TEXT.get(reason, reason), "note": note})
    new_badges: list[tuple[str, str]] = []
    for key, note in badges:
        if key in BADGES and not _has_badge(user, key):
            new_badges.append((key, note))
    if not out["events"] and not new_badges:
        out["total"] = user.points or 0
        return out
    if out["events"]:
        _refresh(db, user)
    # 全能玩家: points in all four boards
    bp = user.board_points or {}
    if "allrounder" in BADGES and not _has_badge(user, "allrounder") and all(int(bp.get(g, 0) or 0) > 0 for g in GROUP_ORDER):
        new_badges.append(("allrounder", ""))
    if new_badges:
        lst = list(user.badges or [])
        for key, note in new_badges:
            lst.append({"key": key, "note": note or "", "at": iso_utc(datetime.now(timezone.utc))})
        user.badges = lst
    after = _tiers(user.board_points)
    out["new_titles"] = [BOARD_TITLES[g][after[g]] for g in GROUP_ORDER if after[g] > before[g] and after[g] >= 0]
    out["new_badges"] = [{"key": k, "name": BADGES[k]["name"], "emoji": BADGES[k]["emoji"], "note": n} for k, n in new_badges]
    if notify:
        for t in out["new_titles"]:
            db.add(Notification(user_id=user.id, type="achievement", text=f"获得称号「{t}」"))
        for b in out["new_badges"]:
            label = f"获得徽章「{b['name']}」" + (f" · {b['note']}" if b["note"] else "")
            db.add(Notification(user_id=user.id, type="badge", text=label[:160]))
    out["total"] = user.points or 0
    return out


# ---------------- award entry points (called from the routers) ----------------


def _creator(db: Session, shop: Shop) -> User | None:
    if shop.created_by is None:
        return None
    return db.get(User, shop.created_by)


def _is_first_in_city(db: Session, shop: Shop) -> bool:
    """The place is the earliest one recorded in its city (works for live awards and for backfill)."""
    earliest = (
        db.query(Shop.id)
        .filter(Shop.status == "active", Shop.merged_into_id.is_(None), Shop.city == shop.city)
        .order_by(Shop.created_at, Shop.id)
        .first()
    )
    return earliest is not None and earliest[0] == shop.id


def award_place_created(db: Session, shop: Shop, *, notify: bool = True) -> dict:
    user = _creator(db, shop)
    if user is None:
        return _empty()
    group = group_of(shop.category)["key"]
    events: list[tuple[int, str, str]] = []
    if not _has_event(db, "place_new", user_id=user.id, shop_id=shop.id):
        events.append((POINT_RULES["place_new"], "place_new", f"「{shop.name}」"))
        if filled_public_fields(group, shop.meta) >= meta_threshold(group):
            events.append((POINT_RULES["place_meta"], "place_meta", ""))
    badges: list[tuple[str, str]] = []
    if (shop.city or "").strip() and not _has_badge(user, "pioneer") and _is_first_in_city(db, shop):
        badges.append(("pioneer", shop.city.strip()))
    return _apply(db, user, group, events, badges, shop_id=shop.id, notify=notify)


def award_place_photos(db: Session, shop: Shop, *, notify: bool = True) -> dict:
    user = _creator(db, shop)
    if user is None or _has_event(db, "place_photos", user_id=user.id, shop_id=shop.id):
        return _empty()
    return _apply(
        db,
        user,
        group_of(shop.category)["key"],
        [(POINT_RULES["place_photos"], "place_photos", f"「{shop.name}」")],
        [],
        shop_id=shop.id,
        notify=notify,
    )


def award_first_review(db: Session, review: Review, *, notify: bool = True) -> dict:
    shop = review.shop
    if shop is None or _has_event(db, "first_review", shop_id=shop.id):
        return _empty()
    user = db.get(User, review.user_id)
    if user is None:
        return _empty()
    return _apply(
        db,
        user,
        group_of(shop.category)["key"],
        [(POINT_RULES["first_review"], "first_review", f"「{shop.name}」")],
        [],
        shop_id=shop.id,
        review_id=review.id,
        notify=notify,
    )


def check_popular(db: Session, shop: Shop, *, notify: bool = True) -> dict:
    user = _creator(db, shop)
    if user is None or _has_badge(user, "popular"):
        return _empty()
    n = db.query(func.count(Favorite.id)).filter(Favorite.shop_id == shop.id).scalar() or 0
    if n < POPULAR_FAVORITES:
        return _empty()
    return _apply(db, user, group_of(shop.category)["key"], [], [("popular", shop.name)], shop_id=shop.id, notify=notify)


def adjust(db: Session, user: User, delta: int, note: str = "") -> dict:
    """Manual correction from the admin panel (not tied to a board)."""
    return _apply(db, user, "", [(int(delta), "admin", note)], [], notify=False)


def revoke_shop(db: Session, shop_id: int, note: str = "地点已删除") -> list[int]:
    """Takes back every award that was tied to a place (admin delete / merge)."""
    name = db.query(Shop.name).filter(Shop.id == shop_id).scalar() or ""
    return _revoke(db, PointEvent.shop_id == shop_id, note, name=name)


def revoke_review(db: Session, review_id: int, note: str = "点评已删除") -> list[int]:
    name = db.query(Shop.name).join(Review, Review.shop_id == Shop.id).filter(Review.id == review_id).scalar() or ""
    return _revoke(db, PointEvent.review_id == review_id, note, name=name)


def _revoke(db: Session, condition, note: str, *, name: str = "") -> list[int]:
    """Balances every award matched by ``condition`` with one negative line per user and board, then detaches
    those lines from the place / review. SQLite reuses row ids after a delete, so keeping the old shop_id on
    them would make a brand-new place with a recycled id look like an already awarded one."""
    label = (f"{note}「{name}」" if name else note)[:160]
    nets: dict[tuple[int, str], int] = {}
    for ev in db.query(PointEvent).filter(condition).all():
        key = (ev.user_id, ev.group or "")
        nets[key] = nets.get(key, 0) + int(ev.delta or 0)
    touched: list[int] = []
    for (uid, group), net in nets.items():
        if net <= 0:
            continue
        user = db.get(User, uid)
        if user is None:
            continue
        if _insert(db, uid, -net, "revoked", group, note=label):
            _refresh(db, user)
            touched.append(uid)
    db.query(PointEvent).filter(condition).update({PointEvent.shop_id: None, PointEvent.review_id: None}, synchronize_session=False)
    db.flush()
    return sorted(set(touched))


# ---------------- read side ----------------


def summary(db: Session, user: User) -> dict:
    bp = user.board_points or {}
    tier, primary_group, title = primary_title(bp)
    places = dict(
        db.query(Category.group, func.count(Shop.id))
        .join(Shop, Shop.category_id == Category.id)
        .filter(Shop.created_by == user.id, Shop.status == "active", Shop.merged_into_id.is_(None))
        .group_by(Category.group)
        .all()
    )
    boards = {}
    for g in GROUP_ORDER:
        try:
            pts = int(bp.get(g, 0) or 0)
        except (TypeError, ValueError):
            pts = 0
        t, ttitle = board_title(g, pts)
        nxt = next_tier(g, pts)
        boards[g] = {
            "name": GROUPS[g]["name"],
            "emoji": GROUPS[g]["emoji"],
            "color": GROUPS[g]["color"],
            "points": pts,
            "places": int(places.get(g, 0)),
            "title": ttitle,
            "tier": t,
            "next_title": nxt[0] if nxt else None,
            "next_at": nxt[1] if nxt else None,
            "need": (nxt[1] - pts) if nxt else 0,
        }
    recent_rows = (
        db.query(PointEvent, Shop.name)
        .outerjoin(Shop, Shop.id == PointEvent.shop_id)
        .filter(PointEvent.user_id == user.id)
        .order_by(PointEvent.id.desc())
        .limit(30)
        .all()
    )
    ahead = db.query(func.count(User.id)).filter(User.is_banned.is_(False), User.points > (user.points or 0)).scalar() or 0
    return {
        "points": user.points or 0,
        "title": title,
        "tier": tier,
        "title_group": primary_group,
        "rank": ahead + 1 if (user.points or 0) > 0 else None,
        "boards": boards,
        "badges": badge_list(user),
        "rules": rules(),
        "recent": [
            {
                "id": ev.id,
                "delta": ev.delta,
                "reason": ev.reason,
                "text": REASON_TEXT.get(ev.reason, ev.reason),
                "group": ev.group or "",
                "note": ev.note or "",
                "shop_name": name or "",
                "created_at": iso_utc(ev.created_at),
            }
            for ev, name in recent_rows
        ],
    }


def leaderboard(db: Session, limit: int = 20) -> list[tuple[User, int]]:
    """(user, places recorded) for the active users with points, best first."""
    places = dict(
        db.query(Shop.created_by, func.count(Shop.id))
        .filter(Shop.status == "active", Shop.merged_into_id.is_(None), Shop.created_by.isnot(None))
        .group_by(Shop.created_by)
        .all()
    )
    users = (
        db.query(User)
        .filter(User.is_banned.is_(False), User.points > 0)
        .order_by(User.points.desc(), User.id)
        .limit(max(1, min(limit, 50)))
        .all()
    )
    return [(u, int(places.get(u.id, 0))) for u in users]


def players_count(db: Session) -> int:
    return db.query(func.count(User.id)).filter(User.is_banned.is_(False), User.points > 0).scalar() or 0


# ---------------- startup backfill ----------------


def backfill() -> dict:
    """Idempotent startup pass: places recorded before the achievement system get their points, silently."""
    counts = {"events": 0, "badges": 0}
    with session_scope() as db:
        shops = (
            db.query(Shop)
            .options(joinedload(Shop.category), joinedload(Shop.photos))
            .filter(Shop.status == "active", Shop.merged_into_id.is_(None), Shop.created_by.isnot(None))
            .order_by(Shop.created_at, Shop.id)
            .all()
        )
        for s in shops:
            r = award_place_created(db, s, notify=False)
            counts["events"] += len(r["events"])
            counts["badges"] += len(r["new_badges"])
            if s.photos:
                r = award_place_photos(db, s, notify=False)
                counts["events"] += len(r["events"])
            if not _has_event(db, "first_review", shop_id=s.id):
                first = db.query(Review).filter(Review.shop_id == s.id, Review.status == "active").order_by(Review.created_at, Review.id).first()
                if first is not None:
                    r = award_first_review(db, first, notify=False)
                    counts["events"] += len(r["events"])
        popular_ids = [
            sid
            for (sid,) in db.query(Favorite.shop_id).group_by(Favorite.shop_id).having(func.count(Favorite.id) >= POPULAR_FAVORITES).all()
        ]
        for sid in popular_ids:
            shop = db.get(Shop, sid)
            if shop is not None and shop.status == "active" and shop.merged_into_id is None:
                r = check_popular(db, shop, notify=False)
                counts["badges"] += len(r["new_badges"])
        db.commit()
    return counts
