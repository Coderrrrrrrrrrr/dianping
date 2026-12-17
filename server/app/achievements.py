"""Achievements: points for recording new places, per-board titles and one-off badges.

Owner-confirmed rules (revised 2026-12-17, DESIGN.md §11.1; nothing is backfilled for old data):

    place_new        +10 / +5  贡献新地点：资料齐全 10 分，不齐全 5 分（每个地点只计一次）
    place_commented  +5        自己的地点被评论：每一个新的用户 ID 记一次（点评、楼层评论都算）
    place_favorited  +2        自己的地点被收藏：每人每地点「想去」「去过」各记一次
    place_shared     +2        自己的地点被分享：非本人，每人每地点记一次
    comment_other    +1        评论他人录入的地点：每个地点只记一次

The first line is awarded once; the others are *countable* awards: what a user should hold for one key
(``ref``) is recomputed from the database and compared with ``SUM(delta)`` of that key's ledger lines, and
only the difference is written. That is what makes every point traceable and taken back exactly when its
reason disappears (review deleted, favourite removed, place deleted or merged by an admin) - and it makes
"delete and repost" worthless.

Titles are per board and follow the points earned in that board (新手 >= 10, 达人 >= 100, 大神 >= 300);
the highest title a user holds is shown next to the nickname. Three badges honour special firsts.

Every grant and every revocation is a row in ``point_events``; a user's totals are always recomputed
from the ledger, so undoing an award is exact and nothing can be farmed by editing.
"""
from __future__ import annotations

from collections import OrderedDict
from datetime import datetime, timezone

from sqlalchemy import and_, func
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.orm import Session

from .groups import GROUP_ORDER, GROUPS, group_of, sensitive_keys
from .models import Category, Favorite, Notification, PointEvent, Review, ReviewComment, Shop, User

PLACE_NEW = 10
PLACE_NEW_PARTIAL = 5
POINT_RULES: OrderedDict[str, int] = OrderedDict(
    [
        ("place_new", PLACE_NEW),
        ("place_new_partial", PLACE_NEW_PARTIAL),
        ("place_commented", 5),
        ("place_favorited", 2),
        ("place_shared", 2),
        ("comment_other", 1),
    ]
)
RULE_TEXT = {
    "place_new": "贡献新地点（资料齐全）",
    "place_new_partial": "贡献新地点（资料不齐全）",
    "place_commented": "地点被他人评论（每位新朋友）",
    "place_favorited": "地点被他人收藏（想去 / 去过）",
    "place_shared": "地点被他人分享",
    "comment_other": "评论他人的地点（每个地点记一次）",
}
REASON_TEXT = {
    "place_new": "贡献新地点",
    "place_commented": "地点被评论",
    "place_favorited": "地点被收藏",
    "place_shared": "地点被分享",
    "comment_other": "评论他人",
    # legacy reasons of the 2026-12-13 rules: still shown for lines that were written back then
    "place_meta": "板块信息完整",
    "place_photos": "地点首次有照片",
    "first_review": "写下首条点评",
    "admin": "管理员调整",
    "revoked": "积分扣回",
}
META_MIN_FIELDS = 3  # "complete" board info means up to three filled public fields
FAVORITE_KINDS = ("want", "been")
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
    """Board fields a place needs to count as complete: three, or every public field when the board has
    fewer (吃喝 and 实用 have a single field). Sensitive fields never count: contacts must not be an incentive."""
    public = [f for f in GROUPS.get(group_key, GROUPS["life"])["fields"] if not f.get("sensitive")]
    return max(1, min(META_MIN_FIELDS, len(public)))


def filled_public_fields(group_key: str, meta: dict | None) -> int:
    secret = sensitive_keys(GROUPS.get(group_key, GROUPS["life"]))
    return sum(1 for k in (meta or {}) if k not in secret)


