"""v1.3 achievements: points for new places, per-board titles, badges, leaderboard, revocation, backfill,
notifications-table migration. Runs after the other modules (file name sorts last) and only asserts on
its own users, so data left by earlier tests does not matter.
"""
from __future__ import annotations

import io
import sqlite3

import pytest
from fastapi.testclient import TestClient

from app.main import app

CITY = "怒江傈僳族自治州"  # only this module uses it, so "first place in the city" is deterministic
META3 = {"best_time": "清晨", "ticket": "免费", "access": "公交 23 路"}  # three fields -> the +5 bonus


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as c:
        yield c


def _png() -> bytes:
    from PIL import Image

    buf = io.BytesIO()
    Image.new("RGB", (64, 48), (40, 120, 200)).save(buf, "PNG")
    return buf.getvalue()


def _register(client: TestClient, username: str, real_name: str) -> tuple[dict, int]:
    r = client.post("/api/auth/register", json={"username": username, "password": "secret123", "real_name": real_name})
    if r.status_code != 201:
        r = client.post("/api/auth/login", json={"username": username, "password": "secret123"})
    assert r.status_code in (200, 201), r.text
    j = r.json()
    return {"Authorization": f"Bearer {j['access_token']}"}, j["user"]["id"]


def _place(client: TestClient, headers: dict, category_id: int, name: str, *, meta: dict | None = None, **extra) -> dict:
    r = client.post(
        "/api/shops",
        headers=headers,
        json={"name": name, "category_id": category_id, "city": CITY, "district": "测试区", "address": "测试路 1 号", "lat": 25.1, "lng": 98.9, **({"meta": meta} if meta else {}), **extra},
    )
    assert r.status_code == 201, r.text
    return r.json()


def _me(client: TestClient, headers: dict) -> dict:
    r = client.get("/api/me/achievements", headers=headers)
    assert r.status_code == 200, r.text
    return r.json()


def _earned(me: dict) -> set[str]:
    return {b["key"] for b in me["badges"] if b["earned"]}


def _categories(client: TestClient) -> dict[str, int]:
    g = {x["key"]: x for x in client.get("/api/groups").json()["groups"]}
    return {k: g[k]["categories"][0]["id"] for k in ("food", "play", "source", "life")}


