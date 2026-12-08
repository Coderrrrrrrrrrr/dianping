#!/bin/bash
echo "=== OS/RES ==="; cat /etc/os-release | head -3; uname -r; nproc; free -h | head -2; df -h / | tail -1
echo "=== nginx layout ==="; ls -la /etc/nginx | head -5; readlink -f /etc/nginx
NGX=$(command -v nginx); echo "nginx bin: $NGX"; ls -la /www/server/nginx/sbin/nginx 2>/dev/null
grep -nE '^\s*include' /www/server/nginx/conf/nginx.conf 2>/dev/null
echo "--- vhost ---"; ls -la /www/server/panel/vhost/nginx/ 2>/dev/null
echo "--- vhost contents (server_name + listen) ---"; grep -hE 'server_name|listen|ssl_certificate |root ' /www/server/panel/vhost/nginx/*.conf 2>/dev/null | sort | uniq -c | sort -rn | head -30
echo "--- conf.d included? ---"; grep -n 'conf.d' /www/server/nginx/conf/nginx.conf 2>/dev/null
echo "=== certbot ==="; certbot --version 2>&1; systemctl list-timers --all --no-pager 2>/dev/null | grep -i certbot; crontab -l 2>/dev/null | grep -i certbot
echo "=== python ==="; for b in python3 python3.10 python3.11 python3.12 /usr/local/python310/bin/python3; do command -v $b >/dev/null 2>&1 && echo "$b -> $($b --version 2>&1)"; done
/usr/local/python310/bin/python3 -m venv /tmp/xz/venvtest 2>&1 && /tmp/xz/venvtest/bin/python -c 'import ensurepip; print("venv+ensurepip OK")' ; rm -rf /tmp/xz/venvtest
echo "=== docker ==="; docker ps --format '{{.Names}} {{.Ports}}' 2>/dev/null | head
echo "=== listeners ==="; ss -tlnp | awk 'NR>1{print $4, $6}' | sort -u | head -30
echo "=== port 8000 busy? ==="; ss -tlnp | grep -E ':8000 ' || echo "8000 free"
echo "=== root domain ==="; curl -s -m 5 -o /dev/null -w "justbuy.cloud http -> %{http_code}\n" -H 'Host: justbuy.cloud' http://127.0.0.1/
echo "=== selinux ==="; getenforce 2>/dev/null
echo "=== www user ==="; grep -E '^www:' /etc/passwd
echo "=== curl/pip ==="; command -v curl; /usr/local/python310/bin/python3 -m pip --version 2>&1
