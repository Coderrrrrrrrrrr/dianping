# UI helpers for driving the app on a device / emulator through adb: locate Flutter controls by their
# accessibility label instead of guessing coordinates.
#
#   Set-ExecutionPolicy -Scope Process Bypass      # local scripts are otherwise blocked by policy
#   . deploy\scripts\ui-helper.ps1
#   ListUi emulator-5554                            # labels + centers of everything on screen
#   TapLabel emulator-5554 '*保存地点*'              # tap by label (wildcards allowed); index = n-th match
#   Shot emulator-5554 'name'                       # screenshot -> deploy/.tmp/name.png
#   EditText emulator-5554 x y 'text'               # clear a field (End + Delete x60) and type
#
# Notes: `Type` is a built-in PowerShell alias (Get-Content) - never name a helper function that way.
# NEVER send KEYCODE_BACK to hide the keyboard: if the IME has not come up yet it pops the page instead;
# scroll the list (swipe above the keyboard) and use the app's own 返回 button. `input text` turns a space
# into a key event separator (use %s for spaces); Gboard may append suggestions.
$script:adb = 'D:\AndroidSDK\platform-tools\adb.exe'
$script:tmp = Join-Path (Split-Path -Parent $PSScriptRoot) '.tmp'   # deploy/.tmp (git-ignored scratch)
New-Item -ItemType Directory -Force -Path $script:tmp | Out-Null

function Shot($serial, $name) {
    & $script:adb -s $serial shell screencap -p /sdcard/_xz_shot.png 2>$null | Out-Null
    & $script:adb -s $serial pull /sdcard/_xz_shot.png (Join-Path $script:tmp "$name.png") 2>$null | Out-Null
    & $script:adb -s $serial shell rm /sdcard/_xz_shot.png 2>$null | Out-Null
}

function UiNodes($serial) {
    $xmlFile = Join-Path $script:tmp '_ui.xml'
    & $script:adb -s $serial shell uiautomator dump /sdcard/_xz_ui.xml 2>$null | Out-Null
    & $script:adb -s $serial pull /sdcard/_xz_ui.xml $xmlFile 2>$null | Out-Null
    if (-not (Test-Path $xmlFile)) { return @() }
    $xml = [IO.File]::ReadAllText($xmlFile, [Text.Encoding]::UTF8)
    $out = @()
    foreach ($m in [regex]::Matches($xml, '<node ([^>]*)>')) {
        $a = @{}
        foreach ($kv in [regex]::Matches($m.Groups[1].Value, '(\S+?)="([^"]*)"')) { $a[$kv.Groups[1].Value] = $kv.Groups[2].Value }
        $label = $a['content-desc']
        if (-not $label) { $label = $a['text'] }
        $isEdit = ($a['class'] -split '\.')[-1] -eq 'EditText'
        if ($label -or $isEdit) {
            $n = @([regex]::Matches($a['bounds'], '\d+') | ForEach-Object { [int]$_.Value })
            if ($n.Count -ge 4) {
                $out += [pscustomobject]@{ Label = [System.Net.WebUtility]::HtmlDecode($label); X = [int](($n[0] + $n[2]) / 2); Y = [int](($n[1] + $n[3]) / 2); Class = ($a['class'] -split '\.')[-1] }
            }
        }
    }
    return $out
}

function ListUi($serial) { UiNodes $serial | ForEach-Object { '{0,-10} ({1},{2}) {3}' -f $_.Class, $_.X, $_.Y, $_.Label } }

function TapLabel($serial, $label, $index = 0) {
    $hits = @(UiNodes $serial | Where-Object { $_.Label -like $label })
    if ($hits.Count -le $index) { Write-Output "NOT FOUND: $label (index $index of $($hits.Count))"; return $false }
    $n = $hits[$index]
    & $script:adb -s $serial shell input tap $n.X $n.Y 2>$null | Out-Null
    Write-Output "tap '$($n.Label)' at $($n.X),$($n.Y)"
    return $true
}

function ClearField($serial, $x, $y) {
    $dels = (1..60 | ForEach-Object { '67' }) -join ' '
    & $script:adb -s $serial shell input tap $x $y 2>$null | Out-Null
    Start-Sleep -Milliseconds 600
    & $script:adb -s $serial shell "input keyevent 123 $dels" 2>$null | Out-Null
    Start-Sleep -Milliseconds 300
}

function EditText($serial, $x, $y, $text) {
    ClearField $serial $x $y
    & $script:adb -s $serial shell input text $text 2>$null | Out-Null
    Start-Sleep -Milliseconds 400
}

function NextField($serial) {
    & $script:adb -s $serial shell input keyevent 61 2>$null | Out-Null
    Start-Sleep -Milliseconds 500
}
