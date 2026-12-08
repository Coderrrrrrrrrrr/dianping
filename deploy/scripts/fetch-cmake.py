"""Install a CMake package into the Android SDK from Google's repository (via local proxy).
Usage: fetch-cmake.py 3.22.1 D:\\AndroidSDK"""
import shutil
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
    '<localPackage path="cmake;{ver}" obsolete="false">'
    '<type-details xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="ns4:genericDetailsType"/>'
    '<revision><major>{major}</major><minor>{minor}</minor><micro>{micro}</micro></revision>'
    '<display-name>CMake {ver}</display-name><uses-license ref="license-2802B620"/>'
    '</localPackage></ns2:repository>'
)


def main() -> int:
    ver = sys.argv[1] if len(sys.argv) > 1 else "3.22.1"
    sdk = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(r"D:\AndroidSDK")
    target = sdk / "cmake" / ver
    if (target / "bin" / "cmake.exe").exists():
        print(f"{target} already installed")
        return 0
    major, minor, micro = (ver.split(".") + ["0", "0"])[:3]
    url = f"https://redirector.gvt1.com/edgedl/android/repository/cmake-{ver}-windows.zip"
    print("downloading", url)
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        zip_path = tmp_path / "cmake.zip"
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
        src = tmp_path / "x"
        if (src / "cmake").exists():
            src = src / "cmake"
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(src, target)
    (target / "package.xml").write_text(PACKAGE_XML.format(ver=ver, major=major, minor=minor, micro=micro), encoding="utf-8")
    print("installed", target)
    return 0


if __name__ == "__main__":
    sys.exit(main())
