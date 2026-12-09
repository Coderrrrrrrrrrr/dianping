# Drive the emulator through a semicolon-separated step list and take screenshots.
#   emu-seq.ps1 -Serial emulator-5554 -Steps "tap:540,1360;type:emutest;tap:540,1530;type:emutest123;back;tap:540,1715;wait:3;shot:03_home;log"
# Steps: tap:x,y | swipe:x1,y1,x2,y2,ms | type:text(ASCII) | back | key:KEYCODE | wait:seconds | shot:name | log | launch
param([string]$Steps, [string]$Serial = 'emulator-5554')
$ErrorActionPreference = 'Continue'
$adb = 'D:\AndroidSDK\platform-tools\adb.exe'
$shots = Join-Path (Split-Path -Parent $PSScriptRoot) '.tmp\shots'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$dev = @('-s', $Serial)
foreach ($step in $Steps.Split(';')) {
    $step = $step.Trim()
    if (-not $step) { continue }
    $kind, $arg = $step.Split(':', 2)
    switch ($kind) {
        'tap' { $x, $y = $arg.Split(','); & $adb @dev shell input tap $x $y | Out-Null; Start-Sleep -Milliseconds 600 }
        'swipe' { $p = $arg.Split(','); & $adb @dev shell input swipe $p[0] $p[1] $p[2] $p[3] $p[4] | Out-Null; Start-Sleep -Milliseconds 800 }
        'type' { & $adb @dev shell input text ($arg -replace ' ', '%s') | Out-Null; Start-Sleep -Milliseconds 400 }
        'back' { & $adb @dev shell input keyevent 4 | Out-Null; Start-Sleep -Milliseconds 600 }
        'key' { & $adb @dev shell input keyevent $arg | Out-Null; Start-Sleep -Milliseconds 600 }
        'wait' { Start-Sleep -Seconds ([double]$arg) }
        'launch' { & $adb @dev shell am force-stop com.xiaozhong.dianping 2>&1 | Out-Null; Start-Sleep -Seconds 1; & $adb @dev shell am start -W -n com.xiaozhong.dianping/com.xiaozhong.xiaozhong_dianping.MainActivity 2>&1 | Select-String -Pattern 'Status|Error' | ForEach-Object { Write-Output $_.ToString() }; Start-Sleep -Seconds 4 }
        'shot' {
            & $adb @dev shell screencap -p /sdcard/xz_shot.png 2>&1 | Out-Null
            $p = Join-Path $shots ($arg + '.png')
            & $adb @dev pull /sdcard/xz_shot.png $p 2>&1 | Out-Null
            Write-Output ('shot ' + $arg + ' -> ' + (Test-Path $p))
        }
        'log' { & $adb @dev logcat -d -s flutter:E flutter:W AndroidRuntime:E 2>&1 | Select-Object -Last 25 | ForEach-Object { Write-Output $_.ToString() } }
        'clearlog' { & $adb @dev logcat -c 2>&1 | Out-Null }
        default { Write-Output ('unknown step: ' + $step) }
    }
}
