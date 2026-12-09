"""Print reviews/users/shops on the live server for verification (read-only, admin login)."""
import re

import httpx

c = httpx.Client(base_url="https://xz.justbuy.cloud", timeout=60, follow_redirects=True)
pw = open(r"E:\PycharmProject\DeepseekHarness\xiaozhong-dianping\deploy\.secret\admin-password.txt").read().strip()
c.get("/admin/login")
r = c.post("/admin/login", data={"username": "admin", "password": pw})
print("admin login ok:", "xz_admin" in c.cookies)
page = c.get("/admin/reviews").text
rows = re.findall(r"<tr>\s*<td><a href=\"/admin/reviews/(\d+)\">", page)
print("reviews listed:", len(rows))
for m in re.finditer(r'<td><a href="/admin/reviews/(\d+)">.*?</a></td>\s*<td>(.*?)</td>\s*<td>(.*?)</td>\s*<td>(.*?)</td>', page, re.S):
    rid, shop, author, content = m.groups()
    print(f"  #{rid} shop={re.sub('<.*?>', '', shop).strip()} by={author} :: {re.sub('<.*?>', '', content).strip()[:80]}")
shops = c.get("/admin/shops").text
print("shops:", re.findall(r'<td><a href="/admin/shops/(\d+)">([^<]+)</a>', shops))
