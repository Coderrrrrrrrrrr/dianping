"""Reviews: create/edit/delete, photos, likes, comments."""
from fastapi import APIRouter, File, HTTPException, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy.orm import joinedload

from ..achievements import revoke_review, settle_comment
from ..ai.profile import recompute_shop
from ..ai.worker import enqueue
from ..deps import CurrentUser, DbSession, OptionalUser
from ..groups import GROUPS
from ..models import Category, Favorite, Notification, Review, ReviewComment, ReviewLike, ReviewPhoto, Shop
from ..schemas import comment, review
from ..storage import ImageError, delete_media, save_image
from ..sync_state import bump_category_data

router = APIRouter(prefix="/api", tags=["reviews"])


class ReviewIn(BaseModel):
    content: str = Field(min_length=1, max_length=2000)
    price_per_person: float | None = Field(default=None, ge=0, lt=100000)


def _load_review(db, review_id: int) -> Review:
    r = (
        db.query(Review)
        .options(joinedload(Review.author), joinedload(Review.photos), joinedload(Review.shop).joinedload(Shop.category))
        .filter(Review.id == review_id)
        .first()
    )
    if r is None or r.status == "deleted":
        raise HTTPException(404, "点评不存在")
    return r


def _reset_ai(r: Review) -> None:
    if r.ai_overridden:
        return
    r.ai_status = "pending"
    r.ai_error = None
    r.ai_score = None
    r.ai_dims = None
    r.ai_tags = None
    r.ai_flags = None


def _liked(db, review_id: int, user_id: int | None) -> bool:
    if user_id is None:
        return False
    return db.query(ReviewLike).filter(ReviewLike.review_id == review_id, ReviewLike.user_id == user_id).first() is not None


@router.get("/reviews/latest")
def latest_reviews(db: DbSession, viewer: OptionalUser, limit: int = 10, group: str | None = None):
    """Global feed of the newest active reviews (home screen), optionally filtered by board."""
    q = (
        db.query(Review)
        .join(Shop, Shop.id == Review.shop_id)
        .options(joinedload(Review.author), joinedload(Review.shop).joinedload(Shop.category), joinedload(Review.photos))
        .filter(Review.status == "active", Shop.status == "active", Shop.merged_into_id.is_(None))
    )
    if group:
        if group not in GROUPS:
            raise HTTPException(400, "未知的板块")
        cat_ids = [c.id for c in db.query(Category.id).filter(Category.group == group).all()]
        if not cat_ids:
            return []
        q = q.filter(Shop.category_id.in_(cat_ids))
    rows = q.order_by(Review.created_at.desc()).limit(max(1, min(limit, 50))).all()
    vid = viewer.id if viewer else None
    liked_ids = set()
    if vid is not None and rows:
        liked_ids = {r[0] for r in db.query(ReviewLike.review_id).filter(ReviewLike.user_id == vid, ReviewLike.review_id.in_([r.id for r in rows])).all()}
    return [review(r, vid, r.id in liked_ids) for r in rows]


@router.get("/shops/{shop_id}/reviews")
def shop_reviews(shop_id: int, db: DbSession, viewer: OptionalUser, page: int = 1, page_size: int = 20):
    """Paginated active reviews of a shop, newest first."""
    q = (
        db.query(Review)
        .options(joinedload(Review.author), joinedload(Review.photos), joinedload(Review.shop).joinedload(Shop.category))
        .filter(Review.shop_id == shop_id, Review.status == "active")
    )
    total = q.count()
    rows = q.order_by(Review.created_at.desc()).offset((page - 1) * page_size).limit(page_size).all()
    vid = viewer.id if viewer else None
    liked = {r[0] for r in db.query(ReviewLike.review_id).filter(ReviewLike.user_id == vid, ReviewLike.review_id.in_([r.id for r in rows])).all()} if (vid and rows) else set()
    return {"items": [review(r, vid, r.id in liked) for r in rows], "total": total, "page": page, "page_size": page_size, "has_more": page * page_size < total}


@router.post("/shops/{shop_id}/reviews", status_code=201)
def create_review(shop_id: int, body: ReviewIn, user: CurrentUser, db: DbSession):
    shop = db.get(Shop, shop_id)
    if shop is None or shop.status != "active":
        raise HTTPException(404, "店铺不存在")
    r = Review(shop_id=shop_id, user_id=user.id, content=body.content.strip(), price_per_person=body.price_per_person)
    db.add(r)
    db.commit()
    db.refresh(r)
    # achievements: +1 to the author for commenting on someone else's place (once per place), +5 to the
    # place's creator for every new commenter
    award = settle_comment(db, shop, user.id)
    shop.review_count = (shop.review_count or 0) + 1
    bump_category_data(db, shop.category_id)
    enqueue(db, "score_review", r.id)
    db.commit()
    db.refresh(r)
    out = review(r, user.id, False)
    out["points"] = award
    return out


@router.put("/reviews/{review_id}")
def update_review(review_id: int, body: ReviewIn, user: CurrentUser, db: DbSession):
    r = _load_review(db, review_id)
    if r.user_id != user.id:
        raise HTTPException(403, "只能修改自己的点评")
    changed = r.content != body.content.strip() or (r.price_per_person or None) != (body.price_per_person or None)
    r.content = body.content.strip()
    r.price_per_person = body.price_per_person
    if changed:
        _reset_ai(r)
        enqueue(db, "score_review", r.id)
    db.commit()
    db.refresh(r)
    return review(r, user.id, _liked(db, r.id, user.id))


