# Helper for driving the emulator / a connected phone for smoke tests.
#   emu.ps1 -Shot name            screenshot -> deploy/.tmp/shots/name.png
#   emu.ps1 -Tap x y [-Serial s]  tap
#   emu.ps1 -Type "text"          input text (ASCII only)
#   emu.ps1 -Key BACK|ENTER|...
#   emu.ps1 -Launch               start the app
#   emu.ps1 -Log                  recent flutter/app errors
#   emu.ps1 -Install apk          install -r
#   emu.ps1 -Uninstall
param(
    [string]$Shot, [int]$X = -1, [int]$Y = -1, [string]$Type, [string]$Key, [switch]$Launch, [switch]$Log,
    [string]$Install, [switch]$Uninstall, [string]$Serial = ''
)
$ErrorActionPreference = 'Continue'
$adb = 'D:\AndroidSDK\platform-tools\adb.exe'
if (-not $Serial) { $Serial = ((& $adb devices 2>&1) | Select-String -Pattern '^(\S+)\s+device\s' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -First 1) }
if (-not $Serial) { Write-Output 'no device'; exit 1 }
$dev = @('-s', $Serial)
$pkg = 'com.xiaozhong.dianping'
$act = 'com.xiaozhong.xiaozhong_dianping.MainActivity'
$shots = Join-Path (Split-Path -Parent $PSScriptRoot) '.tmp\shots'
New-Item -ItemType Directory -Force -Path $shots | Out-Null

if ($Install) { Write-Output ((& $adb @dev install -r -g $Install 2>&1) -join ' ') }
if ($Uninstall) { Write-Output ((& $adb @dev uninstall $pkg 2>&1) -join ' ') }
if ($Launch) {
    & $adb @dev shell am start -W -n "$pkg/$act" 2>&1 | ForEach-Object { Write-Output $_.ToString() }
}
if ($X -ge 0 -and $Y -ge 0) { & $adb @dev shell input tap $X $Y 2>&1 | Out-Null }
if ($Type) { & $adb @dev shell input text ($Type -replace ' ', '%s') 2>&1 | Out-Null }
if ($Key) { & $adb @dev shell input keyevent $Key 2>&1 | Out-Null }
if ($Log) { & $adb @dev logcat -d -s flutter:E flutter:W AndroidRuntime:E 2>&1 | Select-Object -Last 40 | ForEach-Object { Write-Output $_.ToString() } }
if ($Shot) {
    & $adb @dev shell screencap -p /sdcard/xz_shot.png 2>&1 | Out-Null
    $p = Join-Path $shots ($Shot + '.png')
    & $adb @dev pull /sdcard/xz_shot.png $p 2>&1 | Out-Null
    Write-Output ('shot: ' + $p + ' ' + (Test-Path $p))
}
