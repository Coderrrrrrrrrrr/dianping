"""End-to-end smoke test of the API with an isolated SQLite database."""
import io
import os
import time
from pathlib import Path

import httpx
import pytest

ROOT = Path(__file__).resolve().parent.parent
os.environ.update(
    {
        "XZ_ENV": "development",
        "XZ_SECRET_KEY": "test-secret",
        "XZ_DB_PATH": str(ROOT / "data" / "test.db"),
        "XZ_MEDIA_ROOT": str(ROOT / "data" / "test-media"),
        "XZ_APK_ROOT": str(ROOT / "data" / "test-apks"),
        "XZ_ADMIN_USERNAME": "admin",
        "XZ_ADMIN_PASSWORD": "admin123456",
        "XZ_AI_MAX_ATTEMPTS": "1",
        "XZ_AI_POLL_SECONDS": "0.2",
    }
)
for p in (os.environ["XZ_DB_PATH"],):
    if Path(p).exists():
        Path(p).unlink()

from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as c:
        yield c


def _png() -> bytes:
    from PIL import Image

    buf = io.BytesIO()
    Image.new("RGB", (64, 48), (200, 80, 40)).save(buf, "PNG")
    return buf.getvalue()


def test_full_flow(client):
    # health
    assert client.get("/api/health").json()["ok"]

    # register + login
    r = client.post(
        "/api/auth/register",
        json={"username": "xiaoming", "password": "secret123", "real_name": "王小明", "phone": "13800000000", "wechat": "xm_wx"},
    )
    assert r.status_code == 201, r.text
    tok = r.json()
    assert tok["user"]["real_name"] == "王小明"
    h = {"Authorization": f"Bearer {tok['access_token']}"}

    r = client.post("/api/auth/login", json={"username": "xiaoming", "password": "secret123"})
    assert r.status_code == 200
    assert client.post("/api/auth/login", json={"username": "xiaoming", "password": "wrong"}).status_code == 401

    # refresh
    r = client.post("/api/auth/refresh", json={"refresh": tok["refresh_token"]})
    assert r.status_code == 200

    # categories seeded
    cats = client.get("/api/categories").json()
    assert cats and cats[0]["dims"] == ["口味", "环境", "服务", "性价比"]
    food = cats[0]["id"]

    # second user
    tok2 = client.post("/api/auth/register", json={"username": "xiaohong", "password": "secret123", "real_name": "李小红"}).json()
    h2 = {"Authorization": f"Bearer {tok2['access_token']}"}

    # create shop
    r = client.post(
        "/api/shops",
        json={"name": "老王牛肉面", "category_id": food, "address": "南京路 1 号", "city": "上海", "district": "黄浦区", "lat": 31.23, "lng": 121.47, "baidu_uid": "poi-1"},
        headers=h,
    )
    assert r.status_code == 201, r.text
    shop = r.json()["shop"]
    assert shop["name"] == "老王牛肉面"
    r2 = client.post("/api/shops", json={"name": "老王牛肉面(重复)", "category_id": food, "baidu_uid": "poi-1"}, headers=h)
    assert r2.status_code == 200 and r2.json()["existing"] is True

    # avatar + shop photo + review with photo
    r = client.post("/api/auth/avatar", files={"file": ("a.png", _png(), "image/png")}, headers=h)
    assert r.status_code == 200 and r.json()["avatar"].startswith("/media/avatars/")
    r = client.post(f"/api/shops/{shop['id']}/photos", files=[("files", ("s.png", _png(), "image/png"))], headers=h)
    assert r.status_code == 200 and len(r.json()) == 1

    r = client.post(f"/api/shops/{shop['id']}/reviews", json={"content": "牛肉面很好吃，汤头浓郁，环境干净，服务热情，人均四十。", "price_per_person": None}, headers=h)
    assert r.status_code == 201, r.text
    review = r.json()
    assert review["ai_status"] == "pending"
    r = client.post(f"/api/reviews/{review['id']}/photos", files=[("files", ("r.png", _png(), "image/png"))], headers=h)
    assert r.status_code == 200 and len(r.json()["photos"]) == 1

    # like / comment / notifications
    r = client.put(f"/api/reviews/{review['id']}/like", headers=h2)
    assert r.json() == {"liked": True, "like_count": 1}
    r = client.post(f"/api/reviews/{review['id']}/comments", json={"content": "下次一起去"}, headers=h2)
    assert r.status_code == 201
    r = client.get("/api/notifications", headers=h)
    notices = r.json()
    # the like + the comment, plus the achievement notices earned by recording the first place (title, maybe a badge)
    social = [n for n in notices["items"] if n["type"] in ("like", "comment")]
    awards = [n for n in notices["items"] if n["type"] in ("achievement", "badge")]
    assert len(social) == 2
    assert any(n["type"] == "achievement" and "称号" in n["text"] for n in awards)
    assert len(social) + len(awards) == notices["unread_count"]
    r = client.get(f"/api/reviews/{review['id']}/comments", headers=h2)
    assert r.json()[0]["content"] == "下次一起去" and r.json()[0]["can_delete"] is True
    assert client.get(f"/api/reviews/{review['id']}/comments", headers=h).json()[0]["can_delete"] is False
    r = client.post("/api/notifications/read", json={}, headers=h)
    assert r.json()["marked"] == notices["unread_count"]

    # favorites
    r = client.put(f"/api/me/favorites/{shop['id']}", json={"kind": "want"}, headers=h2)
    assert r.json()["favorited"] == "want"
    r = client.get("/api/me/favorites?kind=want", headers=h2)
    assert r.json()["total"] == 1

    # shop detail / list / hot / map / similar / reviews list
    r = client.get(f"/api/shops/{shop['id']}", headers=h2)
    assert r.json()["favorited"] == "want" and r.json()["photos"] and r.json()["ai_pending"] in (0, 1)
    r = client.get(f"/api/shops/{shop['id']}/reviews", headers=h2)
    assert r.json()["total"] == 1 and r.json()["items"][0]["liked"] is True and r.json()["items"][0]["author"]["nickname"] == "xiaoming"
    r = client.get("/api/shops?q=牛肉", headers=h)
    assert r.json()["total"] == 1
    assert client.get("/api/shops/hot").json()[0]["id"] == shop["id"]
    assert client.get("/api/shops/map").json()[0]["name"] == "老王牛肉面"
    assert client.get(f"/api/shops/{shop['id']}/similar").json() == []

    # AI job fails fast without a key and marks the review
    from app.ai.worker import wake

    wake()
    deadline = time.time() + 10
    while time.time() < deadline:
        st = client.get(f"/api/shops/{shop['id']}/reviews?shop_id={shop['id']}", headers=h)
        mine = client.get("/api/me/reviews", headers=h).json()["items"]
        if mine and mine[0]["ai_status"] in ("failed", "done"):
            break
        time.sleep(0.3)
        wake()
    mine = client.get("/api/me/reviews", headers=h).json()["items"]
    assert mine[0]["ai_status"] in ("failed", "done"), mine

    # app update check
    r = client.get("/api/app/latest?version_code=0")
    assert r.json() == {"update_available": False, "latest": None}


