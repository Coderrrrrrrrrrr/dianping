"""Admin: retry failed AI jobs, wait, print review scores."""
import re
import time

import httpx

c = httpx.Client(base_url="https://xz.justbuy.cloud", timeout=120, follow_redirects=True)
pw = open(r"E:\PycharmProject\DeepseekHarness\xiaozhong-dianping\deploy\.secret\admin-password.txt").read().strip()
c.get("/admin/login")
c.post("/admin/login", data={"username": "admin", "password": pw})
csrf = c.cookies.get("xz_csrf")
r = c.post("/admin/ai/retry", data={"csrf": csrf})
m = re.search(r"已重新排队 (\d+) 个失败任务", r.text)
print("retry:", m.group(0) if m else r.text[:200])
for _ in range(20):
    time.sleep(3)
    page = c.get("/admin/reviews").text
    rows = re.findall(r'<td><a href="/admin/reviews/\d+">\d+</a></td>\s*<td>(.*?)</td>\s*<td>(.*?)</td>\s*<td>.*?</td>\s*<td>.*?</td>\s*<td class="score">([^<]*)</td>.*?<span class="badge (ok|warn|err)">([^<]+)</span>', page, re.S)
    if rows and all(status == "完成" or status == "失败" for *_, status in rows):
        break
for shop, author, score, _, status in rows:
    print(f"  {shop.strip()} / {author.strip()}: score={score.strip()} ai={status}")
jobs = c.get("/admin/ai").text
print("job statuses:", re.findall(r'<span class="badge (?:ok|warn|err|brand)">([^<]+)</span>', jobs)[:12])
