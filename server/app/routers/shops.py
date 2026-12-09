"""Shops: list/search/detail/create/update/photos, categories, map markers, similar shops."""
import math
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, File, HTTPException, UploadFile, status
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from sqlalchemy import func, or_
from sqlalchemy.orm import Session, joinedload

from ..ai.profile import heat, haversine_m, similar_shops
from ..deps import CurrentUser, DbSession, OptionalUser
from ..models import Category, Favorite, Review, Shop, ShopPhoto
from ..schemas import category, shop_detail, shop_summary
from ..storage import ImageError, delete_media, save_image

router = APIRouter(prefix="/api", tags=["shops"])


def _load_shop(db: Session, shop_id: int) -> Shop:
    shop = (
        db.query(Shop)
        .options(joinedload(Shop.category), joinedload(Shop.photos))
        .filter(Shop.id == shop_id)
        .first()
    )
    if shop is None or shop.status != "active" or shop.merged_into_id is not None:
        raise HTTPException(404, "店铺不存在")
    return shop


def _favorite_and_my_review(db: Session, shop_id: int, user) -> tuple[Favorite | None, int | None]:
    if user is None:
        return None, None
    fav = db.query(Favorite).filter(Favorite.user_id == user.id, Favorite.shop_id == shop_id).first()
    mine = db.query(Review.id).filter(Review.user_id == user.id, Review.shop_id == shop_id, Review.status == "active").first()
    return fav, (mine[0] if mine else None)


# ---------- categories ----------

@router.get("/categories")
def list_categories(db: DbSession):
    cats = db.query(Category).order_by(Category.sort, Category.id).all()
    return [category(c) for c in cats]


# ---------- shops ----------

@router.get("/shops")
def list_shops(
    db: DbSession,
    category_id: int | None = None,
    q: str | None = None,
    city: str | None = None,
    district: str | None = None,
    sort: str = "hot",
    lat: float | None = None,
    lng: float | None = None,
    radius_km: float | None = None,
    page: int = 1,
    page_size: int = 20,
):
    query = db.query(Shop).options(joinedload(Shop.category), joinedload(Shop.photos)).filter(
        Shop.status == "active", Shop.merged_into_id.is_(None)
    )
    if category_id:
        query = query.filter(Shop.category_id == category_id)
    if city:
        query = query.filter(Shop.city == city)
    if district:
        query = query.filter(Shop.district == district)
    if q:
        like = f"%{q.strip()}%"
        query = query.filter(or_(Shop.name.like(like), Shop.address.like(like), Shop.district.like(like)))
    shops = query.all()

    if lat is not None and lng is not None:
        for s in shops:
            s._distance = haversine_m(lat, lng, s.lat, s.lng) if (s.lat and s.lng) else None
        if radius_km:
            shops = [s for s in shops if s._distance is not None and s._distance <= radius_km * 1000]
    else:
        for s in shops:
            s._distance = None

    recent_cutoff = datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(days=30)
    recent_counts = dict(
        db.query(Review.shop_id, func.count(Review.id))
        .filter(Review.created_at >= recent_cutoff, Review.status == "active")
        .group_by(Review.shop_id)
        .all()
    )

    if sort == "near" and lat is not None and lng is not None:
        shops.sort(key=lambda s: s._distance if s._distance is not None else 1e12)
    elif sort == "score":
        shops.sort(key=lambda s: (-(s.ai_score or 0), -s.review_count))
    elif sort == "new":
        shops.sort(key=lambda s: -s.created_at.timestamp())
    elif sort == "reviews":
        shops.sort(key=lambda s: -s.review_count)
    else:  # hot
        shops.sort(key=lambda s: -heat(s, recent_counts.get(s.id, 0)))

    total = len(shops)
    start = (page - 1) * page_size
    rows = shops[start : start + page_size]
    items = [shop_summary(s, getattr(s, "_distance", None)) for s in rows]
    return {"items": items, "total": total, "page": page, "page_size": page_size, "has_more": page * page_size < total}


@router.get("/shops/hot")
def hot_shops(db: DbSession, category_id: int | None = None, limit: int = 10):
    limit = max(1, min(limit, 50))
    rows = (
        db.query(Shop)
        .options(joinedload(Shop.category), joinedload(Shop.photos))
        .filter(Shop.status == "active", Shop.merged_into_id.is_(None), Shop.review_count > 0)
    )
    if category_id:
        rows = rows.filter(Shop.category_id == category_id)
    shops = rows.all()
    shops.sort(key=lambda s: -heat(s))
    return [shop_summary(s) for s in shops[:limit]]


