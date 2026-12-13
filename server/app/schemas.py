"""Dict builders for API responses (keeps the routers small and the shapes explicit)."""
from __future__ import annotations

from datetime import datetime, timezone

from .achievements import primary_title
from .groups import GROUPS, group_of
from .models import (
    AppVersion,
    Category,
    Favorite,
    Notification,
    Review,
    ReviewComment,
    Shop,
    User,
)
from .privacy import can_see_full, filter_meta, normalize_city


def _iso(dt: datetime | None) -> str | None:
    if not dt:
        return None
    if dt.tzinfo is None:  # SQLite returns naive datetimes; we always store UTC
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc).isoformat(timespec="seconds")


def user_public(u: User) -> dict:
    tier, group, title = primary_title(u.board_points)
    return {
        "id": u.id,
        "nickname": u.nickname,
        "avatar": u.avatar,
        "bio": u.bio,
        "created_at": _iso(u.created_at),
        # achievements: cached totals (see achievements.py); title is the highest one the user holds
        "points": u.points or 0,
        "title": title,
        "tier": tier,
        "title_group": group,
    }


def user_private(u: User) -> dict:
    d = user_public(u)
    d.update(
        {
            "username": u.username,
            "real_name": u.real_name,
            "phone": u.phone,
            "wechat": u.wechat,
            "is_admin": u.is_admin,
            "board_points": u.board_points or {},
            "badges": u.badges or [],
        }
    )
    return d


def user_admin(u: User, review_count: int, favorite_count: int) -> dict:
    d = user_private(u)
    d.update(
        {
            "is_banned": u.is_banned,
            "last_login_at": _iso(u.last_login_at),
            "review_count": review_count,
            "favorite_count": favorite_count,
        }
    )
    return d


def category(c: Category) -> dict:
    g = group_of(c)
    return {
        "id": c.id,
        "name": c.name,
        "emoji": c.emoji,
        "dims": list(c.dims or g["dims"]),
        "sort": c.sort,
        "group": g["key"],
        "group_name": g["name"],
        "color": c.color or g["color"],
        "ai_hint": c.ai_hint or "",
        "default_visibility": g["default_visibility"],
        "price_label": g["price_label"],
        "favorite_labels": g["favorite_labels"],
    }


def group_def(group_key: str, cats: list[Category]) -> dict:
    g = GROUPS[group_key]
    return {
        "key": g["key"],
        "name": g["name"],
        "emoji": g["emoji"],
        "color": g["color"],
        "dims": list(g["dims"]),
        "price_label": g["price_label"],
        "price_hint": g["price_hint"],
        "favorite_labels": list(g["favorite_labels"]),
        "default_visibility": g["default_visibility"],
        "review_hint": g["review_hint"],
        "fields": g["fields"],
        "categories": [category(c) for c in cats],
    }


def shop_summary(s: Shop, distance_m: float | None = None, *, viewer_id: int | None = None) -> dict:
    full = can_see_full(s, viewer_id)
    cover = s.photos[0].path if s.photos else None
    cover_thumb = s.photos[0].thumb if s.photos else None
    g = group_of(s.category)
    cat_obj = None
    if s.category:
        cat_obj = {
            "id": s.category.id,
            "name": s.category.name,
            "emoji": s.category.emoji,
            "group": g["key"],
            "color": s.category.color or g["color"],
        }
    city_label = normalize_city(s.city) or s.city or ""
    return {
        "id": s.id,
        "name": s.name,
        "cover": cover,
        "cover_thumb": cover_thumb,
        "category": cat_obj,
        "group": g["key"],
        "visibility": s.visibility or "public",
        "is_fuzzed": not full,
        "address": s.address if full else (city_label or "仅公开到城市"),
        "city": city_label,
        "district": s.district if full else "",
        "lat": s.lat if full else None,
        "lng": s.lng if full else None,
        "meta": filter_meta(s, full),
        "ai_score": s.ai_score,
        "ai_dims": s.ai_dims or {},
        "tags": list(s.profile_tags or [])[:5],
        "review_count": s.review_count,
        "favorite_count": s.favorite_count,
        "distance_m": (round(distance_m) if distance_m is not None else None) if full else None,
        "updated_at": _iso(s.updated_at),
    }


