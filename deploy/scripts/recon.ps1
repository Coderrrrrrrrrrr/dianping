# One-time server reconnaissance: OS, resources, python, tools, ports, firewall, sshd.
. (Join-Path $PSScriptRoot 'ssh-common.ps1')

$cmd = @'
echo "=== OS ==="; cat /etc/os-release 2>/dev/null | head -6; uname -r
echo "=== RES ==="; nproc; free -h | head -2; df -h / | tail -1
echo "=== PYTHON ==="; for b in python3 python3.6 python3.8 python3.9 python3.11 python3.12 python3.13; do command -v $b >/dev/null 2>&1 && echo "$b -> $($b --version 2>&1)"; done
echo "=== TOOLS ==="; for b in nginx docker certbot dnf yum curl wget git tar unzip; do command -v $b >/dev/null 2>&1 && echo "have $b"; done
echo "=== LISTEN ==="; ss -tlnp 2>/dev/null | awk 'NR>1{print $4, $6}' | head -20
echo "=== FIREWALL ==="; systemctl is-active firewalld 2>/dev/null; getenforce 2>/dev/null; iptables -S 2>/dev/null | head -5
echo "=== NGINX ==="; ls /etc/nginx 2>/dev/null | head; nginx -v 2>&1 | head -1
echo "=== SSHD ==="; grep -E "^(PasswordAuthentication|PubkeyAuthentication|Port|PermitRootLogin|AuthorizedKeysFile)" /etc/ssh/sshd_config 2>/dev/null; ls -la ~/.ssh 2>/dev/null
echo "=== HOME ==="; ls -la ~ | head -25
echo "=== APT/DNF CACHE ==="; ls /etc/yum.repos.d 2>/dev/null | head
echo "=== MEM/SWAP ==="; swapon --show 2>/dev/null
echo "=== TIME ==="; date; timedatectl 2>/dev/null | grep -i "time zone"
'@

$r = Invoke-Remote -Command $cmd -Label 'recon'
if ($r) { Write-Output $r }
