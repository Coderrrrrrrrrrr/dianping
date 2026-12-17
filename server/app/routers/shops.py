"""Places (shops): two-level categories, SQL pagination, privacy-enforced map/detail/sync."""
from __future__ import annotations

from collections import defaultdict

from fastapi import APIRouter, File, HTTPException, Request, Response, UploadFile, status
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field
from sqlalchemy import and_, case, func, or_
from sqlalchemy.orm import Session, joinedload

from ..achievements import award_place_created, award_share
from ..ai.profile import haversine_m, heat, similar_shops
from ..deps import CurrentUser, DbSession, OptionalUser
from ..groups import GROUP_ORDER, GROUPS, clean_meta, group_of, group_order_key
from ..models import Category, Favorite, Review, Shop, ShopPhoto, ShopShare
from ..privacy import can_see_full, normalize_city, resolve_city_center
from ..schemas import category, group_def, shop_detail, shop_summary
from ..storage import ImageError, save_image
from ..sync_state import bump_category_data, read_versions

router = APIRouter(prefix="/api", tags=["shops"])

MAX_PAGE_SIZE = 50
MAX_MAP_POINTS = 200
MAX_SNAPSHOT_ITEMS = 1000


def _load_shop(db: Session, shop_id: int) -> Shop:
    shop = (
        db.query(Shop)
        .options(joinedload(Shop.category), joinedload(Shop.photos))
        .filter(Shop.id == shop_id)
        .first()
    )
    if shop is None or shop.status != "active" or shop.merged_into_id is not None:
        raise HTTPException(404, "地点不存在")
    return shop


def _favorite_and_my_review(db: Session, shop_id: int, user) -> tuple[Favorite | None, int | None]:
    if user is None:
        return None, None
    fav = db.query(Favorite).filter(Favorite.user_id == user.id, Favorite.shop_id == shop_id).first()
    mine = db.query(Review.id).filter(Review.user_id == user.id, Review.shop_id == shop_id, Review.status == "active").first()
    return fav, (mine[0] if mine else None)


def _etag_check(request: Request, response: Response, etag: str) -> Response | None:
    response.headers["ETag"] = etag
    response.headers["Cache-Control"] = "no-cache"
    if request.headers.get("if-none-match") == etag:
        return Response(status_code=304, headers={"ETag": etag, "Cache-Control": "no-cache"})
    return None


def _is_full_expr(viewer_id: int | None):
    if viewer_id is None:
        return Shop.visibility != "private"
    return or_(Shop.visibility != "private", Shop.created_by == viewer_id)


def _in_bbox(lat: float, lng: float, min_lat: float | None, max_lat: float | None, min_lng: float | None, max_lng: float | None) -> bool:
    if None in (min_lat, max_lat, min_lng, max_lng):
        return True
    return min_lat <= lat <= max_lat and min_lng <= lng <= max_lng  # type: ignore[operator]


# ---------- categories, boards & sync versions ----------

@router.get("/categories")
def list_categories(request: Request, response: Response, db: DbSession, group: str | None = None):
    ver = read_versions(db)["categories"]
    etag = f'"cats-{ver}-{group or "all"}"'
    not_mod = _etag_check(request, response, etag)
    if not_mod is not None:
        return not_mod
    q = db.query(Category)
    if group:
        q = q.filter(Category.group == group)
    cats = q.order_by(Category.sort, Category.id).all()
    cats.sort(key=lambda c: (group_order_key(c.group), c.sort, c.id))
    return [category(c) for c in cats]


@router.get("/groups")
def list_groups(request: Request, response: Response, db: DbSession):
    """Two-level board -> categories tree with board metadata (fields, hints, privacy defaults)."""
    ver = read_versions(db)["categories"]
    etag = f'"groups-{ver}"'
    not_mod = _etag_check(request, response, etag)
    if not_mod is not None:
        return not_mod
    cats = db.query(Category).order_by(Category.sort, Category.id).all()
    by_group: dict[str, list[Category]] = defaultdict(list)
    for c in cats:
        by_group[group_of(c)["key"]].append(c)
    return {
        "version": ver,
        "groups": [group_def(k, by_group.get(k, [])) for k in GROUP_ORDER],
    }


