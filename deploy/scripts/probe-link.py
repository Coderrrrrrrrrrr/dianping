"""Inspect a shared Amap/Baidu link: follow redirects, show the final URL and candidate coordinates."""
import re
import sys

import httpx

UA_DESKTOP = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36"
UA_MOBILE = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

urls = sys.argv[1:] or ["https://www.amap.com/ssr/place/B03670723B?id=B03670723B&name=%E6%98%86%E6%98%8E%E5%B8%82%E7%AC%AC%E4%B8%89%E4%BA%BA%E6%B0%91%E5%8C%BB%E9%99%A2%E5%90%B4%E4%BA%95%E9%99%A2%E5%8C%BA"]
for u in urls:
    for ua_name, ua in (("desktop", UA_DESKTOP), ("mobile", UA_MOBILE)):
        try:
            r = httpx.get(u, headers={"User-Agent": ua, "Accept-Language": "zh-CN,zh;q=0.9"}, timeout=20, follow_redirects=True)
        except Exception as e:
            print(f"[{ua_name}] error {type(e).__name__}: {e}")
            continue
        print(f"[{ua_name}] {r.status_code} final={r.url}")
        print("   redirects:", [str(h.headers.get('location')) for h in r.history])
        body = r.text
        print("   length:", len(body))
        # candidates
        for pat in [r'"location"\s*:\s*"([-\d.]+),([-\d.]+)"', r'"lng"\s*:\s*([-\d.]+).\s{0,40}"lat"\s*:\s*([-\d.]+)', r"position=([-\d.]+),([-\d.]+)", r"@([-\d.]+),([-\d.]+),", r"latlng=([-\d.]+),([-\d.]+)", r"location=([-\d.]+),([-\d.]+)", r"center=([-\d.]+),([-\d.]+)"]:
            for m in list(re.finditer(pat, body))[:3]:
                print("   ", pat[:30], "->", m.groups())
        m = re.search(r"<title>(.*?)</title>", body, re.S)
        print("   title:", (m.group(1).strip()[:80] if m else None))
        for key in ['"name"', '"address"', "poiName", '"pname"', '"cityname"', '"adname"', '"addr"']:
            i = body.find(key)
            if i >= 0:
                print("   ", body[i:i+120].replace("\n", " "))
        if ua_name == "desktop":
            open(r"E:\PycharmProject\DeepseekHarness\xiaozhong-dianping\deploy\.tmp\amap_sample.html", "w", encoding="utf-8").write(body)