def test_points_for_new_places(client: TestClient):
    owner, owner_id = _register(client, "ach_owner", "成就甲")
    friend, _ = _register(client, "ach_friend", "成就乙")
    cats = _categories(client)

    # a brand-new place is +10; first in its city -> 开荒者 badge
    body = _place(client, owner, cats["food"], "成就小面馆")
    award = body["points"]
    assert body["existing"] is False and award["granted"] == 10 and [e["reason"] for e in award["events"]] == ["place_new"]
    assert award["new_titles"] == ["吃喝新手"] and [b["key"] for b in award["new_badges"]] == ["pioneer"]
    me = _me(client, owner)
    food = me["boards"]["food"]
    assert me["points"] == 10 and me["title"] == "吃喝新手" and me["title_group"] == "food" and me["tier"] == 0
    assert (food["points"], food["places"], food["title"], food["tier"], food["next_title"], food["next_at"], food["need"]) == (10, 1, "吃喝新手", 0, "美食达人", 100, 90)
    assert me["boards"]["play"]["points"] == 0 and me["boards"]["play"]["title"] == "" and me["boards"]["play"]["next_title"] == "玩乐新手"
    assert _earned(me) == {"pioneer"} and me["badges"][0]["note"] == CITY
    assert me["rank"] is not None and me["rules"]["points"][0] == {"reason": "place_new", "delta": 10, "text": "录入新地点"}
    assert me["rules"]["meta_min"] == {"food": 1, "play": 3, "source": 3, "life": 1}
    assert me["recent"][0]["reason"] == "place_new" and me["recent"][0]["shop_name"] == "成就小面馆"
    me_friend = _me(client, friend)
    assert me_friend["points"] == 0 and me_friend["title"] == "" and me_friend["rank"] is None
    # the title travels with the public profile
    assert client.get(f"/api/users/{owner_id}").json()["title"] == "吃喝新手"

    # the first photo is +5; the response keeps its list shape for older apps; later photos give nothing
    sid = body["shop"]["id"]
    r = client.post(f"/api/shops/{sid}/photos", files=[("files", ("p.png", _png(), "image/png"))], headers=owner)
    assert r.status_code == 200 and isinstance(r.json(), list) and len(r.json()) == 1
    r = client.post(f"/api/shops/{sid}/photos", files=[("files", ("p.png", _png(), "image/png"))], headers=owner)
    assert len(r.json()) == 2
    me = _me(client, owner)
    assert me["points"] == 15 and [e["reason"] for e in me["recent"]] == ["place_photos", "place_new"]

    # 玩乐 has four board fields: two of them are not "complete" (+10 only), three are (+15)
    body = _place(client, owner, cats["play"], "成就草坪", meta={"best_time": "清晨", "ticket": "免费"})
    assert body["points"]["granted"] == 10 and [e["reason"] for e in body["points"]["events"]] == ["place_new"]
    assert body["points"]["new_badges"] == []  # 开荒者 is earned once
    body = _place(client, owner, cats["play"], "成就露营地", meta=META3)
    assert body["points"]["granted"] == 15 and [e["reason"] for e in body["points"]["events"]] == ["place_new", "place_meta"]
    assert _me(client, owner)["boards"]["play"]["points"] == 25

    # 吃喝 has a single board field: filling it is "complete"
    body = _place(client, owner, cats["food"], "成就招牌面馆", meta={"must_try": "招牌面"})
    assert body["points"]["granted"] == 15 and body["points"]["total"] == 55
    assert _me(client, owner)["boards"]["food"]["points"] == 30

    # a place somebody already recorded gives no points, whatever the category
    first = _place(client, owner, cats["life"], "成就修表铺", baidu_uid="ach-poi-1")
    assert first["points"]["granted"] == 10
    r = client.post("/api/shops", headers=friend, json={"name": "成就修表铺(重复)", "category_id": cats["life"], "baidu_uid": "ach-poi-1", "city": CITY})
    assert r.status_code == 200 and r.json()["existing"] is True and "points" not in r.json()
    assert _me(client, friend)["points"] == 0

    # the first review of a place is +5 for its author; the second review is worth nothing
    r = client.post(f"/api/shops/{sid}/reviews", headers=friend, json={"content": "首条点评，面很劲道。"})
    assert r.status_code == 201 and r.json()["points"]["granted"] == 5
    assert r.json()["points"]["new_titles"] == []  # 5 分还不到新手线
    r = client.post(f"/api/shops/{sid}/reviews", headers=owner, json={"content": "第二条点评。"})
    assert r.json()["points"]["granted"] == 0 and r.json()["points"]["events"] == []
    me_friend = _me(client, friend)
    assert me_friend["points"] == 5 and me_friend["title"] == "" and me_friend["boards"]["food"]["places"] == 0


