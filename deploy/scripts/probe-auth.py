import base64
import json
import time

import httpx

c = httpx.Client(base_url="https://xz.justbuy.cloud", timeout=60)
r = c.post("/api/auth/login", json={"username": "emutest", "password": "emutest123"})
print("login:", r.status_code)
tok = r.json()["access_token"]
parts = tok.split(".")
pad = lambda s: s + "=" * (-len(s) % 4)
payload = json.loads(base64.urlsafe_b64decode(pad(parts[1])))
print("payload:", payload, "now:", int(time.time()))
for path in ["/api/auth/me", "/api/notifications", "/api/me/favorites?kind=want", "/api/me/reviews"]:
    r = c.get(path, headers={"Authorization": f"Bearer {tok}"})
    print(path, r.status_code, r.text[:100])
print("server date:", c.get("/api/health").headers.get("date"))
