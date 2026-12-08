# Non-interactive SSH probe: fetch host key fingerprint, then try plink with -batch
# so a wrong password fails fast instead of hanging on a prompt.
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'ssh-common.ps1')
$plink = 'D:\putty\plink.exe'
$s = Get-SshSecret

Write-Output ('plink: ' + ((& $plink --version 2>&1 | Select-Object -First 1 | ForEach-Object { $_.ToString() })))
$known = Join-Path (Get-DeployRoot) '.secret\hostkeys.txt'   # sandbox cannot write system TEMP
$scan = & ssh-keyscan -T 10 -t ed25519,rsa $s.Host 2>$null
$scan | Set-Content -Path $known -Encoding ascii
Write-Output '== host key fingerprints =='
& ssh-keygen -lf $known 2>&1 | ForEach-Object { Write-Output $_.ToString() }

$fpLine = (& ssh-keygen -lf $known 2>$null | Select-Object -First 1)
$fp = ($fpLine -split '\s+')[1]
Write-Output ("using fingerprint: " + $fp)

$i = 0
foreach ($v in (Get-SshPasswordVariants -Pw $s.Password)) {
    $i++
    $out = & $plink -batch -ssh -P $s.Port -l $s.User -pw $v -hostkey $fp $s.Host 'echo LOGIN_OK; hostname' 2>&1
    $text = ($out | ForEach-Object { $_.ToString() }) -join "`n"
    Write-Output ("attempt #{0} (len {1}): exit={2}`n{3}" -f $i, $v.Length, $LASTEXITCODE, $text)
    if ($text -match 'LOGIN_OK') { break }
}