def place_is_complete(shop: Shop) -> bool:
    """Name, city, an address or coordinates, and the board's public info filled."""
    group = group_of(shop.category)["key"]
    try:
        has_coords = bool(shop.lat) and bool(shop.lng)
    except (TypeError, ValueError):
        has_coords = False
    board_ok = filled_public_fields(group, shop.meta) >= meta_threshold(group)
    named = bool((shop.name or "").strip()) and bool((shop.city or "").strip())
    located = bool((shop.address or "").strip()) or has_coords
    return named and located and board_ok


def rules() -> dict:
    return {
        "points": [{"reason": k, "delta": v, "text": RULE_TEXT[k]} for k, v in POINT_RULES.items()],
        "meta_min_fields": META_MIN_FIELDS,
        "meta_min": {g: meta_threshold(g) for g in GROUP_ORDER},  # per board: fields needed to count as complete
        "complete_needs": ["name", "city", "address_or_coords", "board_info"],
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
    ref: str | None = None,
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
            ref=(ref or None),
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
    refs: list[str | None] | None = None,
    notify: bool = True,
) -> dict:
    """Writes the given ledger lines and badge grants for one user, then reports what changed."""
    out = _empty()
    if user is None:
        return out
    before = _tiers(user.board_points)
    for i, (delta, reason, note) in enumerate(events):
        if delta == 0:
            continue
        if _insert(db, user.id, delta, reason, group, shop_id=shop_id, review_id=review_id, ref=(refs[i] if refs else None), note=note):
            out["granted"] += delta
            out["events"].append({"delta": delta, "reason": reason, "text": REASON_TEXT.get(reason, reason) if delta >= 0 else "积分扣回", "note": note})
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


def _live(shop: Shop | None) -> bool:
    """Countable awards are only settled for a place that is on the map; a deleted or merged place has had
    all of its lines detached, and settling it again would re-grant them."""
    return shop is not None and shop.status == "active" and shop.merged_into_id is None


def _settle(db: Session, user: User, group: str, reason: str, shop: Shop, ref: str, target: int, note: str) -> dict:
    """Countable award: the user should hold ``target`` × unit for this key; writes only the difference."""
    unit = POINT_RULES[reason]
    q = db.query(func.coalesce(func.sum(PointEvent.delta), 0)).filter(PointEvent.user_id == user.id, PointEvent.reason == reason, PointEvent.shop_id == shop.id)
    q = q.filter(PointEvent.ref == ref) if ref else q.filter(PointEvent.ref.is_(None))  # "" is stored as NULL
    current = q.scalar()
    diff = int(target) * unit - int(current)
    if diff == 0:
        return _empty()
    if diff < 0:
        note = f"{note} · 已扣回"  # the reason disappeared (review deleted, favourite removed): give it back
    return _apply(db, user, group, [(diff, reason, note)], [], shop_id=shop.id, refs=[ref])


# ---------------- awards ----------------


def _creator(db: Session, shop: Shop) -> User | None:
    if shop.created_by is None:
        return None
    return db.get(User, shop.created_by)


def _is_first_in_city(db: Session, shop: Shop) -> bool:
    earliest = (
        db.query(Shop.id)
        .filter(Shop.status == "active", Shop.merged_into_id.is_(None), Shop.city == shop.city)
        .order_by(Shop.created_at, Shop.id)
        .first()
    )
    return earliest is not None and earliest[0] == shop.id


def award_place_created(db: Session, shop: Shop, *, notify: bool = True) -> dict:
    """+10 for a new place with complete info, +5 otherwise - once per place."""
    user = _creator(db, shop)
    if user is None or shop.points_revoked:
        return _empty()
    group = group_of(shop.category)["key"]
    events: list[tuple[int, str, str]] = []
    if not _has_event(db, "place_new", user_id=user.id, shop_id=shop.id):
        complete = place_is_complete(shop)
        events.append(((PLACE_NEW if complete else PLACE_NEW_PARTIAL), "place_new", f"「{shop.name}」· {'资料齐全' if complete else '资料不齐全'}"))
    badges: list[tuple[str, str]] = []
    if (shop.city or "").strip() and not _has_badge(user, "pioneer") and _is_first_in_city(db, shop):
        badges.append(("pioneer", shop.city.strip()))
    return _apply(db, user, group, events, badges, shop_id=shop.id, notify=notify)


