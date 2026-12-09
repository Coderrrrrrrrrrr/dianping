"""Install an Android system image into the SDK from Google's repository (via local proxy).
Usage: fetch-sysimg.py android-35 google_apis x86_64-35_r09.zip D:\\AndroidSDK"""
import re
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

import httpx

PROXY = "http://127.0.0.1:7890"


def main() -> int:
    android_dir, tag, archive, sdk = sys.argv[1], sys.argv[2], sys.argv[3], Path(sys.argv[4])
    api = int(re.search(r"(\d+)", android_dir).group(1))
    target = sdk / "system-images" / android_dir / tag / "x86_64"
    if (target / "system.img").exists():
        print(f"{target} already installed")
        return 0
    url = f"https://redirector.gvt1.com/edgedl/android/repository/sys-img/{tag}/{archive}"
    print("downloading", url)
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        zip_path = tmp_path / archive
        with httpx.stream("GET", url, timeout=180, follow_redirects=True, proxy=PROXY) as r:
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
        src = next(p for p in (tmp_path / "x").rglob("system.img")).parent
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(src, target)
    # package.xml modelled on the existing android-36.1 image
    template = Path(r"E:\AndroidProjects\system-images\android-36.1\google_apis_playstore\x86_64\package.xml")
    xml = template.read_text(encoding="utf-8")
    xml = re.sub(r'path="system-images;[^"]+"', f'path="system-images;{android_dir};{tag};x86_64"', xml)
    xml = re.sub(r"<api-level>\d+</api-level>", f"<api-level>{api}</api-level>", xml)
    xml = re.sub(r"<tag>.*?</tag>", f"<tag><id>{tag}</id><display>{tag}</display></tag>", xml, flags=re.S)
    (target / "package.xml").write_text(xml, encoding="utf-8")
    print("installed", target)
    return 0


if __name__ == "__main__":
    sys.exit(main())
