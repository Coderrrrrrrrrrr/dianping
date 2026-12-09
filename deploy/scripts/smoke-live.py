"""Live smoke test against the production API (HTTPS): register, POI search, shop, review, AI score, similar.
Usage: python smoke-live.py   (prints ids of created test data for cleanup via the admin panel)"""
import json
import pathlib
import sys
import time

import httpx

BASE = "https://xz.justbuy.cloud"
OUT = pathlib.Path(__file__).resolve().parents[1] / ".tmp" / "smoke-live.json"


def main() -> int:
    ts = int(time.time())
    c = httpx.Client(base_url=BASE, timeout=60)
    log = {}

    # --- users ---
    def register(username):
        r = c.post("/api/auth/register", json={"username": username, "password": "smoke123456", "real_name": "测试用户"})
        r.raise_for_status()
        j = r.json()
        return j["user"]["id"], {"Authorization": f"Bearer {j['access_token']}"}

    u1, h1 = register(f"smoke{ts}a")
    u2, h2 = register(f"smoke{ts}b")
    log["users"] = [u1, u2]
    print("users:", u1, u2)

    cats = c.get("/api/categories").json()
    food = next(x for x in cats if "口味" in x["dims"])
    print("category:", food["id"], food["name"], food["dims"])

    # --- Baidu POI search (server AK) ---
    r = c.get("/api/baidu/place_search", params={"q": "西单 大悦城", "city": "北京"}, headers=h1)
    print("poi search:", r.status_code)
    r.raise_for_status()
    pois = r.json()["items"]
    print("  results:", len(pois), "| first:", json.dumps(pois[0], ensure_ascii=False)[:160] if pois else None)
    if not pois:
        print("no POI results; aborting shop creation")
        return 1
    p1 = pois[0]
    p2 = next((p for p in pois[1:] if p.get("lat") and p.get("lng")), pois[0])

    # --- shops ---
    r = c.post("/api/shops", headers=h1, json={"name": "[测试]" + p1["name"], "category_id": food["id"], "address": p1["address"], "city": p1["city"],
                                                 "district": p1["district"], "lat": p1["lat"], "lng": p1["lng"], "phone": p1.get("phone") or ""})
    r.raise_for_status()
    s1 = r.json()["shop"]["id"]
    r = c.post("/api/shops", headers=h2, json={"name": "[测试]" + p2["name"] + "二店", "category_id": food["id"], "address": p2["address"], "city": p2["city"],
                                                 "district": p2["district"], "lat": p2["lat"], "lng": p2["lng"]})
    r.raise_for_status()
    s2 = r.json()["shop"]["id"]
    log["shops"] = [s1, s2]
    print("shops:", s1, s2, "| existing flags:", r.json().get("existing"))

    # --- reviews (AI scoring) ---
    text1 = "周末中午来的，人很多排了二十分钟。点了招牌牛肉面和凉菜，汤头很浓郁，面也劲道，口味真的不错。环境稍微有点吵，服务员态度挺好的，上菜很快。两个人一共花了86块，性价比算高的。下次还会再来。"
    text2 = "和朋友来吃的，牛腩炖得很烂，入味。店里装修是复古风，拍照好看，就是停车不太方便，附近得找半天车位。人均八十左右，价格适中。"
    r1 = c.post(f"/api/shops/{s1}/reviews", headers=h1, json={"content": text1}).json()
    r2 = c.post(f"/api/shops/{s2}/reviews", headers=h2, json={"content": text2}).json()
    r3 = c.post(f"/api/shops/{s1}/reviews", headers=h2, json={"content": "一般般，没什么特别的感觉，不难吃也不惊艳。", "price_per_person": 75}).json()
    log["reviews"] = [r1["id"], r2["id"], r3["id"]]
    print("reviews:", r1["id"], r2["id"], r3["id"], "| initial ai_status:", r1["ai_status"])

    deadline = time.time() + 120
    results = {}
    while time.time() < deadline:
        done = True
        for h, uid, rid in ((h1, u1, r1["id"]), (h2, u2, r2["id"]), (h2, u2, r3["id"])):
            if rid in results:
                continue
            items = c.get("/api/me/reviews", headers=h).json()["items"]
            rv = next((x for x in items if x["id"] == rid), None)
            if rv and rv["ai_status"] in ("done", "failed"):
                results[rid] = rv
                print(f"  review {rid}: {rv['ai_status']} score={rv['ai_score']} dims={json.dumps(rv['ai_dims'], ensure_ascii=False)} tags={rv['ai_tags']} price={rv['price_per_person']} flags={rv['ai_flags']}")
            else:
                done = False
        if done:
            break
        time.sleep(3)
    missing = [x for x in (r1["id"], r2["id"], r3["id"]) if x not in results]
    if missing:
        print("TIMEOUT waiting for AI on reviews:", missing)

    # --- aggregates / similar / favorites / hot ---
    time.sleep(2)
    d = c.get(f"/api/shops/{s1}", headers=h1).json()
    print("shop1 aggregate:", d["ai_score"], json.dumps(d["ai_dims"], ensure_ascii=False), "tags:", d["all_tags"], "reviews:", d["review_count"])
    sim = c.get(f"/api/shops/{s1}/similar", headers=h1).json()
    print("similar to shop1:", [(x["id"], x["name"], x.get("shared_tags")) for x in sim])
    fav = c.put(f"/api/me/favorites/{s2}", headers=h1, json={"kind": "want"}).json()
    print("favorite:", fav)
    hot = c.get("/api/shops/hot").json()
    print("hot:", [(x["id"], x["name"], x["ai_score"]) for x in hot[:3]])
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(log), encoding="utf-8")
    print("ids written to", OUT)
    return 0 if not missing else 2


if __name__ == "__main__":
    sys.exit(main())