@router.get("/sync/versions")
def sync_versions(db: DbSession):
    """Tiny (~200 B) version summary so clients skip downloading unchanged categories."""
    return read_versions(db)


@router.get("/shops/snapshot")
def shop_snapshot(
    request: Request,
    response: Response,
    db: DbSession,
    viewer: OptionalUser,
    category_id: int | None = None,
    group: str | None = None,
):
    """Category- or board-level snapshot for client-side caching (privacy-enforced per viewer)."""
    if category_id is None and not group:
        raise HTTPException(400, "需要指定 category_id 或 group")
    if group and group not in GROUPS:
        raise HTTPException(400, "未知的板块")
    vid = viewer.id if viewer else None
    versions = read_versions(db)
    scope_ver = versions["cats"].get(str(category_id), 0) if category_id is not None else versions["groups"].get(group or "", 0)
    etag = f'"snap-{vid or 0}-{category_id or 0}-{group or "all"}-{scope_ver}"'
    not_mod = _etag_check(request, response, etag)
    if not_mod is not None:
        return not_mod

    q = (
        db.query(Shop)
        .options(joinedload(Shop.category), joinedload(Shop.photos))
        .filter(Shop.status == "active", Shop.merged_into_id.is_(None))
    )
    if category_id is not None:
        q = q.filter(Shop.category_id == category_id)
    elif group:
        cat_ids = [c.id for c in db.query(Category.id).filter(Category.group == group).all()]
        if not cat_ids:
            return {"version": scope_ver, "category_id": category_id, "group": group, "items": [], "truncated": False}
        q = q.filter(Shop.category_id.in_(cat_ids))
    rows = q.order_by(Shop.updated_at.desc(), Shop.id.desc()).limit(MAX_SNAPSHOT_ITEMS + 1).all()
    truncated = len(rows) > MAX_SNAPSHOT_ITEMS
    rows = rows[:MAX_SNAPSHOT_ITEMS]
    return {
        "version": scope_ver,
        "category_id": category_id,
        "group": group,
        "truncated": truncated,
        "items": [shop_summary(s, viewer_id=vid) for s in rows],
    }


# ---------- shops list / search ----------

