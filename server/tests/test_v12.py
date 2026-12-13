"""Tests for v1.2.0 server features: boards/two-level categories, migration, privacy model,
zoom-graded viewport map, sync versions & category snapshots, AI board-specific hints, admin transparency.
"""
from __future__ import annotations

import sqlite3
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.main import app


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as c:
        yield c


def _register(client: TestClient, username: str, real_name: str) -> dict:
    r = client.post(
        "/api/auth/register",
        json={"username": username, "password": "secret123", "real_name": real_name},
    )
    if r.status_code == 201:
        tok = r.json()["access_token"]
    else:
        tok = client.post("/api/auth/login", json={"username": username, "password": "secret123"}).json()["access_token"]
    return {"Authorization": f"Bearer {tok}"}


def test_boards_and_two_level_categories(client: TestClient):
    r = client.get("/api/groups")
    assert r.status_code == 200
    body = r.json()
    assert body["version"] >= 1
    keys = [g["key"] for g in body["groups"]]
    assert keys == ["food", "play", "source", "life"]

    source = next(g for g in body["groups"] if g["key"] == "source")
    assert source["default_visibility"] == "private"
    assert source["favorite_labels"] == ["关注货源", "实地验过"]
    assert source["price_label"] == "参考单价"
    assert len(source["categories"]) >= 4

    # ETag -> 304 Not Modified
    etag = r.headers.get("etag")
    assert etag
    r304 = client.get("/api/groups", headers={"If-None-Match": etag})
    assert r304.status_code == 304

    # Legacy /api/categories still returns a flat list, now annotated with board fields
    cats = client.get("/api/categories").json()
    assert isinstance(cats, list) and len(cats) >= 20
    assert all("group" in c and "color" in c and "default_visibility" in c for c in cats)


