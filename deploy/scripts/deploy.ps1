# Package the server, upload, (optionally) bootstrap the host, release and health-check.
#   deploy.ps1              full deploy (setup is idempotent)
#   deploy.ps1 -SkipSetup   skip bootstrap, just release
param([switch]$SkipSetup, [switch]$Https, [string]$Domain = 'xz.justbuy.cloud', [int]$Target = 1)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'ssh-common.ps1')
$deployDir = Get-DeployRoot                 # .../xiaozhong-dianping/deploy
$proj = Split-Path -Parent $deployDir       # .../xiaozhong-dianping
$tmp = Join-Path $deployDir '.tmp'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$tgz = Join-Path $tmp 'xz-server.tgz'

Write-Output '== pack =='
$py = Join-Path $proj 'server\.venv\Scripts\python.exe'
if (-not (Test-Path $py)) { $py = 'python' }
& $py (Join-Path $PSScriptRoot 'pack.py') 2>&1 | ForEach-Object { Write-Output $_.ToString() }
if (-not (Test-Path $tgz) -or (Get-Item $tgz).Length -lt 1000) { Write-Output 'pack failed'; exit 1 }

Write-Output '== upload =='
$null = Invoke-Remote -Command 'mkdir -p /tmp/xz' -Label 'mkdir' -Index $Target
$uploads = @(
    @($tgz, '/tmp/xz/xz-server.tgz'),
    @((Join-Path $deployDir 'server\release.sh'), '/tmp/xz/release.sh'),
    @((Join-Path $deployDir 'server\setup.sh'), '/tmp/xz/setup.sh'),
    @((Join-Path $deployDir 'server\https.sh'), '/tmp/xz/https.sh')
)
$ok = $true
foreach ($pair in $uploads) {
    if (-not (Send-RemoteFile -Local $pair[0] -Remote $pair[1] -Index $Target)) { $ok = $false }
}
if (-not $ok) { Write-Output 'upload failed'; exit 1 }
$null = Invoke-Remote -Command "sed -i 's/\r$//' /tmp/xz/*.sh" -Label 'crlf' -Index $Target

if (-not $SkipSetup) {
    Write-Output '== setup =='
    $s = Invoke-Remote -Command ('XZ_DOMAIN=' + $Domain + ' bash /tmp/xz/setup.sh 2>&1') -Label 'setup' -Index $Target
    if ($null -eq $s) { exit 1 }
    Write-Output $s
}

Write-Output '== release =='
$r = Invoke-Remote -Command 'bash /tmp/xz/release.sh 2>&1' -Label 'release' -Index $Target
if ($null -eq $r) { exit 1 }
Write-Output $r

if ($Https) {
    Write-Output '== https =='
    $h = Invoke-Remote -Command ('XZ_DOMAIN=' + $Domain + ' bash /tmp/xz/https.sh 2>&1') -Label 'https' -Index $Target
    Write-Output $h
}
