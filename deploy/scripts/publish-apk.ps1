# Publish a release APK through the admin panel (so the in-app update check serves it).
#   publish-apk.ps1 -Apk ..\release\xiaozhong-1.0.0-1-arm64.apk -VersionName 1.0.0 -VersionCode 1 [-Notes "..."] [-Force] [-Password ...]
# -Force marks the version as a mandatory update (older apps cannot dismiss the update dialog).
# The admin password defaults to deploy/.secret/admin-password.txt (create it; or pass -Password).
param(
    [Parameter(Mandatory)][string]$Apk,
    [Parameter(Mandatory)][string]$VersionName,
    [Parameter(Mandatory)][int]$VersionCode,
    [string]$Notes = '',
    [switch]$Force,
    [string]$Password,
    [string]$BaseUrl = 'https://xz.justbuy.cloud'
)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'ssh-common.ps1')
if (-not $Password) {
    $pwFile = Join-Path (Get-DeployRoot) '.secret\admin-password.txt'
    if (Test-Path $pwFile) { $Password = ([IO.File]::ReadAllLines($pwFile) | Select-Object -First 1).Trim() }
}
if (-not $Password) { Write-Output 'no admin password (pass -Password or create deploy/.secret/admin-password.txt)'; exit 1 }
$Apk = (Resolve-Path $Apk).Path

$py = @'
import httpx, pathlib, sys, json
base, apk, vname, vcode, notes, pw, force = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6], sys.argv[7]
with httpx.Client(base_url=base, timeout=900, follow_redirects=True) as c:
    c.get("/admin/login")
    r = c.post("/admin/login", data={"username": "admin", "password": pw})
    print("login:", r.status_code, "xz_admin" in c.cookies)
    c.get("/admin/apps"); csrf = c.cookies.get("xz_csrf")
    with open(apk, "rb") as f:
        r = c.post("/admin/apps", data={"csrf": csrf, "version_name": vname, "version_code": vcode, "notes": notes, "is_latest": "1", "is_force": force},
                   files={"apk": (apk.name, f, "application/vnd.android.package-archive")})
    ok = r.status_code == 200 and str(r.url).endswith("/admin/apps") and "xz-flash" not in r.text[:0]
    print("upload:", r.status_code, "ok" if ok else r.text[:300].replace("\n", " "))
    r = c.get("/api/app/latest", params={"version_code": 0}); j = r.json(); print("latest:", r.status_code, json.dumps(j, ensure_ascii=False))
    if j.get("latest"):
        h = c.head(j["latest"]["url"]); print("download:", j["latest"]["url"], h.status_code, h.headers.get("content-length"))
'@
$tmp = Join-Path (Get-DeployRoot) '.tmp\publish.py'
[IO.File]::WriteAllText($tmp, $py, (New-Object Text.UTF8Encoding($false)))
$env:PYTHONPATH = Join-Path (Split-Path -Parent (Get-DeployRoot)) 'server\.venv\Lib\site-packages'
& "C:\ProgramData\Accio\pre-install\2186c6e1bbb5\python\python.exe" $tmp $BaseUrl $Apk $VersionName $VersionCode $Notes $Password $(if ($Force) { '1' } else { '' }) 2>&1 | ForEach-Object { Write-Output $_.ToString() }
