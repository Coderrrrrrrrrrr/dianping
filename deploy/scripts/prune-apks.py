"""Keep only two APK versions on the server and delete the rest through the admin panel.

Kept: the "stable" version (the one the GitHub main branch is on, read from app/pubspec.yaml)
and the "latest" version. Deleting goes through the admin panel, so the file and its
app_versions row are removed together.

Usage:
  python prune-apks.py                      # dry run: only show what would be deleted
  python prune-apks.py --yes                # really delete
  python prune-apks.py --keep 7,8 --yes     # keep explicit version codes instead
"""
import argparse
import pathlib
import re
import subprocess
import sys

import httpx

BASE = "https://xz.justbuy.cloud"
ROOT = pathlib.Path(__file__).resolve().parents[2]
SECRET = ROOT / "deploy" / ".secret" / "admin-password.txt"

ROW_ID = re.compile(r"/admin/apps/(\d+)/delete")
ROW_CELL = re.compile(r"<td[^>]*>(.*?)</td>", re.S)
APK_PATH = re.compile(r"/apks/([^\"']+)")


def stable_code(ref: str) -> tuple[int, str]:
    sha = subprocess.run(["git", "-C", str(ROOT), "rev-parse", ref], capture_output=True, text=True, check=True).stdout.strip()
    text = subprocess.run(["git", "-C", str(ROOT), "show", f"{ref}:app/pubspec.yaml"], capture_output=True, text=True, encoding="utf-8", check=True).stdout
    m = re.search(r"(?m)^version:\s*([\d.]+)\+(\d+)", text)
    if not m:
        raise SystemExit(f"no version line in app/pubspec.yaml at {ref}")
    print(f"stable ref {ref} = {sha[:7]} -> {m.group(1)} ({m.group(2)})")
    return int(m.group(2)), m.group(1)


def _mb(cell: str) -> float:
    """'142.0 MB' -> 142.0"""
    tok = cell.split()[0] if cell.split() else ""
    try:
        return round(float(tok), 1)
    except ValueError:
        return 0.0


def list_versions(c: httpx.Client) -> list[dict]:
    page = c.get("/admin/apps").text
    rows = []
    for chunk in page.split("<tr>"):
        m = ROW_ID.search(chunk)
        if not m:
            continue
        cells = [re.sub(r"<.*?>", "", x).strip() for x in ROW_CELL.findall(chunk)]
        path = APK_PATH.search(chunk)
        rows.append(
            {
                "id": int(m.group(1)),
                "name": cells[1] if len(cells) > 1 else "?",
                "code": int(cells[2]) if len(cells) > 2 and cells[2].isdigit() else 0,
                "size_mb": _mb(cells[3]) if len(cells) > 3 else 0.0,
                "latest": len(cells) > 5 and "最新" in cells[5],
                "apk_path": path.group(1) if path else "",
            }
        )
    return rows


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--yes", action="store_true", help="really delete (default: dry run)")
    ap.add_argument("--stable-ref", default="github/main", help="git ref whose pubspec version is the stable one")
    ap.add_argument("--keep", default="", help="explicit version codes to keep, e.g. 7,8")
    a = ap.parse_args()
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:  # noqa: BLE001
        pass

    pw = SECRET.read_text(encoding="utf-8").strip()
    with httpx.Client(base_url=BASE, timeout=120, follow_redirects=True) as c:
        c.get("/admin/login")
        r = c.post("/admin/login", data={"username": "admin", "password": pw})
        if "xz_admin" not in c.cookies:
            print("admin login failed:", r.status_code)
            return 1
        csrf = c.cookies.get("xz_csrf")
        rows = list_versions(c)
        if not rows:
            print("no versions listed")
            return 1
        latest = [x for x in rows if x["latest"]]
        latest_code = latest[0]["code"] if latest else max(x["code"] for x in rows)
        stable = stable_code(a.stable_ref)[0]
        if a.keep:
            keep = {int(x) for x in a.keep.split(",") if x.strip()}
            print("keep (explicit):", sorted(keep))
        else:
            keep = {stable, latest_code}
            print("keep: stable + latest =", sorted(keep))
        doomed = [x for x in rows if x["code"] not in keep]
        kept = [x for x in rows if x["code"] in keep]
        print(f"server has {len(rows)} versions, {sum(x['size_mb'] for x in rows):.1f} MB")
        for x in rows:
            tag = "KEEP" if x["code"] in keep else "DELETE"
            print(f"  [{tag}] id={x['id']} {x['name']} code={x['code']} {x['size_mb']} MB{' (latest)' if x['latest'] else ''}")
        for code in sorted(keep):
            if not any(x["code"] == code for x in rows):
                print(f"  warning: version code {code} is not on the server")
        # Right after a stable merge the stable and the latest version are the same build: one package is then
        # the complete retention set. Any other single-version outcome is refused.
        single_is_stable_and_latest = (
            not a.keep and len(kept) == 1 and kept[0]["code"] == stable and stable == latest_code and kept[0]["latest"]
        )
        if len(kept) < 2 and not single_is_stable_and_latest:
            print("refusing: fewer than 2 versions would remain")
            return 2
        if single_is_stable_and_latest:
            print(f"note: stable and latest are both version code {stable}; keeping only that package")
        if not doomed:
            print("nothing to delete")
            return 0
        if not a.yes:
            print(f"dry run: {len(doomed)} version(s), {sum(x['size_mb'] for x in doomed):.1f} MB would be freed. Re-run with --yes to delete.")
            return 0
        for x in doomed:
            r = c.post(f"/admin/apps/{x['id']}/delete", data={"csrf": csrf})
            print(f"deleted id={x['id']} {x['name']} code={x['code']} -> {r.status_code}")
        after = list_versions(c)
        print("remaining:", [(x["id"], x["name"], x["code"]) for x in after])
        for x in after:
            h = c.head(f"{BASE}/apks/{x['apk_path']}")
            print(f"  download {x['name']}: {h.status_code} {h.headers.get('content-length')} bytes")
        j = c.get("/api/app/latest", params={"version_code": 0}).json()
        print("latest api:", j.get("latest", {}).get("version_name"), j.get("latest", {}).get("url"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
