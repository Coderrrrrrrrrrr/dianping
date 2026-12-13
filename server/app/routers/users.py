"""Public user profiles, my reviews, my favorites."""
from fastapi import APIRouter, HTTPException
from sqlalchemy import func
from sqlalchemy.orm import Session, joinedload

from ..deps import CurrentUser, DbSession, OptionalUser
from ..groups import GROUPS
from ..models import Category, Favorite, Review, Shop, User
from ..schemas import review, shop_summary, user_public

router = APIRouter(prefix="/api", tags=["users"])


def paginate(params: dict, page: int, page_size: int, total: int) -> dict:
    return {"items": params, "total": total, "page": page, "page_size": page_size, "has_more": page * page_size < total}


def _liked_map(db: Session, review_ids: list[int], viewer_id: int | None) -> set[int]:
    if not review_ids or viewer_id is None:
        return set()
    from ..models import ReviewLike

    rows = db.query(ReviewLike.review_id).filter(ReviewLike.user_id == viewer_id, ReviewLike.review_id.in_(review_ids)).all()
    return {r[0] for r in rows}


@router.get("/users/{user_id}")
def user_profile(user_id: int, db: DbSession):
    u = db.get(User, user_id)
    if u is None or u.is_banned:
        raise HTTPException(404, "用户不存在")
    d = user_public(u)
    d["review_count"] = db.query(func.count(Review.id)).filter(Review.user_id == user_id, Review.status == "active").scalar() or 0
    return d


@router.get("/users/{user_id}/reviews")
def user_reviews(user_id: int, db: DbSession, viewer: OptionalUser, page: int = 1, page_size: int = 20):
    q = (
        db.query(Review)
        .options(joinedload(Review.author), joinedload(Review.photos), joinedload(Review.shop).joinedload(Shop.category))
        .filter(Review.user_id == user_id, Review.status == "active")
    )
    total = q.count()
    rows = q.order_by(Review.created_at.desc()).offset((page - 1) * page_size).limit(page_size).all()
    liked = _liked_map(db, [r.id for r in rows], viewer.id if viewer else None)
    return paginate([review(r, viewer.id if viewer else None, r.id in liked) for r in rows], page, page_size, total)


@router.get("/me/reviews")
def my_reviews(user: CurrentUser, db: DbSession, page: int = 1, page_size: int = 20):
    q = (
        db.query(Review)
        .options(joinedload(Review.author), joinedload(Review.photos), joinedload(Review.shop).joinedload(Shop.category))
        .filter(Review.user_id == user.id, Review.status != "deleted")
    )
    total = q.count()
    rows = q.order_by(Review.created_at.desc()).offset((page - 1) * page_size).limit(page_size).all()
    liked = _liked_map(db, [r.id for r in rows], user.id)
    return paginate([review(r, user.id, r.id in liked) for r in rows], page, page_size, total)


@router.get("/me/favorites")
def my_favorites(user: CurrentUser, db: DbSession, kind: str = "want", group: str | None = None, page: int = 1, page_size: int = 50):
    if kind not in ("want", "been"):
        raise HTTPException(400, "kind 必须是 want 或 been")
    q = (
        db.query(Favorite, Shop)
        .join(Shop, Shop.id == Favorite.shop_id)
        .options(joinedload(Shop.category), joinedload(Shop.photos))
        .filter(Favorite.user_id == user.id, Favorite.kind == kind, Shop.status == "active", Shop.merged_into_id.is_(None))
    )
    if group:
        if group not in GROUPS:
            raise HTTPException(400, "未知的板块")
        cat_ids = [c.id for c in db.query(Category.id).filter(Category.group == group).all()]
        if not cat_ids:
            return paginate([], page, page_size, 0)
        q = q.filter(Shop.category_id.in_(cat_ids))
    total = q.count()
    rows = q.order_by(Favorite.created_at.desc()).offset((page - 1) * page_size).limit(page_size).all()
    return paginate([shop_summary(s, viewer_id=user.id) for _, s in rows], page, page_size, total)