def test_privacy_model_across_all_endpoints(client: TestClient):
    owner_h = _register(client, "teaowner", "茶农老张")
    other_h = _register(client, "teabuyer", "茶友小李")

    groups = {g["key"]: g for g in client.get("/api/groups").json()["groups"]}
    source_cat = groups["source"]["categories"][0]["id"]
    play_cat = groups["play"]["categories"][0]["id"]

    # Source board defaults to private even if visibility is omitted
    r = client.post(
        "/api/shops",
        headers=owner_h,
        json={
            "name": "老班章秘密古茶园",
            "category_id": source_cat,
            "address": "云南省昆明市官渡区秘密村88号",
            "city": "云南省昆明市",
            "district": "官渡区",
            "lat": 25.028106,
            "lng": 102.733710,
            "baidu_uid": "secret-tea-uid-1",
            "phone": "13911112222",
            "business_hours": "08:00-18:00",
            "meta": {
                "products": "古树生普",
                "stage": "产地",
                "trade": "可寄样、可批发",
                "season": "3-5月",
                "contact_name": "张老板",
                "contact_phone": "13911112222",
                "contact_wechat": "secret_tea_wx",
            },
        },
    )
    assert r.status_code == 201, r.text
    created = r.json()["shop"]
    sid = created["id"]
    assert created["visibility"] == "private"
    assert created["is_fuzzed"] is False  # owner sees full info
    assert created["lat"] == pytest.approx(25.028106)
    assert created["meta"]["contact_wechat"] == "secret_tea_wx"

    # Second private place in the SAME city to verify city-level merging on the map
    r2 = client.post(
        "/api/shops",
        headers=owner_h,
        json={
            "name": "野生松茸批发档口",
            "category_id": source_cat,
            "address": "官渡区木水花2排9号",
            "city": "昆明市",
            "district": "官渡区",
            "lat": 25.015,
            "lng": 102.742,
            "meta": {"products": "野生松茸", "stage": "批发档口", "contact_wechat": "secret_mush"},
        },
    )
    assert r2.status_code == 201
    sid2 = r2.json()["shop"]["id"]

    # Public place in the same city (for contrast)
    rp = client.post(
        "/api/shops",
        headers=owner_h,
        json={
            "name": "翠湖公园观鸥点",
            "category_id": play_cat,
            "address": "五华区翠湖南路67号",
            "city": "昆明市",
            "district": "五华区",
            "lat": 25.049,
            "lng": 102.703,
            "meta": {"ticket": "免费", "best_time": "11-2月"},
        },
    )
    assert rp.status_code == 201
    pub_id = rp.json()["shop"]["id"]
    assert rp.json()["shop"]["visibility"] == "public"

    # 1) Detail endpoint: owner sees full, other user gets strictly fuzzed view
    d_owner = client.get(f"/api/shops/{sid}", headers=owner_h).json()
    assert d_owner["is_fuzzed"] is False and d_owner["phone"] == "13911112222" and d_owner["baidu_uid"] == "secret-tea-uid-1"

    d_other = client.get(f"/api/shops/{sid}", headers=other_h).json()
    assert d_other["visibility"] == "private"
    assert d_other["is_fuzzed"] is True
    assert d_other["city"] == "昆明市"
    assert d_other["address"] == "昆明市"
    assert d_other["district"] == ""
    assert d_other["lat"] is None and d_other["lng"] is None
    assert d_other["phone"] == "" and d_other["business_hours"] == "" and d_other["baidu_uid"] is None
    assert d_other["meta"]["products"] == "古树生普" and d_other["meta"]["stage"] == "产地"
    assert "contact_name" not in d_other["meta"]
    assert "contact_phone" not in d_other["meta"]
    assert "contact_wechat" not in d_other["meta"]

    # 2) Duplicate creation by another user must NOT leak exact coords/address
    dup = client.post("/api/shops", headers=other_h, json={"name": "试探", "category_id": source_cat, "baidu_uid": "secret-tea-uid-1"})
    assert dup.status_code == 200 and dup.json()["existing"] is True
    assert dup.json()["shop"]["is_fuzzed"] is True and dup.json()["shop"]["lat"] is None

    # 3) Anti-probing search: non-owner searching by street address or district MUST NOT match private place
    probe_addr = client.get("/api/shops", params={"q": "秘密村88号"}, headers=other_h).json()
    assert all(x["id"] != sid for x in probe_addr["items"])
    probe_dist = client.get("/api/shops", params={"district": "官渡区"}, headers=other_h).json()
    assert all(x["id"] != sid for x in probe_dist["items"])
    # Searching by name or city DOES return the fuzzed entry
    by_name = client.get("/api/shops", params={"q": "古茶园"}, headers=other_h).json()
    assert len(by_name["items"]) == 1 and by_name["items"][0]["is_fuzzed"] is True and by_name["items"][0]["lat"] is None
    # Owner CAN still find their own place by street address
    owner_addr = client.get("/api/shops", params={"q": "秘密村88号"}, headers=owner_h).json()
    assert any(x["id"] == sid for x in owner_addr["items"])

    # 4) Anti-triangulation: radius search excludes others' private places
    rad = client.get("/api/shops", params={"lat": 25.0281, "lng": 102.7337, "radius_km": 1.0}, headers=other_h).json()
    assert all(x["id"] not in (sid, sid2) for x in rad["items"])

    # 5) Map v2 at street zoom (>=13): other user sees public place with exact coords + ONE merged city-level 🔒 marker at official city center
    from app.privacy import BUILTIN_CITY_CENTERS

    km_lat, km_lng = BUILTIN_CITY_CENTERS["昆明市"]
    m_other = client.get(
        "/api/shops/map",
        params={"mode": "v2", "zoom": 14, "min_lat": 24.5, "max_lat": 25.5, "min_lng": 102.0, "max_lng": 103.5},
        headers=other_h,
    ).json()
    assert m_other["mode"] == "points"
    assert any(p["id"] == pub_id for p in m_other["items"])
    assert all(p["id"] not in (sid, sid2) for p in m_other["items"])
    assert len(m_other["private_cities"]) == 1
    pc = m_other["private_cities"][0]
    assert pc["kind"] == "private_city" and pc["city"] == "昆明市" and pc["count"] == 2
    assert pc["lat"] == pytest.approx(km_lat) and pc["lng"] == pytest.approx(km_lng)
    assert set(pc["products"]) == {"古树生普", "野生松茸"}
    # Ensure private marker coordinates are NOT derived from the two real points' midpoint
    avg_lat = (25.028106 + 25.015) / 2
    assert abs(pc["lat"] - avg_lat) > 0.01

    # Owner sees their own two private places at exact coordinates and NO private_cities bubble
    m_owner = client.get(
        "/api/shops/map",
        params={"mode": "v2", "zoom": 14, "group": "source", "min_lat": 24.5, "max_lat": 25.5, "min_lng": 102.0, "max_lng": 103.5},
        headers=owner_h,
    ).json()
    assert {p["id"] for p in m_owner["items"]} == {sid, sid2}
    assert m_owner["private_cities"] == []

    # 6) Map v2 zoomed out (<13): city bubbles only, no individual points
    m_city = client.get("/api/shops/map", params={"mode": "v2", "zoom": 8}, headers=other_h).json()
    assert m_city["mode"] == "cities"
    km_bubble = next(b for b in m_city["items"] if b["city"] == "昆明市")
    assert km_bubble["public_count"] >= 1 and km_bubble["private_count"] == 2

    # 7) Sync versions + category snapshot + ETag 304 (strictly per-viewer privacy)
    ver1 = client.get("/api/sync/versions").json()
    assert ver1["cats"].get(str(source_cat), 0) >= 2
    snap_other = client.get("/api/shops/snapshot", params={"category_id": source_cat}, headers=other_h)
    assert snap_other.status_code == 200
    snap_items = snap_other.json()["items"]
    assert len(snap_items) == 2 and all(i["is_fuzzed"] is True and i["lat"] is None for i in snap_items)
    assert client.get("/api/shops/snapshot", params={"category_id": source_cat}, headers={**other_h, "If-None-Match": snap_other.headers["etag"]}).status_code == 304

    # Owner's snapshot has full coordinates and different ETag
    snap_owner = client.get("/api/shops/snapshot", params={"category_id": source_cat}, headers=owner_h)
    assert snap_owner.headers["etag"] != snap_other.headers["etag"]
    assert all(i["is_fuzzed"] is False and i["lat"] is not None for i in snap_owner.json()["items"])

    # Updating visibility bumps sync version
    r_pub = client.put(f"/api/shops/{sid2}", headers=owner_h, json={"visibility": "public"})
    assert r_pub.status_code == 200 and r_pub.json()["visibility"] == "public"
    ver2 = client.get("/api/sync/versions").json()
    assert ver2["cats"][str(source_cat)] > ver1["cats"][str(source_cat)]

    # 8) Admin panel is 100% transparent for private places and shows storage stats
    client.post("/admin/login", data={"username": "admin", "password": "admin123456"}, follow_redirects=False)
    dash = client.get("/admin").text
    assert "磁盘剩余" in dash and "数据库（SQLite + WAL）" in dash
    adm_shops = client.get("/admin/shops").text
    assert "🔒 私密" in adm_shops and "秘密村88号" in adm_shops
    adm_edit = client.get(f"/admin/shops/{sid}").text
    assert "secret_tea_wx" in adm_edit and "13911112222" in adm_edit


