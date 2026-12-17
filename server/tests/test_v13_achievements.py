"""v1.3+ achievements (rules revised 2026-12-17, DESIGN.md §11.1): points for new places and for the
engagement a place gets, per-board titles, badges, leaderboard, exact revocation, admin corrections and the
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
META3 = {"best_time": "清晨", "ticket": "免费", "access": "公交 23 路"}  # 玩乐: three fields -> complete
ONLY_CONTACTS = {"contact_name": "老张", "contact_phone": "13800000000", "contact_wechat": "laozhang"}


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
    assert r.status_code in (200, 201), r.text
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


def _review(client: TestClient, headers: dict, shop_id: int, content: str = "不错") -> dict:
    r = client.post(f"/api/shops/{shop_id}/reviews", headers=headers, json={"content": content})
    assert r.status_code == 201, r.text
    return r.json()


def test_points_for_new_places_and_comments(client: TestClient):
    owner, owner_id = _register(client, "ach_owner", "成就甲")
    friend, friend_id = _register(client, "ach_friend", "成就乙")
    third, _ = _register(client, "ach_third", "成就丙")
    cats = _categories(client)

    # a new place whose board info is not filled in (吃喝 has one field) is +5; first in its city -> 开荒者
    body = _place(client, owner, cats["food"], "成就小面馆")
    award = body["points"]
    assert body["existing"] is False and award["granted"] == 5 and [e["reason"] for e in award["events"]] == ["place_new"]
    assert "不齐全" in award["events"][0]["note"]
    assert award["new_titles"] == [] and [b["key"] for b in award["new_badges"]] == ["pioneer"]
    me = _me(client, owner)
    food = me["boards"]["food"]
    assert me["points"] == 5 and me["title"] == "" and me["title_group"] == "" and me["tier"] == -1
    assert (food["points"], food["places"], food["title"], food["tier"], food["next_title"], food["next_at"], food["need"]) == (5, 1, "", -1, "吃喝新手", 10, 5)
    assert me["boards"]["play"]["points"] == 0 and me["boards"]["play"]["next_title"] == "玩乐新手"
    assert _earned(me) == {"pioneer"} and me["badges"][0]["note"] == CITY
    assert me["rank"] is not None  # anybody with points is on the board
    assert me["rules"]["points"][0] == {"reason": "place_new", "delta": 10, "text": "贡献新地点（资料齐全）"}
    assert me["rules"]["points"][1] == {"reason": "place_new_partial", "delta": 5, "text": "贡献新地点（资料不齐全）"}
    assert me["rules"]["complete_needs"] == ["name", "city", "address_or_coords", "board_info"]
    assert me["rules"]["meta_min"] == {"food": 1, "play": 3, "source": 3, "life": 1}
    assert me["recent"][0]["reason"] == "place_new" and me["recent"][0]["shop_name"] == "成就小面馆"
    assert _me(client, friend)["points"] == 0 and _me(client, friend)["rank"] is None
    assert client.get(f"/api/users/{owner_id}").json()["title"] == ""  # 5 分还不到新手线

    # photos are part of a good place, not of the points
    sid = body["shop"]["id"]
    r = client.post(f"/api/shops/{sid}/photos", files=[("files", ("p.png", _png(), "image/png"))], headers=owner)
    assert r.status_code == 200 and isinstance(r.json(), list) and len(r.json()) == 1
    assert _me(client, owner)["points"] == 5

    # complete board info: +10, which crosses the 新手 line
    body = _place(client, owner, cats["food"], "成就招牌面馆", meta={"must_try": "招牌面"})
    assert body["points"]["granted"] == 10 and body["points"]["new_titles"] == ["吃喝新手"]
    assert body["points"]["new_badges"] == []  # 开荒者 is earned once
    me = _me(client, owner)
    assert me["points"] == 15 and me["title"] == "吃喝新手" and me["title_group"] == "food" and me["tier"] == 0
    assert client.get(f"/api/users/{owner_id}").json()["title"] == "吃喝新手"

    # 玩乐 has four board fields: three of them make it complete
    assert _place(client, owner, cats["play"], "成就草坪", meta={"best_time": "清晨", "ticket": "免费"})["points"]["granted"] == 5
    assert _place(client, owner, cats["play"], "成就露营地", meta=META3)["points"]["granted"] == 10
    # contacts are sensitive: filling all three is not "complete information"
    body = _place(client, owner, cats["source"], "成就私域货源", meta=ONLY_CONTACTS)
    assert body["points"]["granted"] == 5 and body["shop"]["meta"] == ONLY_CONTACTS

    # a place somebody already recorded gives no points, whatever the category
    first = _place(client, owner, cats["life"], "成就修表铺", baidu_uid="ach-poi-1")
    assert first["points"]["granted"] == 5
    r = client.post("/api/shops", headers=friend, json={"name": "成就修表铺(重复)", "category_id": cats["life"], "baidu_uid": "ach-poi-1", "city": CITY})
    assert r.status_code == 200 and r.json()["existing"] is True and "points" not in r.json()
    assert _me(client, friend)["points"] == 0
    me = _me(client, owner)
    assert {g: me["boards"][g]["points"] for g in me["boards"]} == {"food": 15, "play": 15, "source": 5, "life": 5}
    assert _earned(me) == {"pioneer", "allrounder"}  # the 修表铺 completed the set of boards

    # commenting on someone else's place: +1 to the commenter (once per place), +5 to its creator for every
    # new commenter; a second review by the same person and a review of one's own place are worth nothing
    r = _review(client, friend, sid, "首条点评，面很劲道。")
    assert r["points"]["granted"] == 1 and r["points"]["events"][0]["reason"] == "comment_other"
    assert r["points"]["new_titles"] == []
    assert _me(client, owner)["points"] == 45 and _me(client, friend)["points"] == 1
    assert _review(client, friend, sid, "再点评一次")["points"]["granted"] == 0
    assert _review(client, owner, sid, "自卖自夸")["points"]["granted"] == 0
    assert _me(client, owner)["points"] == 45 and _me(client, friend)["points"] == 1
    # a comment under a review counts the same way
    rid = client.get(f"/api/shops/{sid}/reviews", headers=third).json()["items"][-1]["id"]
    r = client.post(f"/api/reviews/{rid}/comments", headers=third, json={"content": "下次一起去"})
    assert r.status_code == 201 and r.json()["points"]["granted"] == 1
    assert _me(client, owner)["points"] == 50 and _me(client, third)["points"] == 1
    assert client.get(f"/api/users/{friend_id}").json()["points"] == 1
    owner_me = _me(client, owner)
    assert [e["reason"] for e in owner_me["recent"][:3]] == ["place_commented", "place_commented", "place_new"]
    assert "ach_third" in owner_me["recent"][0]["note"]  # the nickname is what friends see


def test_favorites_shares_titles_and_leaderboard(client: TestClient):
    owner, owner_id = _register(client, "ach_owner", "成就甲")
    friend, _ = _register(client, "ach_friend", "成就乙")
    cats = _categories(client)
    start = _me(client, owner)["points"]

    # wanted / visited: +2 each for the creator; switching kind and unfavouriting are settled back
    sid = client.get("/api/shops", params={"q": "成就小面馆"}).json()["items"][0]["id"]
    assert client.put(f"/api/me/favorites/{sid}", headers=friend, json={"kind": "want"}).status_code == 200
    assert _me(client, owner)["points"] == start + 2
    assert _me(client, friend)["points"] == 1  # the friend only ever earned the comment point
    client.put(f"/api/me/favorites/{sid}", headers=friend, json={"kind": "been"})
    assert _me(client, owner)["points"] == start + 2  # 想去 taken back, 去过 granted
    client.put(f"/api/me/favorites/{sid}", headers=friend, json={"kind": "none"})
    assert _me(client, owner)["points"] == start
    # a share is +2 for the creator, once per person and place; sharing one's own place is nothing
    assert client.post(f"/api/shops/{sid}/share", headers=friend).status_code == 200
    assert _me(client, owner)["points"] == start + 2
    assert client.post(f"/api/shops/{sid}/share", headers=friend).status_code == 200
    assert client.post(f"/api/shops/{sid}/share", headers=owner).status_code == 200
    assert _me(client, owner)["points"] == start + 2
    assert [e["reason"] for e in _me(client, owner)["recent"][:2]] == ["place_shared", "place_favorited"]

    # 100 points in 吃喝 -> 美食达人, announced by the exact award that crosses the line
    food = _me(client, owner)["boards"]["food"]["points"]
    crossed = None
    for i in range(12):
        body = _place(client, owner, cats["food"], f"成就面馆 {i}", meta={"must_try": "招牌面"})
        if "美食达人" in body["points"]["new_titles"]:
            crossed = body["points"]
    me = _me(client, owner)
    assert me["boards"]["food"]["points"] >= 100 and crossed is not None and crossed["new_titles"] == ["美食达人"]
    assert me["title"] == "美食达人" and me["tier"] == 1 and me["title_group"] == "food"
    assert me["boards"]["food"]["next_title"] == "美食大神" and me["boards"]["food"]["need"] == 300 - me["boards"]["food"]["points"]
    notices = client.get("/api/notifications", headers=owner).json()["items"]
    assert any(n["type"] == "achievement" and n["text"] == "获得称号「美食达人」" for n in notices)
    assert food >= 15

    # 人气地点: five different friends save the owner's place (each save is also +2)
    before = _me(client, owner)["points"]
    for i in range(5):
        saver, _ = _register(client, f"ach_saver{i}", f"收藏者{i}")
        client.put(f"/api/me/favorites/{sid}", headers=saver, json={"kind": "want"})
        assert ("popular" in _earned(_me(client, owner))) == (i == 4)
    assert _me(client, owner)["points"] == before + 10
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


def test_revocation_and_admin_actions(client: TestClient):
    owner, owner_id = _register(client, "ach_owner", "成就甲")
    friend, _ = _register(client, "ach_friend", "成就乙")
    cats = _categories(client)

    body = _place(client, owner, cats["food"], "成就烧烤", meta={"must_try": "烤豆腐"})  # complete -> +10
    sid = body["shop"]["id"]
    f0, o0 = _me(client, friend)["points"], _me(client, owner)["points"]
    r = _review(client, friend, sid, "首评")
    assert r["points"]["granted"] == 1 and _me(client, owner)["points"] == o0 + 5 and _me(client, friend)["points"] == f0 + 1
    # deleting the review gives both sides their points back; posting again earns them again (net zero)
    assert client.delete(f"/api/reviews/{r['id']}", headers=friend).status_code == 204
    me = _me(client, friend)
    assert me["points"] == f0 and me["recent"][0]["delta"] == -1 and me["recent"][0]["text"] == "积分扣回" and me["recent"][0]["reason"] == "comment_other"
    me = _me(client, owner)
    assert me["points"] == o0 and me["recent"][0]["delta"] == -5 and "已扣回" in me["recent"][0]["note"]
    r = _review(client, friend, sid, "再评一次")
    assert r["points"]["granted"] == 1 and _me(client, owner)["points"] == o0 + 5
    client.put(f"/api/me/favorites/{sid}", headers=friend, json={"kind": "want"})
    assert _me(client, owner)["points"] == o0 + 7

    # an admin deleting a place takes back exactly what that place had earned for everybody
    client.post("/admin/login", data={"username": "admin", "password": "admin123456"})
    csrf = client.cookies.get("xz_csrf")
    owner_points, friend_points = _me(client, owner)["points"], _me(client, friend)["points"]
    r = client.post(f"/admin/shops/{sid}/delete", data={"csrf": csrf}, follow_redirects=True)
    assert r.status_code == 200 and "已删除地点「成就烧烤」" in r.text
    me = _me(client, owner)
    assert me["points"] == owner_points - 17  # place 10 + comment 5 + favourite 2
    rev = [e for e in me["recent"] if e["reason"] == "revoked" and e["note"].startswith("地点已删除")]
    assert rev and rev[0]["delta"] == -17 and "成就烧烤" in rev[0]["note"]
    assert _me(client, friend)["points"] == friend_points - 1
    # the deleted place no longer blocks a recycled row id: a new place with the same id earns normally
    again = _place(client, owner, cats["food"], "成就烧烤新店", meta={"must_try": "烤豆腐"})
    assert again["shop"]["id"] >= sid and again["points"]["granted"] == 10
    sid2 = again["shop"]["id"]

    # the admin judges the place inaccurate: only the creation points go back, the place stays and is never
    # awarded again
    before = _me(client, owner)["points"]
    r = client.post(f"/admin/shops/{sid2}/revoke-points", data={"csrf": csrf, "reason": "位置不准确"}, follow_redirects=True)
    assert r.status_code == 200 and "已撤销「成就烧烤新店」的加分（位置不准确）" in r.text
    assert _me(client, owner)["points"] == before - 10 and client.get(f"/api/shops/{sid2}").status_code == 200
    r = client.post(f"/admin/shops/{sid2}/revoke-points", data={"csrf": csrf}, follow_redirects=True)
    assert "本就没有建点加分" in r.text and _me(client, owner)["points"] == before - 10
    assert client.get(f"/admin/shops/{sid2}", headers=owner).status_code == 200
    shop_page = client.get(f"/admin/shops/{sid2}").text
    assert "已撤销加分" in shop_page

    # a manual correction is a ledger line and is refused when it is not an integer
    r = client.post(f"/admin/users/{owner_id}/points", data={"csrf": csrf, "delta": "-7", "note": "测试扣除"}, follow_redirects=True)
    assert r.status_code == 200 and "扣除 7 分" in r.text
    me = _me(client, owner)
    assert me["points"] == before - 17 and me["recent"][0]["reason"] == "admin" and me["recent"][0]["delta"] == -7
    r = client.post(f"/admin/users/{owner_id}/points", data={"csrf": csrf, "delta": "abc"}, follow_redirects=True)
    assert "积分必须是整数" in r.text and _me(client, owner)["points"] == before - 17
    page = client.get("/admin/users", params={"q": "ach_owner"}).text
    assert "积分 / 称号" in page and "全能玩家" in page


def test_notification_table_migration(tmp_path):
    """The v1.2 notifications table (actor and review NOT NULL, no text column) is rebuilt with nullable
    actor / review columns and a text column; running it twice changes nothing."""
    from sqlalchemy import create_engine
    from sqlalchemy.orm import sessionmaker

    from app.migrate import migrate
    from app.models import Base, Notification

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
        # the v1.5 migration facts: a device migration bound and the point_events key column
        assert s.execute(__import__("sqlalchemy").text("SELECT value FROM app_meta WHERE key = 'device_migration_max_user_id'")).scalar() == "0"
        cols = {row[1] for row in s.execute(__import__("sqlalchemy").text("PRAGMA table_info(point_events)"))}
        assert {"ref", "reason", "shop_id"} <= cols
        shop_cols = {row[1] for row in s.execute(__import__("sqlalchemy").text("PRAGMA table_info(shops)"))}
        assert "points_revoked" in shop_cols
