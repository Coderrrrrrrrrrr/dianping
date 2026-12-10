"""Remove every shop that is not user-created test data... i.e. delete the listed shop ids via the admin panel."""
import re
import sys

import httpx

c = httpx.Client(base_url="https://xz.justbuy.cloud", timeout=120, follow_redirects=True)
pw = open(r"E:\PycharmProject\DeepseekHarness\xiaozhong-dianping\deploy\.secret\admin-password.txt").read().strip()
c.get("/admin/login")
c.post("/admin/login", data={"username": "admin", "password": pw})
csrf = c.cookies.get("xz_csrf")
page = c.get("/admin/shops").text
shops = re.findall(r'<td><a href="/admin/shops/(\d+)">([^<]+)</a>', page)
print("shops:", shops)
keep = set(int(x) for x in sys.argv[1:])
for sid, name in shops:
    if int(sid) in keep:
        continue
    r = c.post(f"/admin/shops/{sid}/delete", data={"csrf": csrf})
    print("deleted shop", sid, name, "->", r.status_code, "已删除" in r.text)
print("remaining:", re.findall(r'<td><a href="/admin/shops/(\d+)">([^<]+)</a>', c.get("/admin/shops").text))