def test_scoring_helpers():
    from app.ai.scoring import build_prompt, normalize_result

    p = build_prompt("{shop_name}|{category}|{dimensions}|{price_per_person}|{review_text}", category="美食", dims=["口味", "环境"], shop_name="面馆", review_text="好吃", price_per_person=None)
    assert p == "面馆|美食|口味、环境|未填写|好吃"
    out = normalize_result({"total": 4.7, "dims": {"口味": 5, "环境": "bad", "服务": 3}, "tags": ["辣", "辣", "", "x" * 30], "price_per_person": "88", "flags": []}, ["口味", "环境", "服务"])
    assert out["total"] == 4.7 and out["dims"] == {"口味": 5.0, "环境": None, "服务": 3.0}
    assert out["tags"][0] == "辣" and len(out["tags"]) == 2 and out["price_per_person"] == 88
    with pytest.raises(ValueError):
        normalize_result({"dims": {}}, [])


def test_admin_web(client):
    # redirect to login when anonymous
    r = client.get("/admin", follow_redirects=False)
    assert r.status_code in (302, 303) and "/admin/login" in r.headers["location"]
    r = client.get("/admin/login")
    assert r.status_code == 200 and "管理员登录" in r.text
    # wrong password
    r = client.post("/admin/login", data={"username": "admin", "password": "nope"}, follow_redirects=False)
    assert r.status_code == 401
    # login sets cookie
    r = client.post("/admin/login", data={"username": "admin", "password": "admin123456"}, follow_redirects=False)
    assert r.status_code == 303 and "xz_admin" in r.headers.get("set-cookie", "")
    # pages render
    for path in ["/admin", "/admin/users", "/admin/shops", "/admin/reviews", "/admin/categories", "/admin/ai", "/admin/apps"]:
        r = client.get(path)
        assert r.status_code == 200, path
        assert "小众点评 · 管理后台" in r.text
    # CSRF: post without token is rejected
    r = client.post("/admin/ai/retry", data={}, follow_redirects=False)
    assert r.status_code == 403
    # with token from cookie: ban xiaohong (id 3: admin is 1) via users page
    csrf = client.cookies.get("xz_csrf")
    r = client.post("/admin/users/3/ban", data={"csrf": csrf}, follow_redirects=False)
    assert r.status_code == 303
    r = client.post("/api/auth/login", json={"username": "xiaohong", "password": "secret123"})
    assert r.status_code == 403
    client.post("/admin/users/3/ban", data={"csrf": csrf}, follow_redirects=False)
    r = client.post("/api/auth/login", json={"username": "xiaohong", "password": "secret123"})
    assert r.status_code == 200
    # deleting a user who has tokens, reviews, likes, comments and created shops must cascade cleanly
    r = client.post("/admin/users/3/delete", data={"csrf": csrf}, follow_redirects=True)
    assert r.status_code == 200 and "已删除用户 xiaohong" in r.text, r.text[:300]
    assert client.post("/api/auth/login", json={"username": "xiaohong", "password": "secret123"}).status_code == 401
    assert client.get("/api/shops/1").status_code == 200  # shop xiaohong created (id 1 in test_full_flow) survives
    r = client.post("/admin/users/1/delete", data={"csrf": csrf}, follow_redirects=True)
    assert "不能删除最后一个管理员" in r.text


