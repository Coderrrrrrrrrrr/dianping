"""List Android system images (google_apis / default x86_64) available in Google's sys-img manifest."""
import re

import httpx

for channel in ("google_apis", "default"):
    url = f"https://redirector.gvt1.com/edgedl/android/repository/sys-img/{channel}/sys-img2-3.xml"
    r = httpx.get(url, timeout=60, follow_redirects=True, proxy="http://127.0.0.1:7890")
    pkgs = re.findall(r'<remotePackage path="([^"]*x86_64[^"]*)"(.*?)</remotePackage>', r.text, re.S)
    rows = []
    for path, body in pkgs:
        if "android-3" not in path:
            continue
        api = re.search(r"android-(\d+)", path).group(1)
        if int(api) < 33:
            continue
        url_m = re.search(r"<url>([^<]+\.zip)</url>", body)
        rev = re.search(r"<major>(\d+)</major>\s*<minor>(\d+)</minor>", body)
        rows.append((int(api), path, url_m.group(1) if url_m else None, rev.groups() if rev else None))
    print(f"== {channel} ==")
    for row in sorted(set(rows)):
        print(" ", row)
