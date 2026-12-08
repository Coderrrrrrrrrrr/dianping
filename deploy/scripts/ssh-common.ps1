# Shared helpers for talking to the XiaoZhong server over SSH (PuTTY plink/pscp).
# ASCII-only on purpose: Windows PowerShell 5.1 reads BOM-less files as ANSI.
$ErrorActionPreference = 'Continue'

$script:Plink = 'D:\putty\plink.exe'
$script:Pscp  = 'D:\putty\pscp.exe'

function Get-DeployRoot { Split-Path -Parent $PSScriptRoot }

# deploy/.secret/ssh.txt holds one target per line: host|port|user|password. Line 1 is the active target.
function Get-SshSecret {
    param([int]$Index = 1)
    $f = Join-Path (Get-DeployRoot) '.secret\ssh.txt'
    $lines = @([IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8) | Where-Object { $_.Trim() -ne '' -and -not $_.StartsWith('#') })
    $line = $lines[$Index - 1]
    if (-not $line) { throw "no ssh target at line $Index" }
    $p = $line.Split('|')
    [pscustomobject]@{ Host = $p[0]; Port = $p[1]; User = $p[2]; Password = $p[3]; Index = $Index }
}

function Get-SshPasswordVariants {
    param([string]$Pw)
    $v = @($Pw)
    if ($Pw.Contains([string][char]0xFF01)) { $v += $Pw.Replace([string][char]0xFF01, '!') }
    $v
}

# Host key fingerprints via OpenSSH ssh-keyscan (cached per host under .secret). Returns plink args.
function Get-HostKeyArgs {
    param([string]$HostName)
    $known = Join-Path (Get-DeployRoot) ('.secret\hostkeys-' + $HostName + '.txt')
    $scan = & ssh-keyscan -T 10 -t ed25519,ecdsa,rsa $HostName 2>$null
    if ($scan) { $scan | Set-Content -Path $known -Encoding ascii }
    if (-not (Test-Path $known)) { return @() }
    $args = @()
    foreach ($l in (& ssh-keygen -lf $known 2>$null)) {
        $fp = ($l -split '\s+')[1]
        if ($fp -like 'SHA256:*') { $args += @('-hostkey', $fp) }
    }
    return $args
}

# Run a remote command. Tries the password as typed, then a half-width "!" variant.
function Invoke-Remote {
    param([Parameter(Mandatory)][string]$Command, [string]$Label = 'remote', [int]$Index = 1)
    $s = Get-SshSecret -Index $Index
    $hk = Get-HostKeyArgs -HostName $s.Host
    $text = ''
    foreach ($v in (Get-SshPasswordVariants -Pw $s.Password)) {
        $out = & $script:Plink -batch -ssh -P $s.Port -l $s.User -pw $v @hk $s.Host $Command 2>&1
        $text = ($out | ForEach-Object { $_.ToString() }) -join "`n"
        if ($LASTEXITCODE -eq 0 -and $text -notmatch 'Access denied|FATAL ERROR') { return $text }
    }
    Write-Output "[$Label] FAILED:`n$text"
    return $null
}

# Download a remote file to a local path.
function Get-RemoteFile {
    param([Parameter(Mandatory)][string]$Remote, [Parameter(Mandatory)][string]$Local, [int]$Index = 1)
    $s = Get-SshSecret -Index $Index
    $hk = Get-HostKeyArgs -HostName $s.Host
    if (Test-Path $Local) { Remove-Item $Local -Force }
    $text = ''
    foreach ($v in (Get-SshPasswordVariants -Pw $s.Password)) {
        $out = & $script:Pscp -batch -P $s.Port -l $s.User -pw $v @hk ("{0}:{1}" -f $s.Host, $Remote) $Local 2>&1
        $text = ($out | ForEach-Object { $_.ToString() }) -join "`n"
        if ($LASTEXITCODE -eq 0 -and (Test-Path $Local)) { return $true }
    }
    Write-Output "[download] FAILED: $text"
    return $false
}

# Upload a local file to a remote path.
function Send-RemoteFile {
    param([Parameter(Mandatory)][string]$Local, [Parameter(Mandatory)][string]$Remote, [int]$Index = 1)
    $s = Get-SshSecret -Index $Index
    $hk = Get-HostKeyArgs -HostName $s.Host
    $text = ''
    foreach ($v in (Get-SshPasswordVariants -Pw $s.Password)) {
        $out = & $script:Pscp -batch -P $s.Port -l $s.User -pw $v @hk $Local ("{0}:{1}" -f $s.Host, $Remote) 2>&1
        $text = ($out | ForEach-Object { $_.ToString() }) -join "`n"
        if ($LASTEXITCODE -eq 0 -and $text -notmatch 'Access denied|FATAL ERROR') { return $true }
    }
    Write-Output "[upload] FAILED: $text"
    return $false
}
