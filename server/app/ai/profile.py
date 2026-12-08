"""Shop aggregation (score, dims, tags) and similarity recommendations."""
from __future__ import annotations

import math
from collections import Counter

from sqlalchemy.orm import Session

from ..models import Review, Shop


def recompute_shop(db: Session, shop_id: int) -> Shop | None:
    shop = db.get(Shop, shop_id)
    if shop is None:
        return None
    active = db.query(Review).filter(Review.shop_id == shop_id, Review.status == "active").all()
    shop.review_count = len(active)
    scored = [r for r in active if r.ai_score is not None]
    if scored:
        shop.ai_score = round(sum(r.ai_score for r in scored) / len(scored), 1)
        dims = list(shop.category.dims or []) if shop.category else []
        out: dict[str, float | None] = {}
        for d in dims:
            vals = [r.ai_dims[d] for r in scored if r.ai_dims and r.ai_dims.get(d) is not None]
            out[d] = round(sum(vals) / len(vals), 1) if vals else None
        shop.ai_dims = out
        counter: Counter[str] = Counter()
        for r in scored:
            counter.update(r.ai_tags or [])
        shop.profile_tags = [t for t, _ in counter.most_common(8)]
    else:
        shop.ai_score = None
        shop.ai_dims = None
        shop.profile_tags = []
    db.commit()
    return shop


def heat(shop: Shop, recent_count: int = 0) -> float:
    return (shop.ai_score or 0.0) * math.log2(2 + shop.review_count) + recent_count * 0.2


def haversine_m(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6_371_000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = math.radians(lat2 - lat1), math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def similar_shops(db: Session, shop: Shop, limit: int = 5, radius_m: float = 3000.0) -> list[dict]:
    """Same-area, similar-taste shops. Each item: {shop, score, shared_tags, distance_m}."""
    q = db.query(Shop).filter(Shop.id != shop.id, Shop.status == "active", Shop.merged_into_id.is_(None))
    if shop.city:
        q = q.filter(Shop.city == shop.city)
    candidates = q.all()
    if shop.lat and shop.lng:
        candidates = [
            c for c in candidates if not (c.lat and c.lng) or haversine_m(shop.lat, shop.lng, c.lat, c.lng) <= radius_m
        ]
    tags_a = set(shop.profile_tags or [])
    items = []
    for c in candidates:
        dist = haversine_m(shop.lat, shop.lng, c.lat, c.lng) if (shop.lat and shop.lng and c.lat and c.lng) else 0.0
        tags_b = set(c.profile_tags or [])
        shared = tags_a & tags_b
        jaccard = len(shared) / len(tags_a | tags_b) if (tags_a | tags_b) else 0.0
        score = jaccard * 0.7 + ((c.ai_score or 0) / 5.0) * 0.3 + (0.1 if c.category_id == shop.category_id else 0.0) - (dist / radius_m) * 0.05
        items.append({"shop": c, "score": round(score, 4), "shared_tags": sorted(shared), "distance_m": round(dist)})
    items.sort(key=lambda x: x["score"], reverse=True)
    result = [i for i in items if i["shared_tags"]][:limit]
    if len(result) < min(3, limit):
        # not enough tag overlap yet: fall back to nearby shops of the same category, by score
        seen = {i["shop"].id for i in result}
        for i in items:
            if len(result) >= limit:
                break
            if i["shop"].id in seen:
                continue
            if i["shop"].category_id == shop.category_id and (i["shop"].ai_score is not None or i["shop"].review_count):
                result.append(i)
                seen.add(i["shop"].id)
    return result
