# Shared helpers for talking to the XiaoZhong server over SSH (PuTTY plink/pscp).
# ASCII-only on purpose: Windows PowerShell 5.1 reads BOM-less files as ANSI.
$ErrorActionPreference = 'Continue'

$script:Plink = 'D:\putty\plink.exe'
$script:Pscp  = 'D:\putty\pscp.exe'

function Get-DeployRoot { Split-Path -Parent $PSScriptRoot }

function Get-SshSecret {
    $f = Join-Path (Get-DeployRoot) '.secret\ssh.txt'
    $line = ([IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8) | Where-Object { $_.Trim() -ne '' } | Select-Object -First 1)
    $p = $line.Split('|')
    [pscustomobject]@{ Host = $p[0]; Port = $p[1]; User = $p[2]; Password = $p[3] }
}

function Get-SshPasswordVariants {
    param([string]$Pw)
    $v = @($Pw)
    if ($Pw.Contains([string][char]0xFF01)) { $v += $Pw.Replace([string][char]0xFF01, '!') }
    $v
}

# Host key fingerprints via OpenSSH ssh-keyscan (cached under .secret). Returns plink args.
function Get-HostKeyArgs {
    param([string]$HostName)
    $known = Join-Path (Get-DeployRoot) '.secret\hostkeys.txt'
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
    param([Parameter(Mandatory)][string]$Command, [string]$Label = 'remote')
    $s = Get-SshSecret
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

# Upload a local file to a remote path.
function Send-RemoteFile {
    param([Parameter(Mandatory)][string]$Local, [Parameter(Mandatory)][string]$Remote)
    $s = Get-SshSecret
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
