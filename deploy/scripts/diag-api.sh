#!/bin/bash
echo "=== recent API requests (status, path) ==="
docker logs --since 20m xiaozhong 2>&1 | grep -E 'HTTP/1.1" [0-9]{3}' | sed -E 's/.*"(GET|POST|PUT|DELETE) ([^ ]+) HTTP\/1.1" ([0-9]{3}).*/\3 \1 \2/' | sort | uniq -c | sort -rn | head -30
echo "=== AI job state ==="
docker exec -i xiaozhong python - <<'EOF'
import sqlite3
db = sqlite3.connect("/data/xiaozhong.db")
for row in db.execute("select id, status, attempts, substr(error,1,120) from ai_jobs order by id"):
    print(row)
for row in db.execute("select id, username, is_banned from users order by id"):
    print(row)
EOF
