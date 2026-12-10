# Find an Android phone with adbd in TCP mode (port 5555) on the local subnet and connect adb to it.
$ErrorActionPreference = 'Continue'
$adb = 'D:\AndroidSDK\platform-tools\adb.exe'
$pc = (Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1).IPAddress
Write-Output ("pc ip: " + $pc)
if (-not $pc) { exit 1 }
$prefix = ($pc -split '\.')[0..2] -join '.'
$found = New-Object System.Collections.ArrayList
$jobs = foreach ($i in 1..254) {
    $ip = "$prefix.$i"
    if ($ip -eq $pc) { continue }
    $c = New-Object Net.Sockets.TcpClient
    $r = $c.BeginConnect($ip, 5555, $null, $null)
    [pscustomobject]@{ ip = $ip; c = $c; r = $r }
}
Start-Sleep -Milliseconds 1500
foreach ($j in $jobs) {
    try {
        if ($j.r.IsCompleted -and $j.c.Connected) { [void]$found.Add($j.ip); Write-Output ("open 5555: " + $j.ip) }
        $j.c.Close()
    } catch {}
}
foreach ($ip in $found) {
    $out = (& $adb connect "$ip`:5555" 2>&1) -join ' '
    Write-Output ("connect $ip -> " + $out)
}
& $adb devices -l 2>&1 | ForEach-Object { Write-Output $_.ToString() }