def shop_detail(
    s: Shop,
    favorite: Favorite | None,
    my_review_id: int | None,
    viewer_is_admin: bool,
    ai_pending: int = 0,
    *,
    viewer_id: int | None = None,
) -> dict:
    full = can_see_full(s, viewer_id)
    d = shop_summary(s, viewer_id=viewer_id)
    d.update(
        {
            "phone": s.phone if full else "",
            "business_hours": s.business_hours if full else "",
            "photos": [{"path": p.path, "thumb": p.thumb} for p in s.photos],
            "favorited": favorite.kind if favorite else None,
            "my_review_id": my_review_id,
            "created_at": _iso(s.created_at),
            "created_by": s.created_by,
            "can_edit": (viewer_id is not None and s.created_by == viewer_id) or viewer_is_admin,
            "status": s.status if viewer_is_admin else "active",
            "baidu_uid": s.baidu_uid if full else None,
            "all_tags": list(s.profile_tags or []),
            "ai_pending": ai_pending,
        }
    )
    return d


def review(r: Review, viewer_id: int | None, liked: bool) -> dict:
    shop_obj = None
    if r.shop:
        g = group_of(r.shop.category)
        shop_obj = {
            "id": r.shop.id,
            "name": r.shop.name,
            "group": g["key"],
            "price_label": g["price_label"],
            "visibility": r.shop.visibility or "public",
            "is_fuzzed": not can_see_full(r.shop, viewer_id),
        }
    return {
        "id": r.id,
        "shop": shop_obj,
        "author": user_public(r.author),
        "content": r.content,
        "price_per_person": r.price_per_person,
        "photos": [{"path": p.path, "thumb": p.thumb} for p in r.photos],
        "ai_status": r.ai_status,
        "ai_score": r.ai_score,
        "ai_dims": r.ai_dims or {},
        "ai_tags": list(r.ai_tags or []),
        "ai_price": r.ai_price,
        "ai_flags": list(r.ai_flags or []),
        "ai_overridden": r.ai_overridden,
        "like_count": r.like_count,
        "comment_count": r.comment_count,
        "liked": liked,
        "can_edit": viewer_id == r.user_id,
        "status": r.status,
        "created_at": _iso(r.created_at),
        "updated_at": _iso(r.updated_at),
    }


def comment(c: ReviewComment) -> dict:
    return {
        "id": c.id,
        "review_id": c.review_id,
        "author": user_public(c.author),
        "content": c.content,
        "created_at": _iso(c.created_at),
    }


def notification(n: Notification, comment_text: str | None = None) -> dict:
    if n.type in ("achievement", "badge") or n.review is None:
        preview = n.text or ""  # achievement / badge notices carry their own short text
    elif n.type == "comment" and comment_text:
        preview = comment_text
    else:
        preview = n.review.content[:60] if n.review.content else ""
    return {
        "id": n.id,
        "type": n.type,
        "actor": user_public(n.actor) if n.actor else None,
        "review_id": n.review_id,
        "shop": {"id": n.review.shop.id, "name": n.review.shop.name} if n.review and n.review.shop else None,
        "comment_id": n.comment_id,
        "preview": preview,
        "text": n.text or "",
        "is_read": n.is_read,
        "created_at": _iso(n.created_at),
    }


def app_version(v: AppVersion, base_url: str) -> dict:
    return {
        "id": v.id,
        "version_name": v.version_name,
        "version_code": v.version_code,
        "size": v.size,
        "sha256": v.sha256,
        "notes": v.notes,
        "is_latest": v.is_latest,
        "is_force": v.is_force,
        "url": f"{base_url}/apks/{v.apk_path}",
        "created_at": _iso(v.created_at),
    }
