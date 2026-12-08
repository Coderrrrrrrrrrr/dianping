"""App update check (APK distribution outside any store)."""
from fastapi import APIRouter

from ..config import get_settings
from ..deps import DbSession
from ..models import AppVersion
from ..schemas import app_version

router = APIRouter(prefix="/api/app", tags=["app"])


@router.get("/latest")
def check_update(db: DbSession, platform: str = "android", version_code: int = 0):
    _ = platform
    v = db.query(AppVersion).filter(AppVersion.is_latest.is_(True)).order_by(AppVersion.version_code.desc()).first()
    if v is None:
        return {"update_available": False, "latest": None}
    latest = app_version(v, get_settings().base_url)
    return {"update_available": v.version_code > version_code, "latest": latest}