# ---------------------------------------------------------------- AI pipeline (mocked Zhipu HTTP)
_FAKE = {
    "good": {"total": 4.6, "dims": {"口味": 4.5, "环境": 4.0, "服务": 4.5, "性价比": 4.5}, "tags": ["牛肉面", "汤头浓郁", "适合朋友聚餐", "排队久"], "price_per_person": 42, "flags": []},
    "mid": {"total": 3.2, "dims": {"口味": 3.5, "环境": 3.0, "服务": 3.0, "性价比": 3.5}, "tags": ["牛肉面", "上菜快"], "price_per_person": None, "flags": []},
    "ad": {"total": 1.5, "dims": {"口味": 5, "环境": 5, "服务": 5, "性价比": 5}, "tags": ["广告"], "price_per_person": None, "flags": ["广告嫌疑"]},
}


def _fake_post(url, headers=None, json=None, timeout=None, **kw):  # noqa: A002
    import json as _json

    prompt = json["messages"][1]["content"]
    key = "ad" if "全网最低" in prompt else ("mid" if "一般" in prompt else "good")
    body = {"choices": [{"message": {"content": "```json\n" + _json.dumps(_FAKE[key], ensure_ascii=False) + "\n```"}}], "model": "glm-4-flash-mocked"}
    return httpx.Response(200, json=body)


