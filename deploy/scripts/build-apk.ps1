# Build the distributable release APK (arm64) and copy it to release/ with a checksum.
#   build-apk.ps1 [-Universal]     also build a universal APK (all ABIs, bigger)
$ErrorActionPreference = 'Continue'
$proj = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$pubspec = Get-Content (Join-Path $proj 'app\pubspec.yaml') -Raw
$version = [regex]::Match($pubspec, '(?m)^version:\s*([^\s+]+)\+(\d+)').Groups
$versionName = $version[1].Value
$versionCode = $version[2].Value
Write-Output "building $versionName ($versionCode)"

# keep versionCode identical across split ABIs so in-app update checks compare like with like
$env:ORG_GRADLE_PROJECT_forceVersionCodeIgnoringAbi = 'true'
$out = Join-Path $proj 'release'
New-Item -ItemType Directory -Force -Path $out | Out-Null

& (Join-Path $PSScriptRoot 'flutter.ps1') -Proxy build apk --release --split-per-abi 2>&1 | Select-String -Pattern 'Built|FAILURE|error' | ForEach-Object { Write-Output $_.ToString() }
$src = Join-Path $proj 'app\build\app\outputs\flutter-apk\app-arm64-v8a-release.apk'
$dst = Join-Path $out ("xiaozhong-$versionName-$versionCode-arm64.apk")
if (Test-Path $src) {
    Copy-Item $src $dst -Force
    $hash = (Get-FileHash $dst -Algorithm SHA256).Hash.ToLower()
    Set-Content -Path ($dst + '.sha256') -Value ($hash + '  ' + (Split-Path $dst -Leaf)) -Encoding ascii
    Write-Output ("release: {0} ({1:N1} MB) sha256={2}" -f $dst, ((Get-Item $dst).Length / 1MB), $hash)
} else {
    Write-Output 'build failed: arm64 apk not found'
    exit 1
}

if ($args -contains '-Universal') {
    & (Join-Path $PSScriptRoot 'flutter.ps1') -Proxy build apk --release 2>&1 | Select-String -Pattern 'Built|FAILURE' | ForEach-Object { Write-Output $_.ToString() }
    $usrc = Join-Path $proj 'app\build\app\outputs\flutter-apk\app-release.apk'
    $udst = Join-Path $out ("xiaozhong-$versionName-$versionCode-universal.apk")
    Copy-Item $usrc $udst -Force
    Write-Output ("release: {0} ({1:N1} MB)" -f $udst, ((Get-Item $udst).Length / 1MB))
}
