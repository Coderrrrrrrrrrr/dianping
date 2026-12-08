# Run a flutter command with China mirrors and the right environment.
#   flutter.ps1 build apk --release --split-per-abi
#   flutter.ps1 -Proxy build apk --debug       (route Gradle/JVM downloads through the local Clash proxy)
# Note: no param() block on purpose, so that `--flags` are passed through verbatim.
$ErrorActionPreference = 'Continue'
$proxyArgs = @($args)
$useProxy = $false
if ($proxyArgs.Count -gt 0 -and $proxyArgs[0] -eq '-Proxy') { $useProxy = $true; $proxyArgs = @($proxyArgs[1..($proxyArgs.Count - 1)]) }

$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$proj = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$env:TEMP = Join-Path $proj 'deploy\.tmp'
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Force -Path $env:TEMP | Out-Null
if ($useProxy) {
    $env:JAVA_TOOL_OPTIONS = '-Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7890 -Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7890 -Dhttp.nonProxyHosts="localhost|127.0.0.1|*.aliyun.com|*.aliyuncs.com|*.tencent.com|*.tencentyun.com|*.myqcloud.com|*.flutter-io.cn|*.tuna.tsinghua.edu.cn"'
} else {
    Remove-Item Env:JAVA_TOOL_OPTIONS -ErrorAction SilentlyContinue
}
$appDir = Join-Path $proj 'app'
if (Test-Path $appDir) { Set-Location $appDir }
$out = & 'D:\flutter\flutter\bin\flutter.bat' --no-version-check @proxyArgs 2>&1
$out | ForEach-Object { Write-Output $_.ToString() }
exit $LASTEXITCODE
