"""Probe which Zhipu-compatible endpoint accepts the configured API key (key is read from the local server.env copy)."""
import re
import sys
import time
from pathlib import Path

import httpx

env = Path(__file__).resolve().parents[1] / ".secret" / "server.env"
key = re.search(r"^XZ_AI_API_KEY=(.*)$", env.read_text(encoding="utf-8"), re.M).group(1).strip()
print("key length:", len(key), "shape ok:", bool(re.fullmatch(r"[0-9a-f]{32}\.[A-Za-z0-9]{16}", key)))

endpoints = [
    "https://open.bigmodel.cn/api/paas/v4",
    "https://api.z.ai/api/paas/v4",
    "https://open.bigmodel.cn/api/paas/v4/",
]
models = ["glm-4-flash", "glm-4.5-flash", "glm-4.6-flash", "glm-4.7-flash", "glm-4-flash-250414"]
for base in endpoints[:2]:
    for model in models:
        t = time.time()
        try:
            r = httpx.post(
                base.rstrip("/") + "/chat/completions",
                headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
                json={"model": model, "messages": [{"role": "user", "content": "回复数字1"}], "max_tokens": 5},
                timeout=30,
            )
            body = r.text[:160].replace("\n", " ")
            print(f"{base} {model}: {r.status_code} {body} ({time.time()-t:.1f}s)")
        except Exception as e:
            print(f"{base} {model}: ERR {type(e).__name__} ({time.time()-t:.1f}s)")
