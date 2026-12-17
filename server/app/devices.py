"""Device whitelist (DESIGN.md §13): one approved installation per account, one account per installation.

Every request from the app carries ``X-Device-Id`` (an installation id the app generates and keeps in
encrypted storage) plus ``X-Android-Id`` / ``X-Device-Model`` / ``X-App-Version`` for the admin to recognise it.

* Login / register on a device never seen before records it as ``pending`` and binds it to the account.
* ``gate`` refuses every non-exempt API call unless the device is bound to the caller and ``approved``.
* Approving a device revokes the account's previous one (one device per account).
* Accounts that existed when the whitelist was deployed get their first device approved automatically
  (``app_meta.device_migration_max_user_id``, written once by the migration).

``XZ_DEVICE_GATE=0`` switches the whole mechanism off (tests, and an emergency rollback without a redeploy).
"""
from __future__ import annotations

import re
from datetime import datetime, timedelta, timezone

from fastapi import HTTPException, Request
from fastapi.responses import JSONResponse
from sqlalchemy.orm import Session

from .config import get_settings
from .models import AppMeta, Device, User

DEVICE_ID_RE = re.compile(r"^[A-Za-z0-9_-]{8,64}$")
MIGRATION_KEY = "device_migration_max_user_id"
# update check and package download must work on a device that is not (yet) allowed to do anything else
EXEMPT = ("/api/health", "/api/app/", "/api/auth/login", "/api/auth/register", "/api/auth/refresh", "/api/auth/logout")
_SEEN_EVERY = timedelta(minutes=5)


class DeviceError(HTTPException):
    """403 with a machine-readable ``detail.code`` the app reacts to (raised in endpoints and in the gate)."""

    def __init__(self, code: str, message: str):
        super().__init__(status_code=403, detail={"code": code, "message": message})
        self.code = code
        self.message = message

    def response(self) -> JSONResponse:
        return JSONResponse(status_code=403, content={"detail": self.detail})


def enabled() -> bool:
    return bool(get_settings().device_gate)


def device_headers(request: Request) -> dict:
    return {
        "id": (request.headers.get("x-device-id") or "").strip(),
        "android_id": (request.headers.get("x-android-id") or "").strip()[:64] or None,
        "model": (request.headers.get("x-device-model") or "").strip()[:80],
        "app_version": (request.headers.get("x-app-version") or "").strip()[:20],
    }


def is_exempt(path: str) -> bool:
    return path.startswith(EXEMPT) or path in ("/api/docs", "/api/openapi.json")


def migration_max_user_id(db: Session) -> int:
    try:
        row = db.get(AppMeta, MIGRATION_KEY)
        return int(row.value) if row and row.value else 0
    except (TypeError, ValueError):
        return 0


def _now() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)


def bind_device(db: Session, user: User, hdr: dict) -> Device:
    """Makes sure the installation is known and bound to ``user``. At login / register this creates the
    pending request; on later calls it only refreshes what is known about the device."""
    did = hdr["id"]
    if not did:
        raise DeviceError("DEVICE_REQUIRED", "请把小众点评更新到最新版本后再登录")
    if not DEVICE_ID_RE.match(did):
        raise DeviceError("DEVICE_REQUIRED", "设备标识无效，请卸载后重新安装小众点评")
    dev = db.get(Device, did)
    if dev is not None and dev.user_id != user.id:
        raise DeviceError("DEVICE_BOUND", "这台设备已绑定其他账号，不能切换；如需换人使用请联系管理员解绑")
    now = _now()
    if dev is None:
        first_ever = db.query(Device.id).filter(Device.user_id == user.id).first() is None
        legacy = first_ever and user.id <= migration_max_user_id(db)
        dev = Device(
            id=did,
            user_id=user.id,
            android_id=hdr["android_id"],
            model=hdr["model"],
            app_version=hdr["app_version"],
            status="approved" if legacy else "pending",
            approved_at=now if legacy else None,
        )
        db.add(dev)
    else:
        # the same installation id reporting another android id is a backup restore or a clone: re-approve
        if dev.status == "approved" and dev.android_id and hdr["android_id"] and hdr["android_id"] != dev.android_id:
            dev.status = "pending"
            dev.approved_at = None
        if hdr["android_id"]:
            dev.android_id = hdr["android_id"]
        if hdr["model"]:
            dev.model = hdr["model"]
        if hdr["app_version"]:
            dev.app_version = hdr["app_version"]
    dev.last_seen_at = now
    db.flush()
    return dev


def check_device(db: Session, user: User, request: Request) -> Device:
    """Gate for an authenticated call: the device must be this account's approved one."""
    hdr = device_headers(request)
    if not hdr["id"]:
        raise DeviceError("DEVICE_REQUIRED", "请把小众点评更新到最新版本")
    dev = db.get(Device, hdr["id"])
    if dev is not None and dev.user_id != user.id:
        raise DeviceError("DEVICE_BOUND", "这台设备已绑定其他账号，不能切换；如需换人使用请联系管理员解绑")
    if dev is None:
        dev = bind_device(db, user, hdr)
    if dev.status == "pending":
        raise DeviceError("DEVICE_PENDING", "这台设备还没被管理员批准，批准后即可使用")
    if dev.status != "approved":
        raise DeviceError("DEVICE_REVOKED", "这台设备已被管理员解绑，请联系管理员")
    now = _now()
    if dev.last_seen_at is None or now - dev.last_seen_at > _SEEN_EVERY:
        dev.last_seen_at = now
        bind_device(db, user, hdr)
    return dev


def approve_device(db: Session, dev: Device) -> int:
    """Approves ``dev`` and revokes the account's other devices (one device per account). Returns how many."""
    now = _now()
    others = db.query(Device).filter(Device.user_id == dev.user_id, Device.id != dev.id, Device.status == "approved").all()
    for o in others:
        o.status = "revoked"
    dev.status = "approved"
    dev.approved_at = now
    db.flush()
    # The revoked devices need no token cleanup: the gate checks the device on every call, so a session that
    # was issued there is worthless from now on.
    return len(others)


async def gate(request: Request, call_next):
    """``/api/*`` is off limits without a valid login on an approved device (anti-crawl)."""
    path = request.url.path
    if not enabled() or not path.startswith("/api/") or is_exempt(path):
        return await call_next(request)
    from .db import SessionLocal
    from .deps import _user_from_token

    auth = request.headers.get("authorization") or ""
    if not auth.lower().startswith("bearer "):
        return JSONResponse(status_code=401, content={"detail": {"code": "LOGIN_REQUIRED", "message": "请先登录"}})
    db = SessionLocal()
    try:
        user = _user_from_token(db, auth.split(None, 1)[1], "access")
        if user is None:
            return JSONResponse(status_code=401, content={"detail": {"code": "LOGIN_REQUIRED", "message": "未登录或登录已过期"}})
        check_device(db, user, request)
        db.commit()
    except DeviceError as e:
        return e.response()
    finally:
        db.close()
    return await call_next(request)
