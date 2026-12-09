#!/bin/bash
echo "=== ai jobs (sqlite via container) ==="
docker exec xiaozhong python - <<'EOF'
import sqlite3
db = sqlite3.connect("/data/xiaozhong.db")
for row in db.execute("select id, kind, target_id, status, attempts, next_run_at, substr(error,1,300) from ai_jobs order by id desc limit 8"):
    print(row)
print("--- ai_settings ---")
for row in db.execute("select model, base_url, temperature from ai_settings"):
    print(row)
print("--- reviews ---")
for row in db.execute("select id, shop_id, ai_status, ai_score, substr(ai_error,1,200) from reviews order by id"):
    print(row)
EOF
echo "=== container log (non-request lines) ==="
docker logs --tail 200 xiaozhong 2>&1 | grep -v -E 'GET /api|POST /api|HTTP/1.1' | tail -30
echo "=== AI env (masked) ==="
grep -E '^XZ_AI' /opt/xiaozhong/.env | sed -E 's/(KEY=)(.{8}).*/\1\2****/'
echo "=== outbound test from container ==="
docker exec xiaozhong python - <<'EOF'
import httpx, time
t=time.time()
try:
    r = httpx.get("https://open.bigmodel.cn/", timeout=15)
    print("bigmodel reachable:", r.status_code, f"{time.time()-t:.1f}s")
except Exception as e:
    print("bigmodel error:", type(e).__name__, str(e)[:200])
EOF