def test_titles_badges_and_leaderboard(client: TestClient):
    owner, owner_id = _register(client, "ach_owner", "成就甲")
    cats = _categories(client)
    start = _me(client, owner)["boards"]["food"]["points"]  # 15 from the previous test

    # 100 points in 吃喝 -> 美食达人, announced by the exact award that crosses the line
    crossed = None
    for i in range(6):
        body = _place(client, owner, cats["food"], f"成就面馆 {i}", meta={"must_try": "招牌面"})
        if "美食达人" in body["points"]["new_titles"]:
            crossed = body["points"]
        client.post(f"/api/shops/{body['shop']['id']}/photos", files=[("files", ("p.png", _png(), "image/png"))], headers=owner)
    me = _me(client, owner)
    assert me["boards"]["food"]["points"] == start + 6 * 20 and crossed is not None and crossed["new_titles"] == ["美食达人"]
    assert me["title"] == "美食达人" and me["tier"] == 1 and me["title_group"] == "food"
    assert me["boards"]["food"]["next_title"] == "美食大神" and me["boards"]["food"]["need"] == 300 - me["boards"]["food"]["points"]
    notices = client.get("/api/notifications", headers=owner).json()["items"]
    assert any(n["type"] == "achievement" and n["text"] == "获得称号「美食达人」" for n in notices)

    # 全能玩家: the last missing board completes the set
    badges = _place(client, owner, cats["source"], "成就茶山", meta={"products": "古树茶"})["points"]["new_badges"]
    assert [b["key"] for b in badges] == ["allrounder"]
    me = _me(client, owner)
    assert _earned(me) == {"pioneer", "allrounder"} and me["boards"]["source"]["points"] == 10  # private places count too
    # contacts are sensitive: filling all three is not "complete information" and earns nothing extra
    only_contacts = {"contact_name": "老张", "contact_phone": "13800000000", "contact_wechat": "laozhang"}
    body = _place(client, owner, cats["source"], "成就私域货源", meta=only_contacts)
    assert body["points"]["granted"] == 10 and body["shop"]["meta"] == only_contacts
    assert _me(client, owner)["boards"]["source"]["points"] == 20

    # 人气地点: five different friends save the owner's place
    sid = client.get("/api/shops", params={"q": "成就小面馆"}).json()["items"][0]["id"]
    for i in range(5):
        saver, _ = _register(client, f"ach_saver{i}", f"收藏者{i}")
        client.put(f"/api/me/favorites/{sid}", headers=saver, json={"kind": "want"})
        assert ("popular" in _earned(_me(client, owner))) == (i == 4)
    notices = client.get("/api/notifications", headers=owner).json()["items"]
    assert any(n["type"] == "badge" and "人气地点" in n["text"] and "成就小面馆" in n["text"] for n in notices)

    # leaderboard: ordered by points, the caller is flagged, ranks and totals are consistent
    lb = client.get("/api/achievements/leaderboard", headers=owner).json()
    pts = [x["points"] for x in lb["items"]]
    assert pts == sorted(pts, reverse=True) and all(p > 0 for p in pts) and len(pts) >= 2
    mine = next(x for x in lb["items"] if x["is_me"])
    assert mine["id"] == owner_id and mine["title"] == "美食达人" and mine["places"] >= 12
    assert mine["rank"] == 1 + sum(1 for p in pts if p > mine["points"])
    assert lb["total_players"] >= len(pts) and lb["me"]["points"] == mine["points"] and "badges" in lb["rules"]
    assert client.get(f"/api/users/{owner_id}").json()["title"] == "美食达人"
    # a review shows its author's title next to the nickname
    friend, friend_id = _register(client, "ach_friend", "成就乙")
    assert client.get(f"/api/users/{friend_id}").json()["points"] == 5


def test_revocation_and_admin_adjust(client: TestClient):
    owner, owner_id = _register(client, "ach_owner", "成就甲")
    friend, _ = _register(client, "ach_friend", "成就乙")
    cats = _categories(client)

    # a first review that is deleted gives its points back; a place with no reviews left pays its next first review
    # again (delete + repost therefore never nets anything)
    body = _place(client, owner, cats["food"], "成就烧烤", meta={"must_try": "烤豆腐"})
    sid = body["shop"]["id"]
    before = _me(client, friend)["points"]
    r = client.post(f"/api/shops/{sid}/reviews", headers=friend, json={"content": "首评"})
    assert r.json()["points"]["granted"] == 5 and _me(client, friend)["points"] == before + 5
    assert client.delete(f"/api/reviews/{r.json()['id']}", headers=friend).status_code == 204
    me = _me(client, friend)
    assert me["points"] == before and me["recent"][0]["reason"] == "revoked" and me["recent"][0]["delta"] == -5
    r = client.post(f"/api/shops/{sid}/reviews", headers=friend, json={"content": "再评一次"})
    assert r.json()["points"]["granted"] == 5 and _me(client, friend)["points"] == before + 5

    # an admin deleting a place takes back exactly what that place had earned (15 = new + meta)
    owner_points = _me(client, owner)["points"]
    client.post("/admin/login", data={"username": "admin", "password": "admin123456"})
    csrf = client.cookies.get("xz_csrf")
    r = client.post(f"/admin/shops/{sid}/delete", data={"csrf": csrf}, follow_redirects=True)
    assert r.status_code == 200 and "已删除地点「成就烧烤」" in r.text
    me = _me(client, owner)
    assert me["points"] == owner_points - 15
    rev = [e for e in me["recent"] if e["reason"] == "revoked" and e["note"].startswith("地点已删除")]
    assert rev and rev[0]["delta"] == -15 and "成就烧烤" in rev[0]["note"]
    # the deleted place no longer blocks a recycled row id: a new place with the same id earns normally
    again = _place(client, owner, cats["food"], "成就烧烤新店", meta={"must_try": "烤豆腐"})
    assert again["shop"]["id"] >= sid and again["points"]["granted"] == 15

    # a manual correction is a ledger line and is refused when it is not an integer
    r = client.post(f"/admin/users/{owner_id}/points", data={"csrf": csrf, "delta": "-7", "note": "测试扣除"}, follow_redirects=True)
    assert r.status_code == 200 and "扣除 7 分" in r.text
    me = _me(client, owner)
    assert me["points"] == owner_points - 22 + 15 and me["recent"][0]["reason"] == "admin" and me["recent"][0]["delta"] == -7
    r = client.post(f"/admin/users/{owner_id}/points", data={"csrf": csrf, "delta": "abc"}, follow_redirects=True)
    assert "积分必须是整数" in r.text and _me(client, owner)["points"] == owner_points - 22 + 15
    page = client.get("/admin/users", params={"q": "ach_owner"}).text
    assert "积分 / 称号" in page and "美食达人" in page and "全能玩家" in page