@router.delete("/reviews/{review_id}", status_code=204)
def delete_review(review_id: int, user: CurrentUser, db: DbSession):
    r = _load_review(db, review_id)
    if r.user_id != user.id and not user.is_admin:
        raise HTTPException(403, "无权删除这条点评")
    r.status = "deleted"
    r.ai_status = "pending"
    shop_id = r.shop_id
    for p in r.photos:
        delete_media(p.path)
    db.query(Notification).filter(Notification.review_id == r.id).delete()
    shop = db.get(Shop, shop_id)
    revoke_review(db, r.id, "点评已删除")  # legacy first-review awards were tied to the review itself
    db.flush()
    settle_comment(db, shop, r.user_id)  # achievements: comment points follow the content that earned them
    db.commit()
    recompute_shop(db, shop_id)


@router.post("/reviews/{review_id}/photos")
async def upload_review_photos(review_id: int, user: CurrentUser, db: DbSession, files: list[UploadFile] = File(...)):
    r = _load_review(db, review_id)
    if r.user_id != user.id:
        raise HTTPException(403, "只能给自己的点评上传图片")
    if len(r.photos) + len(files) > 9:
        raise HTTPException(400, "每条点评最多 9 张图片")
    for f in files:
        data = await f.read()
        try:
            img = save_image(data, "reviews", f.content_type)
        except ImageError as e:
            raise HTTPException(400, str(e)) from e
        db.add(ReviewPhoto(review_id=r.id, path=img["path"], thumb=img["thumb"], sort=len(r.photos)))
    db.commit()
    db.refresh(r)
    return review(r, user.id, _liked(db, r.id, user.id))


# ---------- likes ----------

@router.put("/reviews/{review_id}/like")
def like_review(review_id: int, user: CurrentUser, db: DbSession):
    r = _load_review(db, review_id)
    if r.status != "active":
        raise HTTPException(404, "点评不存在")
    if not _liked(db, r.id, user.id):
        db.add(ReviewLike(review_id=r.id, user_id=user.id))
        r.like_count = (r.like_count or 0) + 1
        if r.user_id != user.id:
            db.add(Notification(user_id=r.user_id, type="like", actor_user_id=user.id, review_id=r.id))
    db.commit()
    return {"liked": True, "like_count": r.like_count}


@router.delete("/reviews/{review_id}/like")
def unlike_review(review_id: int, user: CurrentUser, db: DbSession):
    r = _load_review(db, review_id)
    row = db.query(ReviewLike).filter(ReviewLike.review_id == r.id, ReviewLike.user_id == user.id).first()
    if row:
        db.delete(row)
        r.like_count = max(0, (r.like_count or 0) - 1)
        db.query(Notification).filter(
            Notification.review_id == r.id, Notification.actor_user_id == user.id, Notification.type == "like"
        ).delete()
    db.commit()
    return {"liked": False, "like_count": r.like_count}


# ---------- comments ----------

class CommentIn(BaseModel):
    content: str = Field(min_length=1, max_length=500)


@router.get("/reviews/{review_id}/comments")
def list_comments(review_id: int, db: DbSession, viewer: OptionalUser):
    r = _load_review(db, review_id)
    rows = (
        db.query(ReviewComment)
        .options(joinedload(ReviewComment.author))
        .filter(ReviewComment.review_id == r.id, ReviewComment.status == "active")
        .order_by(ReviewComment.created_at)
        .all()
    )
    mine = viewer.id if viewer else None
    return [{**comment(c), "can_delete": c.user_id == mine or bool(viewer and viewer.is_admin)} for c in rows]


@router.post("/reviews/{review_id}/comments", status_code=201)
def add_comment(review_id: int, body: CommentIn, user: CurrentUser, db: DbSession):
    r = _load_review(db, review_id)
    if r.status != "active":
        raise HTTPException(404, "点评不存在")
    c = ReviewComment(review_id=r.id, user_id=user.id, content=body.content.strip())
    db.add(c)
    db.flush()
    r.comment_count = (r.comment_count or 0) + 1
    if r.user_id != user.id:
        db.add(Notification(user_id=r.user_id, type="comment", actor_user_id=user.id, review_id=r.id, comment_id=c.id))
    db.flush()
    award = settle_comment(db, r.shop, user.id)  # achievements: a comment counts like a review
    db.commit()
    db.refresh(c)
    return {**comment(c), "points": award}


@router.delete("/comments/{comment_id}", status_code=204)
def delete_comment(comment_id: int, user: CurrentUser, db: DbSession):
    c = db.get(ReviewComment, comment_id)
    if c is None:
        raise HTTPException(404, "评论不存在")
    if c.user_id != user.id and not user.is_admin:
        raise HTTPException(403, "无权删除这条评论")
    c.status = "deleted"
    r = db.get(Review, c.review_id)
    if r:
        r.comment_count = max(0, (r.comment_count or 0) - 1)
    db.query(Notification).filter(Notification.comment_id == c.id).delete()
    db.flush()
    settle_comment(db, r.shop if r else None, c.user_id)  # achievements: the comment's points go back with it
    db.commit()
