"""Fetch an Android SDK platform zip from the Tencent mirror (dl.google.com is unreachable here)
and install it into the SDK with a proper package.xml.  Usage: fetch-platform.py 35 D:\\AndroidSDK"""
import re
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

import httpx

MIRRORS = [
    "https://redirector.gvt1.com/edgedl/android/repository/platform-{api}_r{rev}.zip",  # Google download redirector (via local proxy)
    "https://dl.google.com/android/repository/platform-{api}_r{rev}.zip",
    "https://mirrors.cloud.tencent.com/AndroidSDK/platform-{api}_r{rev}.zip",
    "https://mirrors.neusoft.edu.cn/android/repository/platform-{api}_r{rev}.zip",
]
PROXY = "http://127.0.0.1:7890"  # local Clash; set XZ_NO_PROXY=1 to disable

PACKAGE_XML = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><ns2:repository '
    'xmlns:ns2="http://schemas.android.com/repository/android/common/02" '
    'xmlns:ns11="http://schemas.android.com/sdk/android/repo/repository2/03">'
    '<license id="license-2802B620" type="text"/>'
    '<localPackage path="platforms;android-{api}" obsolete="false">'
    '<type-details xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="ns11:platformDetailsType">'
    '<api-level>{api}</api-level><extension-level>{ext}</extension-level><base-extension>true</base-extension>'
    '<layoutlib api="15"/></type-details>'
    '<revision><major>{rev}</major></revision><display-name>Android SDK Platform {api}</display-name>'
    '<uses-license ref="license-2802B620"/>'
    '<dependencies><dependency path="tools"><min-revision><major>22</major></min-revision></dependency></dependencies>'
    '</localPackage></ns2:repository>'
)


def main() -> int:
    api = int(sys.argv[1]) if len(sys.argv) > 1 else 35
    rev = int(sys.argv[2]) if len(sys.argv) > 2 else 2
    sdk = Path(sys.argv[3]) if len(sys.argv) > 3 else Path(r"D:\AndroidSDK")
    archive = sys.argv[4] if len(sys.argv) > 4 else None  # e.g. platform-34-ext7_r03.zip
    ext = {34: 7, 35: 15, 36: 17}.get(api, 15)
    target = sdk / "platforms" / f"android-{api}"
    if (target / "android.jar").exists() and (target / "package.xml").exists():
        print(f"{target} already installed")
        return 0
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        zip_path = tmp_path / "platform.zip"
        ok = False
        for m in MIRRORS:
            url = m.format(api=api, rev=f"{rev:02d}") if archive is None else m.rsplit("/", 1)[0] + "/" + archive
            print("downloading", url)
            try:
                import os

                proxy = None if os.environ.get("XZ_NO_PROXY") == "1" else PROXY
                with httpx.stream("GET", url, timeout=60, follow_redirects=True, proxy=proxy) as r:
                    if r.status_code != 200:
                        print("  status", r.status_code)
                        continue
                    total = 0
                    with open(zip_path, "wb") as f:
                        for chunk in r.iter_bytes(1 << 20):
                            f.write(chunk)
                            total += len(chunk)
                    print(f"  {total / 1024 / 1024:.1f} MB")
                    ok = total > 1_000_000
                    if ok:
                        break
            except Exception as e:  # noqa: BLE001
                print("  error", e)
        if not ok:
            print("download failed from all mirrors")
            return 1
        print("extracting")
        with zipfile.ZipFile(zip_path) as z:
            z.extractall(tmp_path / "x")
        src = tmp_path / "x" / f"android-{api}"
        if not src.exists():
            print("unexpected zip layout:", [p.name for p in (tmp_path / "x").iterdir()])
            return 1
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(src, target)
    (target / "package.xml").write_text(PACKAGE_XML.format(api=api, rev=rev, ext=ext), encoding="utf-8")
    sp = target / "source.properties"
    if sp.exists():
        print("source.properties:", re.sub(r"\s+", " ", sp.read_text(encoding="utf-8", errors="ignore"))[:160])
    print("installed", target)
    return 0


if __name__ == "__main__":
    sys.exit(main())
