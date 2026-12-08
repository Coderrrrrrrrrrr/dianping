# Patch Flutter plugins in the pub cache that hard-code an old compileSdk (dl.google.com is unreachable
# here, so only platform 36 is installed). Idempotent; re-run after "flutter pub get" on a new machine.
$ErrorActionPreference = 'Continue'
$cacheRoot = Join-Path $env:LOCALAPPDATA 'Pub\Cache\hosted\pub.flutter-io.cn'
if (-not (Test-Path $cacheRoot)) { Write-Output "pub cache not found at $cacheRoot"; exit 1 }
$targets = Get-ChildItem $cacheRoot -Directory | Where-Object { $_.Name -like 'flutter_baidu_mapapi_*' -or $_.Name -like 'flutter_image_compress_common-*' }
foreach ($t in $targets) {
    $gradle = Join-Path $t.FullName 'android\build.gradle'
    if (-not (Test-Path $gradle)) { continue }
    $text = [IO.File]::ReadAllText($gradle)
    $new = [regex]::Replace($text, '(compileSdk(?:Version)?\s*=?\s*)3[0-5]\b', '${1}36')
    if ($new -ne $text) {
        [IO.File]::WriteAllText($gradle, $new, (New-Object Text.UTF8Encoding($false)))
        Write-Output ("patched compileSdk -> 36 in " + $t.Name)
    } else {
        Write-Output ("no change: " + $t.Name)
    }
}
