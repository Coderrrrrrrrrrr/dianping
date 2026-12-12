#!/bin/bash
# One-time (idempotent) bootstrap of the XiaoZhong server: user, dirs, venv, systemd, nginx, backups, .env
# Works on: plain nginx (Alibaba Cloud Linux) and BaoTa-managed nginx (CentOS 7 / Tencent).
set -euo pipefail
DOMAIN="${XZ_DOMAIN:-xz.justbuy.cloud}"
PORT="${XZ_PORT:-8010}"
APP=/opt/xiaozhong
PYPI_MIRROR=https://mirrors.aliyun.com/pypi/simple/

echo "== user & dirs =="
id xiaozhong >/dev/null 2>&1 || useradd --system --home-dir "$APP" --shell /sbin/nologin xiaozhong
mkdir -p "$APP/app" "$APP/data/media" "$APP/data/apks" /var/backups/xiaozhong
chown -R xiaozhong:xiaozhong "$APP" /var/backups/xiaozhong
chmod 755 "$APP" "$APP/data" "$APP/data/media" "$APP/data/apks"

echo "== runtime =="
PYBIN="${XZ_PYTHON:-}"
if [ -z "$PYBIN" ]; then
  for c in python3.12 python3.11 python3.10 python3; do command -v "$c" >/dev/null 2>&1 && { PYBIN=$(command -v "$c"); break; }; done
fi
RUNTIME=venv
if [ -z "$PYBIN" ] || ! "$PYBIN" -c 'import ssl' >/dev/null 2>&1; then
  # no usable Python (missing ssl module, or none at all): fall back to Docker
  if command -v docker >/dev/null 2>&1; then RUNTIME=docker; else echo "ERROR: no Python with ssl and no docker"; exit 1; fi
fi
echo "$RUNTIME" > "$APP/runtime"
echo "runtime: $RUNTIME"

if [ "$RUNTIME" = "venv" ]; then
  echo "python: $PYBIN ($($PYBIN --version 2>&1))"
  if [ ! -x "$APP/venv/bin/python" ]; then
    "$PYBIN" -m venv "$APP/venv"
  fi
  "$APP/venv/bin/pip" install -q -i "$PYPI_MIRROR" --upgrade pip
else
  docker pull -q python:3.11-slim >/dev/null 2>&1 || true
fi

echo "== systemd =="
if [ "$RUNTIME" = "venv" ]; then
cat > /etc/systemd/system/xiaozhong.service <<EOF
[Unit]
Description=XiaoZhong DianPing API
After=network.target

[Service]
User=xiaozhong
Group=xiaozhong
WorkingDirectory=/opt/xiaozhong/app
EnvironmentFile=/opt/xiaozhong/.env
ExecStart=/opt/xiaozhong/venv/bin/uvicorn app.main:app --host 127.0.0.1 --port $PORT --workers 1 --proxy-headers --forwarded-allow-ips=127.0.0.1
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ProtectHome=true
ReadWritePaths=/opt/xiaozhong/data
UMask=022

[Install]
WantedBy=multi-user.target
EOF
else
cat > /etc/systemd/system/xiaozhong.service <<EOF
[Unit]
Description=XiaoZhong DianPing API (docker)
After=network.target docker.service
Requires=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/xiaozhong/app
ExecStart=/opt/xiaozhong/container.sh start
ExecStop=/opt/xiaozhong/container.sh stop
TimeoutStartSec=180

[Install]
WantedBy=multi-user.target
EOF
cat > "$APP/container.sh" <<'EOF'
#!/bin/bash
# start/stop the XiaoZhong container (image is built by release.sh)
APP=/opt/xiaozhong
PORT=$(cat $APP/port 2>/dev/null || echo 8010)
UID_GID=$(id -u xiaozhong):$(id -g xiaozhong)
case "${1:-}" in
  start)
    docker rm -f xiaozhong >/dev/null 2>&1 || true
    docker run -d --name xiaozhong --restart unless-stopped \
      --user "$UID_GID" -e HOME=/tmp \
      --env-file "$APP/.env" \
      -e XZ_DB_PATH=/data/xiaozhong.db -e XZ_MEDIA_ROOT=/data/media -e XZ_APK_ROOT=/data/apks \
      -v "$APP/data:/data" \
      -p 127.0.0.1:"$PORT":8000 \
      xz/xiaozhong:latest >/dev/null
    ;;
  stop) docker rm -f xiaozhong >/dev/null 2>&1 || true ;;
