# Upload a local script file to the server and run it there.
#   push-run.ps1 -Local <file> [-RemoteName name.sh] [-Interpreter bash]
param(
    [Parameter(Mandatory)][string]$Local,
    [string]$RemoteName = 'run.sh',
    [string]$Interpreter = 'bash'
)
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'ssh-common.ps1')

$null = Invoke-Remote -Command 'mkdir -p /tmp/xz' -Label 'mkdir'
$remote = '/tmp/xz/' + $RemoteName
$Local = (Resolve-Path $Local).Path
if (-not (Send-RemoteFile -Local $Local -Remote $remote)) { exit 1 }
$null = Invoke-Remote -Command ('sed -i ' + "'s/\r$//'" + ' ' + $remote) -Label 'crlf'
$r = Invoke-Remote -Command ($Interpreter + ' ' + $remote) -Label 'run'
if ($null -eq $r) { exit 1 }
Write-Output $r