@router.get("/shops")
def list_shops(
    db: DbSession,
    viewer: OptionalUser,
    group: str | None = None,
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
    page = max(1, page)
    page_size = max(1, min(page_size, MAX_PAGE_SIZE))
    vid = viewer.id if viewer else None
    full_expr = _is_full_expr(vid)

    query = db.query(Shop).filter(Shop.status == "active", Shop.merged_into_id.is_(None))
    if category_id:
        query = query.filter(Shop.category_id == category_id)
    elif group:
        if group not in GROUPS:
            raise HTTPException(400, "未知的板块")
        cat_ids = [c.id for c in db.query(Category.id).filter(Category.group == group).all()]
        if not cat_ids:
            return {"items": [], "total": 0, "page": page, "page_size": page_size, "has_more": False}
        query = query.filter(Shop.category_id.in_(cat_ids))

    if city:
        norm = normalize_city(city)
        raw = city.strip()
        query = query.filter(or_(Shop.city == raw, Shop.city == norm, Shop.city.like(f"%{norm.rstrip('市')}%")))

    if district:
        # Never let non-owners probe private places by district
        query = query.filter(full_expr, Shop.district == district.strip())

    if q and q.strip():
        like = f"%{q.strip()}%"
        # Private places of others match ONLY by name or city (never by street address or district)
        query = query.filter(
            or_(
                Shop.name.like(like),
                Shop.city.like(like),
                and_(full_expr, or_(Shop.address.like(like), Shop.district.like(like))),
            )
        )

    if radius_km is not None and lat is not None and lng is not None:
        # Never expose private places of others via radius filtering (prevents triangulation)
        query = query.filter(full_expr)

    if sort == "near" and lat is not None and lng is not None:
        # Distance sorting requires haversine; keep it bounded and only include places with visible coords
        rows = (
            query.filter(full_expr)
            .options(joinedload(Shop.category), joinedload(Shop.photos))
            .limit(MAX_SNAPSHOT_ITEMS)
            .all()
        )
        scored: list[tuple[float, Shop]] = []
        for s in rows:
            d = haversine_m(lat, lng, s.lat, s.lng) if (s.lat and s.lng) else None
            if radius_km is not None and (d is None or d > radius_km * 1000):
                continue
            scored.append((d if d is not None else 1e12, s))
        scored.sort(key=lambda x: x[0])
        total = len(scored)
        start = (page - 1) * page_size
        page_rows = scored[start : start + page_size]
        items = [shop_summary(s, None if d >= 1e11 else d, viewer_id=vid) for d, s in page_rows]
        return {"items": items, "total": total, "page": page, "page_size": page_size, "has_more": page * page_size < total}

    if radius_km is not None and lat is not None and lng is not None:
        # Radius filter with non-near sort: apply cheap bounding box in SQL first
        deg_lat = radius_km / 111.0
        deg_lng = radius_km / 85.0
        query = query.filter(Shop.lat >= lat - deg_lat, Shop.lat <= lat + deg_lat, Shop.lng >= lng - deg_lng, Shop.lng <= lng + deg_lng)

    total = query.count()
    score_col = func.coalesce(Shop.ai_score, -1.0)
    if sort == "score":
        order = (score_col.desc(), Shop.review_count.desc(), Shop.id.desc())
    elif sort == "new":
        order = (Shop.created_at.desc(), Shop.id.desc())
    elif sort == "reviews":
        order = (Shop.review_count.desc(), score_col.desc(), Shop.id.desc())
    else:  # hot — pushed down to SQL (monotonic with ai_score and review_count)
        hot_expr = case((Shop.ai_score.isnot(None), Shop.ai_score * (Shop.review_count + 1)), else_=0.0)
        order = (hot_expr.desc(), Shop.review_count.desc(), Shop.updated_at.desc(), Shop.id.desc())

    rows = (
        query.options(joinedload(Shop.category), joinedload(Shop.photos))
        .order_by(*order)
        .offset((page - 1) * page_size)
        .limit(page_size)
        .all()
    )
    items = []
    for s in rows:
        dist = None
        if lat is not None and lng is not None and can_see_full(s, vid) and s.lat and s.lng:
            dist = haversine_m(lat, lng, s.lat, s.lng)
        items.append(shop_summary(s, dist, viewer_id=vid))
    return {"items": items, "total": total, "page": page, "page_size": page_size, "has_more": page * page_size < total}


@router.get("/shops/hot")
def hot_shops(
    db: DbSession,
    viewer: OptionalUser,
    group: str | None = None,
    category_id: int | None = None,
    limit: int = 10,
):
    limit = max(1, min(limit, 50))
    vid = viewer.id if viewer else None
    rows = (
        db.query(Shop)
        .options(joinedload(Shop.category), joinedload(Shop.photos))
        .filter(Shop.status == "active", Shop.merged_into_id.is_(None), Shop.review_count > 0)
    )
    if category_id:
        rows = rows.filter(Shop.category_id == category_id)
    elif group:
        if group not in GROUPS:
            raise HTTPException(400, "未知的板块")
        cat_ids = [c.id for c in db.query(Category.id).filter(Category.group == group).all()]
        if not cat_ids:
            return []
        rows = rows.filter(Shop.category_id.in_(cat_ids))
    # Bound the SQL read, then rank by the exact heat() formula
    shops = rows.order_by(func.coalesce(Shop.ai_score, 0.0).desc(), Shop.review_count.desc()).limit(200).all()
    shops.sort(key=lambda s: -heat(s))
    return [shop_summary(s, viewer_id=vid) for s in shops[:limit]]


# ---------- map (viewport-scoped, zoom-graded, privacy-enforced) ----------

def _public_marker(s: Shop) -> dict:
    g = group_of(s.category)
    return {
        "kind": "place",
        "id": s.id,
        "name": s.name,
        "lat": s.lat,
        "lng": s.lng,
        "address": s.address,
        "city": normalize_city(s.city) or s.city or "",
        "district": s.district,
        "visibility": s.visibility or "public",
        "is_fuzzed": False,
        "group": g["key"],
        "color": (s.category.color if s.category and s.category.color else g["color"]),
        "ai_score": s.ai_score,
        "review_count": s.review_count,
        "category": {
            "id": s.category.id,
            "name": s.category.name,
            "emoji": s.category.emoji,
            "group": g["key"],
            "color": (s.category.color if s.category.color else g["color"]),
        }
        if s.category
        else None,
    }


def _private_city_markers(
    db: Session,
    private_shops: list[Shop],
    min_lat: float | None,
    max_lat: float | None,
    min_lng: float | None,
    max_lng: float | None,
) -> list[dict]:
    """Merges private places of other users into one official-centre 🔒 marker per city."""
    by_city: dict[str, list[Shop]] = defaultdict(list)
    for s in private_shops:
        c = normalize_city(s.city)
        if c:
            by_city[c].append(s)

    out: list[dict] = []
    for city_name, items in sorted(by_city.items()):
        center = resolve_city_center(db, city_name)
        if center is None:
            continue
        clat, clng = center
        if not _in_bbox(clat, clng, min_lat, max_lat, min_lng, max_lng):
            continue
        products: list[str] = []
        groups_seen: list[str] = []
        for s in items:
            gkey = group_of(s.category)["key"]
            if gkey not in groups_seen:
                groups_seen.append(gkey)
            prod = (s.meta or {}).get("products") if isinstance(s.meta, dict) else None
            if prod and prod not in products:
                products.append(prod)
        primary_group = groups_seen[0] if groups_seen else "source"
        out.append(
            {
                "kind": "private_city",
                "id": 0,
                "name": f"{city_name} · {len(items)} 个私密地点",
                "city": city_name,
                "count": len(items),
                "lat": clat,
                "lng": clng,
                "address": city_name,
                "district": "",
                "visibility": "private",
                "is_fuzzed": True,
                "group": primary_group,
                "color": GROUPS[primary_group]["color"],
                "products": products[:6],
                "shop_ids": [s.id for s in items[:50]],
                "ai_score": None,
                "review_count": sum(s.review_count or 0 for s in items),
                "category": None,
            }
        )
    return out


@router.get("/shops/map")
def map_shops(
    db: DbSession,
    viewer: OptionalUser,
    min_lat: float | None = None,
    max_lat: float | None = None,
    min_lng: float | None = None,
    max_lng: float | None = None,
    group: str | None = None,
    category_id: int | None = None,
    zoom: float | None = None,
    mode: str = "legacy",
    limit: int = MAX_MAP_POINTS,
):
    limit = max(1, min(limit, MAX_MAP_POINTS))
    vid = viewer.id if viewer else None
    full_expr = _is_full_expr(vid)

    base = db.query(Shop).filter(Shop.status == "active", Shop.merged_into_id.is_(None))
    if category_id:
        base = base.filter(Shop.category_id == category_id)
    elif group:
        if group not in GROUPS:
            raise HTTPException(400, "未知的板块")
        cat_ids = [c.id for c in db.query(Category.id).filter(Category.group == group).all()]
        if not cat_ids:
            return {"mode": "cities" if (zoom is not None and zoom < 13) else "points", "items": [], "private_cities": [], "truncated": False, "total_in_view": 0} if mode == "v2" else []
        base = base.filter(Shop.category_id.in_(cat_ids))

    # Zoomed-out overview (v2 only): return city bubbles instead of individual places
    if mode == "v2" and zoom is not None and zoom < 13:
        all_rows = base.options(joinedload(Shop.category)).all()
        city_public: dict[str, int] = defaultdict(int)
        city_private: dict[str, int] = defaultdict(int)
        city_groups: dict[str, set[str]] = defaultdict(set)
        for s in all_rows:
            c = normalize_city(s.city)
            if not c:
                continue
            if can_see_full(s, vid):
                city_public[c] += 1
            else:
                city_private[c] += 1
            city_groups[c].add(group_of(s.category)["key"])
        bubbles = []
        for city_name in sorted(set(city_public) | set(city_private)):
            center = resolve_city_center(db, city_name)
            if center is None:
                continue
            clat, clng = center
            if not _in_bbox(clat, clng, min_lat, max_lat, min_lng, max_lng):
                continue
            pub_n = city_public.get(city_name, 0)
            priv_n = city_private.get(city_name, 0)
            bubbles.append(
                {
                    "kind": "city_bubble",
                    "city": city_name,
                    "lat": clat,
                    "lng": clng,
                    "count": pub_n + priv_n,
                    "public_count": pub_n,
                    "private_count": priv_n,
                    "groups": sorted(city_groups[city_name]),
                }
            )
        return {"mode": "cities", "items": bubbles[:100], "private_cities": [], "truncated": len(bubbles) > 100, "total_in_view": len(bubbles)}

    # Individual visible points inside bbox (public + viewer's own private)
    vis_q = base.filter(full_expr, Shop.lat != 0, Shop.lng != 0)
    if None not in (min_lat, max_lat, min_lng, max_lng):
        vis_q = vis_q.filter(Shop.lat >= min_lat, Shop.lat <= max_lat, Shop.lng >= min_lng, Shop.lng <= max_lng)
    total_in_view = vis_q.count()
    vis_rows = (
        vis_q.options(joinedload(Shop.category))
        .order_by(func.coalesce(Shop.ai_score, -1.0).desc(), Shop.review_count.desc(), Shop.id.desc())
        .limit(limit)
        .all()
    )
    items = [_public_marker(s) for s in vis_rows]

    # Private places of other users -> merged city-level 🔒 markers (NEVER filtered by real lat/lng)
    priv_rows = base.filter(~full_expr).options(joinedload(Shop.category)).all()
    private_cities = _private_city_markers(db, priv_rows, min_lat, max_lat, min_lng, max_lng)

    if mode == "v2":
        return {
            "mode": "points",
            "items": items,
            "private_cities": private_cities,
            "truncated": total_in_view > limit,
            "total_in_view": total_in_view,
        }
    return items + private_cities


# ---------- detail, similar, create, update, photos ----------

@router.get("/shops/{shop_id}")
def shop_detail_endpoint(shop_id: int, db: DbSession, user: OptionalUser):
    shop = _load_shop(db, shop_id)
    fav, mine = _favorite_and_my_review(db, shop.id, user)
    pending = db.query(func.count(Review.id)).filter(Review.shop_id == shop_id, Review.status == "active", Review.ai_status == "pending").scalar() or 0
    return shop_detail(shop, fav, mine, bool(user and user.is_admin), ai_pending=pending, viewer_id=user.id if user else None)


@router.get("/shops/{shop_id}/similar")
def shop_similar(shop_id: int, db: DbSession, viewer: OptionalUser, limit: int = 5):
    shop = _load_shop(db, shop_id)
    vid = viewer.id if viewer else None
    items = similar_shops(db, shop, limit=max(1, min(limit, 10)), viewer_id=vid)
    out = []
    for i in items:
        d = shop_summary(i["shop"], viewer_id=vid)
        d["shared_tags"] = i["shared_tags"]
        d["distance_m"] = i["distance_m"] if can_see_full(i["shop"], vid) else None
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
    visibility: str | None = Field(default=None)  # public | private; None -> board default
    meta: dict | None = None


class ShopPatch(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=80)
    category_id: int | None = None
    address: str | None = Field(default=None, max_length=200)
    city: str | None = Field(default=None, max_length=40)
    district: str | None = Field(default=None, max_length=40)
    phone: str | None = Field(default=None, max_length=40)
    business_hours: str | None = Field(default=None, max_length=80)
    visibility: str | None = None
    meta: dict | None = None


@router.post("/shops")
def create_shop(body: ShopIn, user: CurrentUser, db: DbSession):
    cat = db.get(Category, body.category_id)
    if cat is None:
        raise HTTPException(400, "品类不存在")
    grp = group_of(cat)
    vis = body.visibility if body.visibility is not None else grp["default_visibility"]
    if vis not in ("public", "private"):
        raise HTTPException(400, "visibility 必须是 public 或 private")
    if body.baidu_uid:
        dup = db.query(Shop).options(joinedload(Shop.category), joinedload(Shop.photos)).filter(Shop.baidu_uid == body.baidu_uid, Shop.status == "active").first()
        if dup and dup.merged_into_id is None:
            return {"existing": True, "shop": shop_summary(dup, viewer_id=user.id), "message": "这个地点已经有人添加过了"}
    city = normalize_city(body.city) or body.city.strip()
    shop = Shop(
        name=body.name.strip(),
        category_id=body.category_id,
        address=body.address.strip(),
        city=city,
        district=body.district.strip(),
        lat=body.lat,
        lng=body.lng,
        baidu_uid=body.baidu_uid,
        phone=body.phone.strip(),
        business_hours=body.business_hours.strip(),
        visibility=vis,
        meta=clean_meta(grp, body.meta) or None,
        created_by=user.id,
    )
    db.add(shop)
    db.flush()
    bump_category_data(db, shop.category_id, grp["key"])
    # achievements: points for recording a new place (no points when the Baidu POI already existed)
    award = award_place_created(db, shop)
    db.commit()
    db.refresh(shop)
    if vis == "private" and city:
        resolve_city_center(db, city)
    return JSONResponse(
        status_code=status.HTTP_201_CREATED,
        content={"existing": False, "shop": shop_summary(shop, viewer_id=user.id), "points": award},
    )


@router.put("/shops/{shop_id}")
def update_shop(shop_id: int, body: ShopPatch, user: CurrentUser, db: DbSession):
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404, "地点不存在")
    if shop.created_by != user.id and not user.is_admin:
        raise HTTPException(403, "只有添加这个地点的人或管理员可以修改")
    old_cat_id = shop.category_id
    cat = db.get(Category, body.category_id) if body.category_id is not None else shop.category
    if body.category_id is not None and cat is None:
        raise HTTPException(400, "品类不存在")
    if body.visibility is not None and body.visibility not in ("public", "private"):
        raise HTTPException(400, "visibility 必须是 public 或 private")
    for k in ("name", "category_id", "address", "district", "phone", "business_hours", "visibility"):
        v = getattr(body, k)
        if v is not None:
            setattr(shop, k, v.strip() if isinstance(v, str) else v)
    if body.city is not None:
        shop.city = normalize_city(body.city) or body.city.strip()
    if body.meta is not None:
        shop.meta = clean_meta(group_of(cat), body.meta) or None
    bump_category_data(db, shop.category_id)
    if old_cat_id != shop.category_id:
        bump_category_data(db, old_cat_id)
    db.commit()
    db.refresh(shop)
    if shop.visibility == "private" and shop.city:
        resolve_city_center(db, shop.city)
    return shop_summary(shop, viewer_id=user.id)


