# Generate the release signing keystore for the XiaoZhong Android app.
# Idempotent: if the keystore already exists it only prints the fingerprints.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$ksDir = Join-Path $root 'app\android\keystore'
$backupDir = Join-Path $root 'release\keystore-backup'
$ks = Join-Path $ksDir 'xiaozhong-release.jks'
$props = Join-Path $root 'app\android\key.properties'
$secretProps = Join-Path $root 'deploy\.secret\keystore.properties'
$keytool = 'D:\JDK25\bin\keytool.exe'
$alias = 'xiaozhong'

function Get-RandomPassword {
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
    $bytes = New-Object byte[] 28
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
}

function Get-KeystorePassword {
    # Returns the 28-char alphanumeric password from the properties file, or $null.
    if (-not (Test-Path $secretProps)) { return $null }
    $raw = [IO.File]::ReadAllText($secretProps)
    $m = [regex]::Match($raw, 'storePassword=([A-Za-z0-9]{28})')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Write-KeystoreProps {
    param([string]$Pw)
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('storePassword=' + $Pw)
    $lines.Add('keyPassword=' + $Pw)
    $lines.Add('keyAlias=' + $alias)
    $lines.Add('storeFile=keystore/xiaozhong-release.jks')
    $enc = New-Object Text.UTF8Encoding($false)
    [IO.File]::WriteAllLines($secretProps, $lines, $enc)
    [IO.File]::WriteAllLines($props, $lines, $enc)
}

New-Item -ItemType Directory -Force -Path $ksDir, $backupDir, (Split-Path -Parent $secretProps) | Out-Null

if (-not (Test-Path $ks)) {
    $pw = Get-RandomPassword
    Write-KeystoreProps -Pw $pw
    $ErrorActionPreference = 'Continue'   # keytool writes progress to stderr; do not treat that as an error
    & $keytool -genkeypair -v -keystore $ks -alias $alias -keyalg RSA -keysize 2048 -validity 10000 `
        -storepass $pw -keypass $pw -dname 'CN=XiaoZhong DianPing, OU=XiaoZhong, O=XiaoZhong, L=Beijing, ST=Beijing, C=CN' 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'keytool genkeypair failed' }
    Write-Output ' keystore created.'
} else {
    Write-Output ' keystore already exists, kept.'
}

$pw = Get-KeystorePassword
if (-not $pw) { throw 'storePassword not found in deploy/.secret/keystore.properties' }
Write-KeystoreProps -Pw $pw   # normalize file format
$info = & $keytool -list -v -keystore $ks -storepass $pw 2>&1 | ForEach-Object { $_.ToString() }
$sha1 = (($info | Select-String -Pattern 'SHA1:\s*([0-9A-F:]+)').Matches[0].Groups[1].Value)
$sha256 = (($info | Select-String -Pattern 'SHA256:\s*([0-9A-F:]+)').Matches[0].Groups[1].Value)
$md5Match = $info | Select-String -Pattern 'MD5:\s*([0-9A-F:]+)' | Select-Object -First 1
$md5 = if ($md5Match) { $md5Match.Matches[0].Groups[1].Value } else { '(not shown by this JDK)' }

# Backup copy + README (plain text, ASCII-safe except the Chinese notes written as UTF-8)
Copy-Item $ks (Join-Path $backupDir 'xiaozhong-release.jks') -Force
$readme = @(
    'XIAOZHONG DIANPING - RELEASE SIGNING KEY (BACK UP SOMEWHERE SAFE)',
    '',
    'keystore file : xiaozhong-release.jks',
    'alias         : ' + $alias,
    'store/key pwd : ' + $pw,
    '',
    'SHA1   (Baidu Android AK uses this): ' + $sha1,
    'SHA256: ' + $sha256,
    'MD5   : ' + $md5,
    '',
    'This key signs every APK of the app. Losing it means a new APK can no longer be',
    'installed over an old one (users would have to uninstall first). Keep at least two',
    'offline copies (password manager, USB drive). Never commit it to a public repository.'
) 
[IO.File]::WriteAllLines((Join-Path $backupDir 'README.txt'), $readme, (New-Object Text.UTF8Encoding($false)))

Write-Output ('alias   : ' + $alias)
Write-Output ('SHA1    : ' + $sha1)
Write-Output ('SHA256  : ' + $sha256)
Write-Output ('MD5     : ' + $md5)
Write-Output ('keystore: ' + $ks)
Write-Output ('backup  : ' + $backupDir)

# Debug keystore fingerprint (used by debug builds / flutter run)
$debugKs = Join-Path $env:USERPROFILE '.android\debug.keystore'
if (Test-Path $debugKs) {
    $d = & $keytool -list -v -keystore $debugKs -storepass android -alias androiddebugkey 2>&1 | ForEach-Object { $_.ToString() }
    $dsha1 = (($d | Select-String -Pattern 'SHA1:\s*([0-9A-F:]+)').Matches[0].Groups[1].Value)
    Write-Output ('debug SHA1: ' + $dsha1)
} else {
    Write-Output 'debug SHA1: (debug.keystore not present yet; created on first flutter run)'
}
