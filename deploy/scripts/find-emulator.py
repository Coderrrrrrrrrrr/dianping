"""Find the newest Android emulator archive in Google's SDK manifest (via redirector + local proxy)."""
import re

import httpx

r = httpx.get("https://redirector.gvt1.com/edgedl/android/repository/repository2-3.xml", timeout=60, follow_redirects=True, proxy="http://127.0.0.1:7890")
text = r.text
# emulator packages look like: <remotePackage path="emulator"> ... <url>emulator-windows_x64-12345678.zip</url> ... <revision><major>36</major><minor>4</minor><micro>9</micro>
pkgs = re.findall(r'<remotePackage path="emulator">(.*?)</remotePackage>', text, re.S)
print("emulator packages:", len(pkgs))
for p in pkgs:
    rev = re.search(r"<major>(\d+)</major>\s*<minor>(\d+)</minor>\s*<micro>(\d+)</micro>", p)
    url = re.search(r"<url>(emulator-windows_x64-[^<]+\.zip)</url>", p)
    stable = "stable" if "beta" not in p and "canary" not in p else "preview?"
    print(rev.groups() if rev else None, url.group(1) if url else None, stable)
