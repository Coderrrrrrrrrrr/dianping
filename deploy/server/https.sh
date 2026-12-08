#!/bin/bash
# Issue a Let's Encrypt certificate (webroot) for the domain and switch nginx to HTTPS.
# Safe to re-run. Requires: DNS pointing here, port 80 reachable, setup.sh already run.
set -euo pipefail
DOMAIN="${XZ_DOMAIN:-xz.justbuy.cloud}"
PORT="${XZ_PORT:-8010}"
EMAIL="${XZ_ACME_EMAIL:-admin@$DOMAIN}"

if [ -d /www/server/panel/vhost/nginx ] && [ -x /www/server/nginx/sbin/nginx ]; then
  NGINX_CONF=/www/server/panel/vhost/nginx/xiaozhong.conf
  ACME_ROOT=/www/wwwroot/letsencrypt
  NGINX_TEST="/www/server/nginx/sbin/nginx -t"
  NGINX_RELOAD="/www/server/nginx/sbin/nginx -s reload"
else
  NGINX_CONF=/etc/nginx/conf.d/xiaozhong.conf
  ACME_ROOT=/var/www/letsencrypt
  NGINX_TEST="nginx -t"
  NGINX_RELOAD="systemctl reload nginx"
fi

echo "== certbot =="
if [ ! -d "/etc/letsencrypt/live/$DOMAIN" ]; then
  certbot certonly --webroot -w "$ACME_ROOT" -d "$DOMAIN" -n --agree-tos -m "$EMAIL" --no-eff-email
else
  certbot certonly --webroot -w "$ACME_ROOT" -d "$DOMAIN" -n --keep-until-expiring
fi

echo "== switch nginx to https =="
cat > "$NGINX_CONF" <<EOF
# XiaoZhong DianPing - $DOMAIN (managed by deploy/server/https.sh)
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN;

    location ^~ /.well-known/acme-challenge/ {
        root $ACME_ROOT;
        default_type text/plain;
    }
    location / {
        return 301 https://\$host\$request_uri;
    }
}

server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name $DOMAIN;
    client_max_body_size 256m;

    ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;
    ssl_session_cache shared:SSL:10m;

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
$NGINX_TEST
$NGINX_RELOAD

echo "== auto-renew (cron, twice daily) =="
CRON_LINE='30 3,15 * * * certbot renew --quiet --deploy-hook "'"$NGINX_RELOAD"'" >> /var/log/xz-certbot.log 2>&1'
( crontab -l 2>/dev/null | grep -v 'xz-certbot' ; echo "$CRON_LINE" ) | crontab -
echo "HTTPS_DONE"