esac
EOF
chmod 755 "$APP/container.sh"
fi
echo "$PORT" > "$APP/port"
systemctl daemon-reload
systemctl enable xiaozhong >/dev/null

echo "== nginx =="
if [ -d /www/server/panel/vhost/nginx ] && [ -x /www/server/nginx/sbin/nginx ]; then
  # BaoTa layout
  NGINX_CONF=/www/server/panel/vhost/nginx/xiaozhong.conf
  NGINX_USER=$(grep -E '^\s*user\s' /www/server/nginx/conf/nginx.conf | awk '{print $2}' | tr -d ';' || true)
  NGINX_USER=${NGINX_USER:-www}
  ACME_ROOT=/www/wwwroot/letsencrypt
  reload_nginx() { /www/server/nginx/sbin/nginx -t >/dev/null && /www/server/nginx/sbin/nginx -s reload; }
else
  NGINX_CONF=/etc/nginx/conf.d/xiaozhong.conf
  NGINX_USER=$(grep -E '^\s*user\s' /etc/nginx/nginx.conf | awk '{print $2}' | tr -d ';' || true)
  NGINX_USER=${NGINX_USER:-nginx}
  ACME_ROOT=/var/www/letsencrypt
  reload_nginx() { nginx -t >/dev/null && systemctl reload nginx; }
fi
mkdir -p "$ACME_ROOT"
cat > "$NGINX_CONF" <<EOF
# XiaoZhong DianPing - $DOMAIN (managed by deploy/server/setup.sh; HTTPS added by https.sh)
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;
    client_max_body_size 256m;

    location ^~ /.well-known/acme-challenge/ {
        root $ACME_ROOT;
        default_type text/plain;
    }
    location /media/ {
        alias /opt/xiaozhong/data/media/;
        expires 7d;
        add_header Cache-Control "public";
        add_header X-Content-Type-Options nosniff;
    }
    location /apks/ {
        alias /opt/xiaozhong/data/apks/;
        types { application/vnd.android.package-archive apk; }
        default_type application/octet-stream;
        add_header Content-Disposition "attachment";
    }
    location / {
        proxy_pass http://127.0.0.1:$PORT;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 90s;
        proxy_send_timeout 90s;
    }
}
EOF
if [ -d /www/server/nginx ] && [ ! -x /usr/bin/nginx ]; then
  /www/server/nginx/sbin/nginx -t >/dev/null && /www/server/nginx/sbin/nginx -s reload
else
  nginx -t >/dev/null && reload_nginx
fi
echo "nginx user: $NGINX_USER, conf: $NGINX_CONF"

echo "== backups =="
cat > /etc/systemd/system/xz-backup.service <<EOF
[Unit]
Description=XiaoZhong backup (db + media + env)

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'cd /opt/xiaozhong && tar --exclude=data/apks -czf /var/backups/xiaozhong/xz-\$(date +%%Y%%m%%d-%%H%%M).tgz data .env && find /var/backups/xiaozhong -name "xz-*.tgz" -mtime +14 -delete'
EOF
cat > /etc/systemd/system/xz-backup.timer <<EOF
[Unit]
Description=Run XiaoZhong backup daily

[Timer]
OnCalendar=*-*-* 03:30:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable xz-backup.timer >/dev/null
systemctl start xz-backup.timer >/dev/null 2>&1 || true

echo "== .env =="
if [ ! -f "$APP/.env" ]; then
  SECRET=$($PYBIN -c 'import secrets;print(secrets.token_hex(32))')
  ADMINPW=$($PYBIN -c 'import secrets;print(secrets.token_urlsafe(12))')
  cat > "$APP/.env" <<EOF
XZ_ENV=production
XZ_SECRET_KEY=$SECRET
XZ_BASE_URL=https://$DOMAIN
XZ_DB_PATH=/opt/xiaozhong/data/xiaozhong.db
XZ_MEDIA_ROOT=/opt/xiaozhong/data/media
XZ_APK_ROOT=/opt/xiaozhong/data/apks
XZ_ADMIN_USERNAME=admin
XZ_ADMIN_PASSWORD=$ADMINPW
XZ_AI_API_KEY=
XZ_AI_MODEL=glm-4-flash
XZ_BAIDU_SERVER_AK=
EOF
  chown xiaozhong:xiaozhong "$APP/.env"
  chmod 600 "$APP/.env"
  echo "ADMIN_PASSWORD=$ADMINPW"
else
  echo "ADMIN_PASSWORD=(.env already exists, unchanged)"
fi
echo "== setup done =="