@router.get("/shops/map")
def map_shops(db: DbSession, min_lat: float | None = None, max_lat: float | None = None, min_lng: float | None = None, max_lng: float | None = None):
    query = db.query(Shop).options(joinedload(Shop.category)).filter(Shop.status == "active", Shop.merged_into_id.is_(None))
    if None not in (min_lat, max_lat, min_lng, max_lng):
        query = query.filter(Shop.lat >= min_lat, Shop.lat <= max_lat, Shop.lng >= min_lng, Shop.lng <= max_lng)
    return [
        {
            "id": s.id,
            "name": s.name,
            "lat": s.lat,
            "lng": s.lng,
            "address": s.address,
            "district": s.district,
            "ai_score": s.ai_score,
            "review_count": s.review_count,
            "category": {"id": s.category.id, "name": s.category.name, "emoji": s.category.emoji} if s.category else None,
        }
        for s in query.all()
        if s.lat and s.lng
    ]


@router.get("/shops/{shop_id}")
def shop_detail_endpoint(shop_id: int, db: DbSession, user: OptionalUser):
    shop = _load_shop(db, shop_id)
    fav, mine = _favorite_and_my_review(db, shop.id, user)
    pending = db.query(func.count(Review.id)).filter(Review.shop_id == shop_id, Review.status == "active", Review.ai_status == "pending").scalar() or 0
    return shop_detail(shop, fav, mine, bool(user and user.is_admin), ai_pending=pending)


@router.get("/shops/{shop_id}/similar")
def shop_similar(shop_id: int, db: DbSession, limit: int = 5):
    shop = _load_shop(db, shop_id)
    items = similar_shops(db, shop, limit=max(1, min(limit, 10)))
    out = []
    for i in items:
        d = shop_summary(i["shop"])
        d["shared_tags"] = i["shared_tags"]
        d["distance_m"] = i["distance_m"]
        out.append(d)
    return out


class ShopIn(BaseModel):
    name: str = Field(min_length=1, max_length=80)
    category_id: int
    address: str = Field(default="", max_length=200)
    city: str = Field(default="", max_length=40)
    district: str = Field(default="", max_length=40)
    lat: float = 0.0
    lng: float = 0.0
    baidu_uid: str | None = Field(default=None, max_length=64)
    phone: str = Field(default="", max_length=40)
    business_hours: str = Field(default="", max_length=80)


class ShopPatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=80)
    category_id: int | None = None
    address: str | None = Field(default=None, max_length=200)
    phone: str | None = Field(default=None, max_length=40)
    business_hours: str | None = Field(default=None, max_length=80)


@router.post("/shops")
def create_shop(body: ShopIn, user: CurrentUser, db: DbSession):
    if db.get(Category, body.category_id) is None:
        raise HTTPException(400, "品类不存在")
    if body.baidu_uid:
        dup = db.query(Shop).filter(Shop.baidu_uid == body.baidu_uid, Shop.status == "active").first()
        if dup and dup.merged_into_id is None:
            return {"existing": True, "shop": shop_summary(dup), "message": "这家店已经有人添加过了"}
    shop = Shop(
        name=body.name.strip(),
        category_id=body.category_id,
        address=body.address.strip(),
        city=body.city.strip(),
        district=body.district.strip(),
        lat=body.lat,
        lng=body.lng,
        baidu_uid=body.baidu_uid,
        phone=body.phone.strip(),
        business_hours=body.business_hours.strip(),
        created_by=user.id,
    )
    db.add(shop)
    db.commit()
    db.refresh(shop)
    return JSONResponse(status_code=status.HTTP_201_CREATED, content={"existing": False, "shop": shop_summary(shop)})


@router.put("/shops/{shop_id}")
def update_shop(shop_id: int, body: ShopPatch, user: CurrentUser, db: DbSession):
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404, "店铺不存在")
    if shop.created_by != user.id and not user.is_admin:
        raise HTTPException(403, "只有添加这家店的人或管理员可以修改")
    if body.category_id is not None and db.get(Category, body.category_id) is None:
        raise HTTPException(400, "品类不存在")
    for k in ("name", "category_id", "address", "phone", "business_hours"):
        v = getattr(body, k)
        if v is not None:
            setattr(shop, k, v.strip() if isinstance(v, str) else v)
    db.commit()
    return shop_summary(shop)


@router.post("/shops/{shop_id}/photos")
async def upload_shop_photos(shop_id: int, user: CurrentUser, db: DbSession, files: list[UploadFile] = File(...)):
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404, "店铺不存在")
    if shop.created_by != user.id and not user.is_admin:
        raise HTTPException(403, "只有添加这家店的人或管理员可以上传照片")
    if len(shop.photos) + len(files) > 9:
        raise HTTPException(400, "每家店最多 9 张照片")
    saved = []
    for f in files:
        data = await f.read()
        try:
            img = save_image(data, "shops", f.content_type)
        except ImageError as e:
            raise HTTPException(400, str(e)) from e
        saved.append(ShopPhoto(shop_id=shop.id, path=img["path"], thumb=img["thumb"], sort=len(shop.photos) + len(saved)))
    db.add_all(saved)
    db.commit()
    rows = db.query(ShopPhoto).filter(ShopPhoto.shop_id == shop.id).order_by(ShopPhoto.sort).all()
    return [{"path": p.path, "thumb": p.thumb} for p in rows]