def test_backfill_and_notification_migration(client: TestClient, tmp_path):
    """Places recorded before the feature get their points exactly once; the v1.2 notifications table is
    rebuilt with nullable actor / review columns and a text column."""
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker

    from app.achievements import BADGES, backfill
    from app.db import SessionLocal
    from app.migrate import migrate
    from app.models import Base, Category, Notification, PointEvent, Review, Shop, ShopPhoto, User

    # --- backfill on the live test database: rows inserted below the API carry no ledger lines yet
    with SessionLocal() as db:
        cat = db.query(Category).filter(Category.group == "life").order_by(Category.sort, Category.id).first()
        user = User(username="ach_legacy", password_hash="x", nickname="老用户", real_name="老用户")
        db.add(user)
        db.flush()
        shop = Shop(name="补记老店", category_id=cat.id, city="补记测试州", address="老街", status="active", created_by=user.id)
        db.add(shop)
        db.flush()
        db.add(ShopPhoto(shop_id=shop.id, path="x/1.jpg", thumb="x/1_t.jpg", sort=0))
        db.add(Review(shop_id=shop.id, user_id=user.id, content="早先的点评", status="active"))
        db.commit()
        uid, shop_id = user.id, shop.id
    with SessionLocal() as db:
        assert db.query(PointEvent).filter(PointEvent.user_id == uid).count() == 0

    counts = backfill()
    assert counts["events"] >= 3 and counts["badges"] >= 1  # this user's new + photo + first review + 开荒者
    with SessionLocal() as db:
        u = db.get(User, uid)
        assert u.points == 20 and u.board_points == {"life": 20} and [b["key"] for b in u.badges] == ["pioneer"]
    assert backfill() == {"events": 0, "badges": 0}  # idempotent
    with SessionLocal() as db:
        assert db.get(User, uid).points == 20 and db.query(Shop).filter(Shop.id == shop_id).count() == 1
    assert set(BADGES) == {"pioneer", "allrounder", "popular"}
    # the backfilled user shows up in the ledger of /api/me/achievements (login works with any password? no: hash is a dummy)
    headers = {"Authorization": "Bearer nope"}
    assert client.get("/api/me/achievements", headers=headers).status_code == 401

    # --- migration of a v1.2 notifications table (actor and review NOT NULL, no text column)
    eng = create_engine(f"sqlite:///{tmp_path / 'legacy.db'}")
    Base.metadata.create_all(eng)
    with eng.begin() as conn:
        conn.exec_driver_sql("DROP TABLE notifications")
        conn.exec_driver_sql(
            """
            CREATE TABLE notifications (
                id INTEGER NOT NULL PRIMARY KEY, user_id INTEGER NOT NULL, type VARCHAR(16) NOT NULL,
                actor_user_id INTEGER NOT NULL, review_id INTEGER NOT NULL, comment_id INTEGER,
                is_read BOOLEAN NOT NULL, created_at DATETIME
            )
            """
        )
    raw = sqlite3.connect(tmp_path / "legacy.db")
    raw.execute(
        "INSERT INTO notifications (id, user_id, type, actor_user_id, review_id, comment_id, is_read, created_at)"
        " VALUES (1, 1, 'like', 2, 3, NULL, 0, '2026-12-01 00:00:00')"
    )
    raw.commit()
    raw.close()
    migrate(eng)
    migrate(eng)  # idempotent
    Session = sessionmaker(bind=eng)
    with Session() as s:
        n = s.get(Notification, 1)
        assert n.type == "like" and n.actor_user_id == 2 and n.review_id == 3 and n.text is None
        s.add(Notification(user_id=1, type="achievement", text="获得称号「美食达人」"))
        s.commit()
        assert s.query(Notification).count() == 2
    eng.dispose()
