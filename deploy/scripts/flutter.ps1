# Run a flutter command with China mirrors and the right environment.
#   flutter.ps1 create ...
#   flutter.ps1 pub get
#   flutter.ps1 -Proxy build apk --debug      (route Gradle/JVM downloads through the local Clash proxy)
param([switch]$Proxy, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Args)
$ErrorActionPreference = 'Continue'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:TEMP = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'deploy\.tmp'
$env:TMP = $env:TEMP
New-Item -ItemType Directory -Force -Path $env:TEMP | Out-Null
if ($Proxy) {
    $env:JAVA_TOOL_OPTIONS = '-Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7890 -Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7890 -Dhttp.nonProxyHosts="localhost|127.0.0.1|*.aliyun.com|*.aliyuncs.com|*.tencent.com|*.tencentyun.com|*.myqcloud.com|*.flutter-io.cn|*.tuna.tsinghua.edu.cn"'
}
$proj = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$appDir = Join-Path $proj 'app'
if (Test-Path $appDir) { Set-Location $appDir }
$out = & 'D:\flutter\flutter\bin\flutter.bat' --no-version-check @Args 2>&1
$out | ForEach-Object { Write-Output $_.ToString() }
exit $LASTEXITCODE
