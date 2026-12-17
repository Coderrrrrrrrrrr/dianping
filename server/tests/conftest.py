"""Runs before any test module is imported: isolate the app from the developer's .env (app.db builds its
engine at import time, so the environment must be set before the first `app.*` import)."""
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
os.environ.update(
    {
        "XZ_ENV": "development",
        "XZ_SECRET_KEY": "test-secret",
        "XZ_DB_PATH": str(ROOT / "data" / "test.db"),
        "XZ_MEDIA_ROOT": str(ROOT / "data" / "test-media"),
        "XZ_APK_ROOT": str(ROOT / "data" / "test-apks"),
        "XZ_ADMIN_USERNAME": "admin",
        "XZ_ADMIN_PASSWORD": "admin123456",
        "XZ_AI_MAX_ATTEMPTS": "1",
        "XZ_AI_POLL_SECONDS": "0.2",
        "XZ_DEVICE_GATE": "0",  # the device whitelist has its own module, which switches it on explicitly
    }
)
for p in (os.environ["XZ_DB_PATH"], os.environ["XZ_DB_PATH"] + "-wal", os.environ["XZ_DB_PATH"] + "-shm"):
    if Path(p).exists():
        Path(p).unlink()
