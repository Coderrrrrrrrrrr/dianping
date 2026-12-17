"""Favorites (想去 / 去过) and notifications."""
from fastapi import APIRouter, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import joinedload

from ..achievements import check_popular, settle_favorite
from ..ai.profile import recompute_shop
from ..deps import CurrentUser, DbSession
from ..models import Favorite, Notification, ReviewComment, Shop
from ..schemas import notification, shop_summary
from ..sync_state import bump_category_data

router = APIRouter(prefix="/api", tags=["me"])


class FavoriteIn(BaseModel):
    kind: str  # want | been | none


@router.put("/me/favorites/{shop_id}")
def set_favorite(shop_id: int, body: FavoriteIn, user: CurrentUser, db: DbSession):
    shop = db.get(Shop, shop_id)
    if shop is None or shop.status != "active":
        raise HTTPException(404, "店铺不存在")
    if body.kind not in ("want", "been", "none"):
        raise HTTPException(400, "kind 必须是 want、been 或 none")
    fav = db.query(Favorite).filter(Favorite.user_id == user.id, Favorite.shop_id == shop_id).first()
    if body.kind == "none":
        if fav:
            db.delete(fav)
            shop.favorite_count = max(0, (shop.favorite_count or 0) - 1)
    elif fav is None:
        db.add(Favorite(user_id=user.id, shop_id=shop_id, kind=body.kind))
        shop.favorite_count = (shop.favorite_count or 0) + 1
        db.flush()
        check_popular(db, shop)  # achievements: the creator's place reached POPULAR_FAVORITES saves
    else:
        fav.kind = body.kind
    db.flush()
    settle_favorite(db, shop, user.id)  # achievements: the creator's +2 per kind follows the favourite
    bump_category_data(db, shop.category_id)
    db.commit()
    return {"shop_id": shop_id, "favorited": body.kind if body.kind != "none" else None}


@router.get("/notifications")
def list_notifications(user: CurrentUser, db: DbSession, page: int = 1, page_size: int = 30, unread_only: bool = False):
    q = (
        db.query(Notification)
        .options(joinedload(Notification.actor), joinedload(Notification.review))
        .filter(Notification.user_id == user.id)
    )
    unread = q.filter(Notification.is_read.is_(False)).count()
    if unread_only:
        q = q.filter(Notification.is_read.is_(False))
    q = q.order_by(Notification.created_at.desc())
    total = q.count()
    rows = q.offset((page - 1) * page_size).limit(page_size).all()
    comment_ids = [n.comment_id for n in rows if n.comment_id]
    comments = {c.id: c.content for c in db.query(ReviewComment).filter(ReviewComment.id.in_(comment_ids)).all()} if comment_ids else {}
    # hide notifications whose review was deleted; achievement / badge notices have no review and always stay
    rows = [n for n in rows if n.type in ("achievement", "badge") or (n.review is not None and n.review.status == "active")]
    return {
        "items": [notification(n, comments.get(n.comment_id)) for n in rows],
        "unread_count": unread,
        "total": total,
        "page": page,
        "page_size": page_size,
        "has_more": page * page_size < total,
    }


class ReadIn(BaseModel):
    ids: list[int] | None = None


@router.post("/notifications/read")
def mark_read(body: ReadIn, user: CurrentUser, db: DbSession):
    q = db.query(Notification).filter(Notification.user_id == user.id, Notification.is_read.is_(False))
    if body.ids:
        q = q.filter(Notification.id.in_(body.ids))
    n = q.update({"is_read": True})
    db.commit()
    return {"marked": n}