def revoke_place_bonus(db: Session, shop: Shop, note: str = "管理员撤销加分") -> list[int]:
    """Admin judged the place inaccurate / a duplicate: the creation points go back, the place stays and
    is never awarded again."""
    shop.points_revoked = True
    return _revoke(db, and_(PointEvent.reason == "place_new", PointEvent.shop_id == shop.id), note, name=shop.name)


def _commenter_ids(db: Session, shop_id: int) -> set[int]:
    """Users with an active review or an active review comment on the place."""
    a = {uid for (uid,) in db.query(Review.user_id).filter(Review.shop_id == shop_id, Review.status == "active").all()}
    b = {
        uid
        for (uid,) in db.query(ReviewComment.user_id)
        .join(Review, Review.id == ReviewComment.review_id)
        .filter(Review.shop_id == shop_id, Review.status == "active", ReviewComment.status == "active")
        .all()
    }
    return a | b


def settle_comment(db: Session, shop: Shop | None, actor_id: int) -> dict:
    """After a review or comment of ``actor_id`` on ``shop`` appeared, changed or disappeared: the actor's
    +1 (once per place, other people's places only) and the creator's +5 for this new commenter.
    Returns the actor's own award (for the response); the creator's part is silent but notified on titles."""
    if not _live(shop):
        return _empty()
    group = group_of(shop.category)["key"]
    actor = db.get(User, actor_id)
    if actor is None:
        return _empty()
    mine = 1 if (actor_id != shop.created_by and actor_id in _commenter_ids(db, shop.id)) else 0
    out = _settle(db, actor, group, "comment_other", shop, "", mine, f"评论「{shop.name}」")
    owner = _creator(db, shop)
    if owner is not None and owner.id != actor_id:
        _settle(db, owner, group, "place_commented", shop, f"commenter:{actor_id}", mine, f"「{shop.name}」被 {actor.nickname or actor.username} 评论")
    return out


def settle_favorite(db: Session, shop: Shop | None, actor_id: int) -> None:
    """After ``actor_id`` added / changed / removed a favourite on ``shop``: the creator's +2 per kind."""
    if not _live(shop):
        return
    owner = _creator(db, shop)
    if owner is None or owner.id == actor_id:
        return
    actor = db.get(User, actor_id)
    fav = db.query(Favorite).filter(Favorite.user_id == actor_id, Favorite.shop_id == shop.id).first()
    group = group_of(shop.category)["key"]
    who = (actor.nickname if actor else "") or "朋友"
    for kind in FAVORITE_KINDS:
        held = 1 if (fav is not None and fav.kind == kind) else 0
        _settle(db, owner, group, "place_favorited", shop, f"fav:{actor_id}:{kind}", held, f"「{shop.name}」被 {who} 收藏（{'想去' if kind == 'want' else '去过'}）")


def award_share(db: Session, shop: Shop | None, actor_id: int) -> dict:
    """Someone shared the place: the creator's +2, once per person and place."""
    if not _live(shop):
        return _empty()
    owner = _creator(db, shop)
    if owner is None or owner.id == actor_id:
        return _empty()
    actor = db.get(User, actor_id)
    name = (actor.nickname if actor else "") or "朋友"
    return _settle(db, owner, group_of(shop.category)["key"], "place_shared", shop, f"share:{actor_id}", 1, f"「{shop.name}」被 {name} 分享")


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
    """Legacy first-review awards were tied to the review itself."""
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
                "text": REASON_TEXT.get(ev.reason, ev.reason) if (ev.delta or 0) >= 0 else "积分扣回",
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


__all__ = [
    "ONCE_PER_SHOP",
    "POINT_RULES",
    "adjust",
    "award_place_created",
    "award_share",
    "badge_list",
    "board_title",
    "check_popular",
    "leaderboard",
    "next_tier",
    "players_count",
    "place_is_complete",
    "primary_title",
    "revoke_place_bonus",
    "revoke_review",
    "revoke_shop",
    "rules",
    "settle_comment",
    "settle_favorite",
    "summary",
]