def test_ai_board_specific_prompt():
    from app.ai.scoring import DEFAULT_RUBRIC, build_prompt
    from app.groups import GROUPS

    src = GROUPS["source"]
    p = build_prompt(
        DEFAULT_RUBRIC,
        category="农产原产地",
        dims=src["dims"],
        shop_name="老班章古茶园",
        review_text="实地去看过了，茶质很纯，每斤300，老板实在可以寄样。",
        price_per_person=300,
        group_name=src["name"],
        ai_hint=src["ai_hint"],
        price_label=src["price_label"],
    )
    assert "溯源 / 农产原产地" in p
    assert "货品品质、价格优势、货源稳定、沟通履约" in p
    assert "源头直发" in p
    assert "参考单价" in p


def test_legacy_sqlite_migration(tmp_path: Path):
    """Simulates upgrading a v1.1 SQLite DB (flat 12 categories, no group/visibility/meta columns)."""
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker

    from app.migrate import migrate
    from app.models import Base, Category
    from app.seed import _upgrade_legacy_categories

    db_file = tmp_path / "legacy.db"
    raw = sqlite3.connect(db_file)
    raw.executescript(
        """
        CREATE TABLE categories (
            id INTEGER PRIMARY KEY, name VARCHAR(30) UNIQUE, emoji VARCHAR(8), sort INTEGER, dims JSON, created_at DATETIME
        );
        CREATE TABLE shops (
            id INTEGER PRIMARY KEY, name VARCHAR(80), category_id INTEGER, address VARCHAR(200),
            city VARCHAR(40), district VARCHAR(40), lat FLOAT, lng FLOAT, baidu_uid VARCHAR(64),
            phone VARCHAR(40), business_hours VARCHAR(80), ai_score FLOAT, ai_dims JSON,
            profile_tags JSON, review_count INTEGER, favorite_count INTEGER, status VARCHAR(16),
            merged_into_id INTEGER, created_by INTEGER, created_at DATETIME, updated_at DATETIME
        );
        INSERT INTO categories (id, name, emoji, sort, dims) VALUES (1, '美食', '🍜', 0, '["口味","环境","服务","性价比"]');
        INSERT INTO categories (id, name, emoji, sort, dims) VALUES (2, '景点/户外', '⛰️', 1, '["环境","服务","性价比"]');
        INSERT INTO shops (id, name, category_id, address, city, district, lat, lng, status)
            VALUES (1, '老店', 1, '老街1号', '昆明市', '五华区', 25.04, 102.71, 'active');
        """
    )
    raw.commit()
    raw.close()

    eng = create_engine(f"sqlite:///{db_file}")
    Base.metadata.create_all(eng)
    migrate(eng)

    Session = sessionmaker(bind=eng)
    with Session() as db:
        _upgrade_legacy_categories(db)
        db.commit()
        cats = {c.name: c for c in db.query(Category).all()}
        assert cats["美食"].id == 1 and cats["美食"].group == "food"
        assert cats["景点/户外"].id == 2 and cats["景点/户外"].group == "play"
        # Source board categories were added automatically
        assert any(c.group == "source" for c in cats.values())
    eng.dispose()