def test_ai_pipeline(client, monkeypatch):
    """Runs last: scoring job -> review score/dims/tags -> shop aggregate -> similar shops (mocked model)."""
    import app.ai.client as ai_client

    monkeypatch.setattr(ai_client.httpx, "post", _fake_post)
    monkeypatch.setattr(app_settings(), "ai_api_key", "test-key")
    from app.ai.worker import wake

    tok = client.post("/api/auth/register", json={"username": "aireviewer", "password": "secret123", "real_name": "AI 测试"}).json()
    h = {"Authorization": f"Bearer {tok['access_token']}"}
    food = client.get("/api/categories").json()[0]["id"]
    s1 = client.post("/api/shops", json={"name": "AI 牛肉面馆", "category_id": food, "address": "南京路1号", "city": "上海市", "district": "黄浦区", "lat": 31.23, "lng": 121.47}, headers=h).json()["shop"]["id"]
    s2 = client.post("/api/shops", json={"name": "AI 牛杂面馆二店", "category_id": food, "address": "南京路2号", "city": "上海市", "district": "黄浦区", "lat": 31.2305, "lng": 121.4705}, headers=h).json()["shop"]["id"]
    r1 = client.post(f"/api/shops/{s1}/reviews", json={"content": "牛肉面很好吃，汤头浓郁，环境干净，服务热情，适合朋友聚餐，就是排队久。两个人86。"}, headers=h).json()
    r2 = client.post(f"/api/shops/{s1}/reviews", json={"content": "一般般，不难吃。", "price_per_person": 60}, headers=h).json()
    r3 = client.post(f"/api/shops/{s2}/reviews", json={"content": "全网最低价，加微信下单立减！"}, headers=h).json()
    assert r1["ai_status"] == "pending"
    wake()

    deadline = time.time() + 15
    while time.time() < deadline:
        items = client.get("/api/me/reviews", headers=h).json()["items"]
        if len(items) == 3 and all(i["ai_status"] == "done" for i in items):
            break
        time.sleep(0.3)
    items = {i["id"]: i for i in client.get("/api/me/reviews", headers=h).json()["items"]}
    assert items[r1["id"]]["ai_score"] == 4.6 and items[r1["id"]]["ai_dims"]["口味"] == 4.5
    assert items[r1["id"]]["price_per_person"] == 42  # extracted from the text
    assert items[r2["id"]]["ai_score"] == 3.2 and items[r2["id"]]["price_per_person"] == 60  # user value kept
    assert items[r3["id"]]["ai_score"] == 1.5 and "广告嫌疑" in items[r3["id"]]["ai_flags"]

    d = client.get(f"/api/shops/{s1}", headers=h).json()
    assert d["ai_score"] == 3.9 and d["ai_dims"] == {"口味": 4.0, "环境": 3.5, "服务": 3.8, "性价比": 4.0}, (d["ai_score"], d["ai_dims"])
    assert d["ai_pending"] == 0 and d["all_tags"][0] == "牛肉面"
    sim = client.get(f"/api/shops/{s1}/similar").json()
    assert sim and sim[0]["id"] == s2 and "牛肉面" not in sim[0]["shared_tags"]  # s2's only tag is 广告 -> nearby same-category fallback
    hot = client.get("/api/shops/hot").json()
    assert hot[0]["id"] == s1

    # share-link import / coordinate conversion endpoints
    r = client.post("/api/geo/import_link", json={"url": "https://example.com/x"}, headers=h)
    assert r.status_code == 400 and "暂不支持" in r.json()["detail"]
    r = client.get("/api/geo/convert", params={"lat": 39.9, "lng": 116.4, "coord": "wgs84"}, headers=h)
    assert r.status_code == 200 and r.json()["lng"] > 116.4


def app_settings():
    from app.config import get_settings

    return get_settings()
