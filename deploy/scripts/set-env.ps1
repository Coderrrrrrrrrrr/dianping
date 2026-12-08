# Read or write a single key in the server's /opt/xiaozhong/.env, then restart the service.
#   set-env.ps1 -Name XZ_AI_API_KEY -Value 'xxxx'
#   set-env.ps1 -Show          (print keys with values masked)
param([string]$Name, [string]$Value, [switch]$Show)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'ssh-common.ps1')

$remote = '/opt/xiaozhong/.env'
if ($Show) {
    $r = Invoke-Remote -Command ('sed -E ''s/^(XZ_[A-Z_]*(KEY|PASSWORD|AK)=)(.{4}).*/\1\3****/'' ' + $remote + ' 2>/dev/null || echo NO_ENV') -Label 'show'
    Write-Output $r
    exit 0
}
if (-not $Name -or $null -eq $Value) { Write-Output 'usage: set-env.ps1 -Name XZ_AI_API_KEY -Value xxxx'; exit 1 }

# download, edit locally, upload (avoids shell-quoting hazards)
$local = Join-Path (Get-DeployRoot) '.secret\server.env'
$null = Invoke-Remote -Command ('cp ' + $remote + ' /tmp/xz/env.copy && chmod 644 /tmp/xz/env.copy') -Label 'copy'
if (-not (Get-RemoteFile -Remote '/tmp/xz/env.copy' -Local $local)) { Write-Output 'download failed'; exit 1 }

$lines = [IO.File]::ReadAllLines($local, [Text.Encoding]::UTF8)
$found = $false
for ($i = 0; $i -lt $lines.Length; $i++) {
    if ($lines[$i] -like ($Name + '=*')) { $lines[$i] = $Name + '=' + $Value; $found = $true }
}
if (-not $found) { $lines += ($Name + '=' + $Value) }
[IO.File]::WriteAllLines($local, $lines, (New-Object Text.UTF8Encoding($false)))

if (-not (Send-RemoteFile -Local $local -Remote '/tmp/xz/env.new')) { exit 1 }
$r = Invoke-Remote -Command ('mv /tmp/xz/env.new ' + $remote + ' && chown xiaozhong:xiaozhong ' + $remote + ' && chmod 600 ' + $remote + ' && rm -f /tmp/xz/env.copy && systemctl restart xiaozhong && sleep 2 && systemctl is-active xiaozhong') -Label 'apply'
Write-Output $r
Write-Output ('set ' + $Name + ' (local copy: deploy/.secret/server.env)')
