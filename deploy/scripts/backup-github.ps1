# Push to the GitHub backup. Never pushes main unless -AllowMain is given (owner's consent).
#   backup-github.ps1 -Branch dev/2026-12-12 [-AllowMain] [-Tag v1.1.1]
param([string]$Branch = '', [switch]$AllowMain, [string]$Tag = '')
$ErrorActionPreference = 'Continue'
$proj = Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$token = ([IO.File]::ReadAllText((Join-Path $proj '.secret\github-token.txt'))).Trim()
if (-not $token) { Write-Output 'no token in deploy/.secret/github-token.txt'; exit 1 }
$basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("x-access-token:$token"))
Set-Location (Split-Path -Parent $PSScriptRoot)
$common = @('-c', 'http.proxy=http://127.0.0.1:7890', '-c', "http.extraheader=AUTHORIZATION: basic $basic")
if ($Branch) {
    & git @common push github "HEAD:$Branch" 2>&1 | ForEach-Object { Write-Output $_.ToString() }
    Write-Output "pushed branch $Branch"
}
if ($Tag) {
    & git tag -f $Tag HEAD 2>&1 | Out-Null
    & git @common push github "refs/tags/$Tag" 2>&1 | ForEach-Object { Write-Output $_.ToString() }
    Write-Output "pushed tag $Tag"
}
if ($AllowMain) {
    $env:XZ_ALLOW_MAIN_PUSH = '1'
    & git @common push github main 2>&1 | ForEach-Object { Write-Output $_.ToString() }
    Remove-Item Env:XZ_ALLOW_MAIN_PUSH
    Write-Output 'pushed main (allowed)'
}
& git @common ls-remote --heads --tags github 2>&1 | ForEach-Object { Write-Output $_.ToString() }
