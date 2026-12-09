"""Remove smoke-test data (shops named [测试]* and their authors) through the admin panel."""
import re

import httpx

c = httpx.Client(base_url="https://xz.justbuy.cloud", timeout=120, follow_redirects=True)
pw = open(r"E:\PycharmProject\DeepseekHarness\xiaozhong-dianping\deploy\.secret\admin-password.txt").read().strip()
c.get("/admin/login")
r = c.post("/admin/login", data={"username": "admin", "password": pw})
assert "xz_admin" in c.cookies, "admin login failed"
csrf = c.cookies.get("xz_csrf")
page = c.get("/admin/shops").text
targets = [(sid, name) for sid, name in re.findall(r'<td><a href="/admin/shops/(\d+)">([^<]+)</a>', page) if name.startswith("[测试]")]
for sid, name in targets:
    r = c.post(f"/admin/shops/{sid}/delete", data={"csrf": csrf})
    print("deleted shop", sid, name, "->", r.status_code, "已删除" in r.text)
upage = c.get("/admin/users").text
users = re.findall(r"<td>(\d+)</td>\s*<td>(?:<img[^>]*>)?\s*(\S+) /", upage)
for uid, username in users:
    if username.startswith("smoke"):
        r = c.post(f"/admin/users/{uid}/delete", data={"csrf": csrf})
        print("deleted user", uid, username, "->", r.status_code, "已删除用户" in r.text)
print("remaining shops:", re.findall(r'<td><a href="/admin/shops/(\d+)">([^<]+)</a>', c.get("/admin/shops").text))
