#!/bin/bash
# Second-pass reconnaissance: existing services we must not break.
echo "=== PYTHON ==="
for b in python3 python3.9 python3.11 python3.12 python3.13; do
  if command -v $b >/dev/null 2>&1; then echo "$b -> $($b --version 2>&1)"; fi
done
echo "=== NGINX conf.d ==="
ls -la /etc/nginx/conf.d
for f in /etc/nginx/conf.d/*.conf; do echo "----- $f"; cat "$f"; done
echo "=== nginx default.d ==="
ls -la /etc/nginx/default.d; for f in /etc/nginx/default.d/*; do echo "----- $f"; cat "$f" 2>/dev/null | head -40; done
echo "=== letsencrypt ==="
ls -la /etc/letsencrypt/live 2>/dev/null
certbot certificates 2>/dev/null | head -40
echo "=== running services (custom) ==="
systemctl list-units --type=service --state=running --no-pager --no-legend | awk '{print $1}' | grep -vE '^(systemd-|dbus|getty@|serial-getty|sshd|chronyd|crond|rsyslog|auditd|tuned|polkit|NetworkManager|firewalld|irqbalance|aegis|AliYunDun|cloud-|atd|gssproxy|rpcbind|nfs|libstorage|multipath|rngd|smartd|sssd|aliyun|assist|ecs|user@|dm-event|ModemManager|wpa_supplicant|bluetooth|cups|udisks2|accounts-daemon|rtkit|upower|abrt|lvm2|mdmonitor|vgauthd|vmsvc|docker|containerd)'
echo "=== custom unit files ==="
ls /etc/systemd/system/*.service 2>/dev/null
echo "=== app processes ==="
ps -eo pid,user,etime,rss,cmd --sort=-rss | grep -E 'node|python|uvicorn|gunicorn|java|pm2' | grep -v grep | head -20
echo "=== pm2 ==="
command -v pm2 && pm2 ls 2>/dev/null
echo "=== listeners 3000/8787 ==="
ss -tlnp | grep -E ':(3000|8787) '
echo "=== web roots ==="
ls -la /var/www 2>/dev/null; ls -la /srv 2>/dev/null; ls -la /opt 2>/dev/null | head -20
echo "=== home ==="
ls -la ~ | head -40
echo "=== sshd ==="
grep -E '^(PasswordAuthentication|PubkeyAuthentication|Port|PermitRootLogin|AuthorizedKeysFile)' /etc/ssh/sshd_config
ls -la ~/.ssh 2>/dev/null
echo "=== firewalld ==="
firewall-cmd --list-all 2>/dev/null
echo "=== python pkgs in dnf ==="
dnf -q list --installed python3 python3-pip 2>/dev/null
echo "=== uv ==="
command -v uv; ls ~/.local/bin 2>/dev/null
echo "=== nginx user ==="
grep -E '^(user|include)' /etc/nginx/nginx.conf
echo "=== recent nginx access (what domains are hit) ==="
ls -la /var/log/nginx | head; tail -3 /var/log/nginx/access.log 2>/dev/null | cut -c1-200
