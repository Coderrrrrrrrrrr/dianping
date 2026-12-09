"""Install/upgrade the Android emulator package in the SDK from Google's repository (via local proxy).
Usage: fetch-emulator.py 37.4.3 emulator-windows_x64-17110731.zip D:\\AndroidSDK"""
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

import httpx

PROXY = "http://127.0.0.1:7890"
PACKAGE_XML = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><ns2:repository '
    'xmlns:ns2="http://schemas.android.com/repository/android/common/02" '
    'xmlns:ns4="http://schemas.android.com/repository/android/generic/02">'
    '<license id="license-2802B620" type="text"/>'
    '<localPackage path="emulator" obsolete="false">'
    '<type-details xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="ns4:genericDetailsType"/>'
    '<revision><major>{major}</major><minor>{minor}</minor><micro>{micro}</micro></revision>'
    '<display-name>Android Emulator</display-name><uses-license ref="license-2802B620"/>'
    '</localPackage></ns2:repository>'
)


def main() -> int:
    ver = sys.argv[1]
    archive = sys.argv[2]
    sdk = Path(sys.argv[3])
    target = sdk / "emulator"
    url = f"https://redirector.gvt1.com/edgedl/android/repository/{archive}"
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        zip_path = tmp_path / archive
        print("downloading", url)
        with httpx.stream("GET", url, timeout=120, follow_redirects=True, proxy=PROXY) as r:
            if r.status_code != 200:
                print("status", r.status_code)
                return 1
            total = 0
            with open(zip_path, "wb") as f:
                for chunk in r.iter_bytes(1 << 20):
                    f.write(chunk)
                    total += len(chunk)
            print(f"  {total / 1024 / 1024:.1f} MB")
        with zipfile.ZipFile(zip_path) as z:
            z.extractall(tmp_path / "x")
        src = tmp_path / "x" / "emulator"
        if not src.exists():
            print("unexpected zip layout:", [p.name for p in (tmp_path / "x").iterdir()])
            return 1
        if target.exists():
            if target.is_junction() if hasattr(target, "is_junction") else os.path.islink(target):
                subprocess.run(["cmd", "/c", "rmdir", str(target)], check=False)  # remove junction only
            else:
                shutil.rmtree(target, ignore_errors=True)
        shutil.copytree(src, target)
    major, minor, micro = (ver.split(".") + ["0", "0"])[:3]
    (target / "package.xml").write_text(PACKAGE_XML.format(major=major, minor=minor, micro=micro), encoding="utf-8")
    out = subprocess.run([str(target / "emulator.exe"), "-version"], capture_output=True, text=True)
    print((out.stdout or out.stderr).strip().splitlines()[0])
    print("installed", target)
    return 0


if __name__ == "__main__":
    sys.exit(main())