def test_board_filtered_reviews_favorites_and_free_price(client: TestClient):
    owner_h = _register(client, "playtester", "露营达人")
    other_h = _register(client, "otherviewer", "旁观朋友")
    groups = {g["key"]: g for g in client.get("/api/groups").json()["groups"]}
    play_cat = groups["play"]["categories"][0]["id"]
    source_cat = groups["source"]["categories"][0]["id"]

    play_shop = client.post(
        "/api/shops",
        headers=owner_h,
        json={"name": "免费露营草坪", "category_id": play_cat, "city": "昆明市", "lat": 25.05, "lng": 102.72},
    ).json()["shop"]
    src_shop = client.post(
        "/api/shops",
        headers=owner_h,
        json={"name": "私密果园直发", "category_id": source_cat, "city": "大理白族自治州", "lat": 25.60, "lng": 100.27},
    ).json()["shop"]

    # Free attraction: price_per_person = 0 must be accepted
    rv_play = client.post(
        f"/api/shops/{play_shop['id']}/reviews",
        headers=owner_h,
        json={"content": "风景超好且完全免费", "price_per_person": 0},
    )
    assert rv_play.status_code == 201, rv_play.text
    assert rv_play.json()["price_per_person"] == 0
    assert rv_play.json()["shop"]["group"] == "play"
    assert rv_play.json()["shop"]["price_label"] == "门票 / 花费"

    rv_src = client.post(
        f"/api/shops/{src_shop['id']}/reviews",
        headers=owner_h,
        json={"content": "果子甜度高，发货快", "price_per_person": 18},
    )
    assert rv_src.status_code == 201

    # Board-filtered latest reviews + viewer-aware privacy flag on shop
    play_latest = client.get("/api/reviews/latest?group=play", headers=other_h).json()
    assert any(r["shop"]["id"] == play_shop["id"] for r in play_latest)
    assert all(r["shop"]["group"] == "play" for r in play_latest)

    src_latest = client.get("/api/reviews/latest?group=source", headers=other_h).json()
    hit = next(r for r in src_latest if r["shop"]["id"] == src_shop["id"])
    assert hit["shop"]["visibility"] == "private"
    assert hit["shop"]["is_fuzzed"] is True
    assert hit["shop"]["price_label"] == "参考单价"

    # Board-filtered favorites
    client.put(f"/api/me/favorites/{play_shop['id']}", headers=owner_h, json={"kind": "want"})
    client.put(f"/api/me/favorites/{src_shop['id']}", headers=owner_h, json={"kind": "want"})
    fav_src = client.get("/api/me/favorites?kind=want&group=source", headers=owner_h).json()["items"]
    assert [s["id"] for s in fav_src] == [src_shop["id"]]