@router.post("/shops/{shop_id}/photos")
async def upload_shop_photos(shop_id: int, user: CurrentUser, db: DbSession, files: list[UploadFile] = File(...)):
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404, "地点不存在")
    if shop.created_by != user.id and not user.is_admin:
        raise HTTPException(403, "只有添加这个地点的人或管理员可以上传照片")
    if len(shop.photos) + len(files) > 9:
        raise HTTPException(400, "每个地点最多 9 张照片")
    saved = []
    for f in files:
        data = await f.read()
        try:
            img = save_image(data, "shops", f.content_type)
        except ImageError as e:
            raise HTTPException(400, str(e)) from e
        saved.append(ShopPhoto(shop_id=shop.id, path=img["path"], thumb=img["thumb"], sort=len(shop.photos) + len(saved)))
    db.add_all(saved)
    bump_category_data(db, shop.category_id)
    db.commit()
    rows = db.query(ShopPhoto).filter(ShopPhoto.shop_id == shop.id).order_by(ShopPhoto.sort).all()
    return [{"path": p.path, "thumb": p.thumb} for p in rows]


@router.post("/shops/{shop_id}/share", status_code=200)
def share_shop(shop_id: int, user: CurrentUser, db: DbSession):
    """The app reports that the user shared this place (system share sheet). Recorded once per person and
    place, which is what the creator's 被分享 points are settled against."""
    shop = db.get(Shop, shop_id)
    if shop is None or shop.status != "active" or shop.merged_into_id is not None:
        raise HTTPException(404, "地点不存在")
    if db.query(ShopShare.id).filter(ShopShare.user_id == user.id, ShopShare.shop_id == shop_id).first() is None:
        db.add(ShopShare(user_id=user.id, shop_id=shop_id))
        db.flush()
    award_share(db, shop, user.id)
    db.commit()
    return {"shared": True}
