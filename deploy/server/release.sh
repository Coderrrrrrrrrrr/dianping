#!/bin/bash
# Release: unpack the uploaded tarball, build/install, restart, health check. Supports venv and docker runtimes.
set -euo pipefail
APP=/opt/xiaozhong
PYPI_MIRROR=https://mirrors.aliyun.com/pypi/simple/
TGZ=/tmp/xz/xz-server.tgz
RUNTIME=$(cat "$APP/runtime" 2>/dev/null || echo venv)
PORT=$(cat "$APP/port" 2>/dev/null || echo 8000)

[ -f "$APP/.env" ] || { echo "ERROR: $APP/.env missing - run setup.sh first"; exit 1; }
[ -f "$TGZ" ] || { echo "ERROR: $TGZ missing - upload first"; exit 1; }

echo "== unpack (runtime: $RUNTIME, port: $PORT) =="
rm -rf "$APP/app.new" && mkdir -p "$APP/app.new"
tar -xzf "$TGZ" -C "$APP/app.new"
chown -R xiaozhong:xiaozhong "$APP/app.new"

if [ "$RUNTIME" = "docker" ]; then
  echo "== docker build =="
  docker build -q -t xz/xiaozhong:latest "$APP/app.new" | tail -1
  rm -rf "$APP/app.old"
  [ -d "$APP/app" ] && mv "$APP/app" "$APP/app.old"
  mv "$APP/app.new" "$APP/app"
  cp "$APP/container.sh" "$APP/app/container.sh" 2>/dev/null || true
  systemctl restart xiaozhong
else
  echo "== deps =="
  "$APP/venv/bin/pip" install -q -i "$PYPI_MIRROR" -r "$APP/app.new/requirements.txt"
  echo "== switch & restart =="
  rm -rf "$APP/app.old"
  [ -d "$APP/app" ] && mv "$APP/app" "$APP/app.old"
  mv "$APP/app.new" "$APP/app"
  systemctl restart xiaozhong
fi

echo "== health =="
ok=0
for i in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:$PORT/api/health" >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
if [ "$ok" = "1" ]; then
  echo "HEALTH_OK"
else
  echo "HEALTH_FAILED"; journalctl -u xiaozhong -n 30 --no-pager; docker logs --tail 40 xiaozhong 2>&1 || true; exit 1
fi
systemctl is-active xiaozhong
