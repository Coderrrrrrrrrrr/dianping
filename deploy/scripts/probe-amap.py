"""Try Amap's web endpoints to resolve a POI id to coordinates (no key needed?)."""
import json

import httpx

UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36"
pid = "B03670723B"
c = httpx.Client(headers={"User-Agent": UA, "Accept": "application/json,text/plain,*/*", "Referer": "https://www.amap.com/", "Accept-Language": "zh-CN,zh;q=0.9"}, timeout=20, follow_redirects=True)
# warm up cookies
c.get(f"https://www.amap.com/place/{pid}")
for url in [
    f"https://www.amap.com/detail/get/detail?id={pid}",
    f"https://www.amap.com/service/poiInfo?query_type=IDQ&poiid={pid}",
    f"https://restapi.amap.com/v3/place/detail?id={pid}",
    f"https://uri.amap.com/marker?position=0,0&name=x",
]:
    try:
        r = c.get(url)
        body = r.text
        print("==", url, "->", r.status_code, len(body))
        print("   ", body[:700].replace("\n", " "))
    except Exception as e:
        print("==", url, "error", type(e).__name__, e)
