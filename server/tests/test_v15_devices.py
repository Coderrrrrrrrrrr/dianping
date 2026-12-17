"""v1.5 device whitelist (DESIGN.md §13): one approved installation per account, one account per
installation, admin approval, migration of the accounts that existed at deployment time.

The gate is switched off for every other module (conftest sets XZ_DEVICE_GATE=0); here it is switched on.
Usernames are unique to this module; nothing is asserted about other users' data.
"""
from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from app.config import get_settings
from app.db import SessionLocal
from app.main import app
from app.models import AppMeta, User

A = {"X-Device-Id": "dev-a-111111111111", "X-Android-Id": "android-aaaa", "X-Device-Model": "Samsung SM-G9508", "X-App-Version": "1.5.0"}
B = {"X-Device-Id": "dev-b-222222222222", "X-Android-Id": "android-bbbb", "X-Device-Model": "Xiaomi 14", "X-App-Version": "1.5.0"}
C = {"X-Device-Id": "dev-c-333333333333", "X-Android-Id": "android-cccc", "X-Device-Model": "Pixel 8", "X-App-Version": "1.5.0"}
D = {"X-Device-Id": "dev-d-444444444444", "X-Android-Id": "android-dddd", "X-Device-Model": "Huawei P60", "X-App-Version": "1.5.0"}
E = {"X-Device-Id": "dev-e-555555555555", "X-Android-Id": "android-eeee", "X-Device-Model": "OnePlus 12", "X-App-Version": "1.5.0"}


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as c:
        yield c


@pytest.fixture
def gate(monkeypatch):
    monkeypatch.setattr(get_settings(), "device_gate", True)
    yield


def _register(client: TestClient, username: str, device: dict) -> dict:
    r = client.post("/api/auth/register", json={"username": username, "password": "secret123", "real_name": "设备测试"}, headers=device)
    assert r.status_code == 201, r.text
    j = r.json()
    return {"Authorization": f"Bearer {j['access_token']}", "refresh": j["refresh_token"], "id": j["user"]["id"]}


def _login(client: TestClient, username: str, device: dict):
    return client.post("/api/auth/login", json={"username": username, "password": "secret123"}, headers=device)


def _admin(client: TestClient) -> str:
    client.post("/admin/login", data={"username": "admin", "password": "admin123456"})
    return client.cookies.get("xz_csrf")


def test_whitelist_flow(client: TestClient, gate):
    # no login, no API: anonymous reads are refused
    assert client.get("/api/shops").status_code == 401 and client.get("/api/shops").json()["detail"]["code"] == "LOGIN_REQUIRED"
    # the update check and the health check stay open (a device that is not yet allowed must be able to update)
    assert client.get("/api/health").status_code == 200 and client.get("/api/app/latest", params={"version_code": 0}).status_code == 200

    # a login without a device id is an old app: refused with a message that says so
    r = client.post("/api/auth/register", json={"username": "dev_noid", "password": "secret123", "real_name": "无设备"})
    assert r.status_code == 403 and r.json()["detail"]["code"] == "DEVICE_REQUIRED" and "更新" in r.json()["detail"]["message"]

    u = _register(client, "dev_user", A)
    # registered on a new device: allowed to log in, but nothing else until an admin approves
    r = client.get("/api/shops", headers={"Authorization": u["Authorization"], **A})
    assert r.status_code == 403 and r.json()["detail"]["code"] == "DEVICE_PENDING"
    assert client.get("/api/me/achievements", headers={"Authorization": u["Authorization"], **A}).status_code == 403
    # a valid login from an app that sends no device id is refused as well
    r = client.get("/api/shops", headers={"Authorization": u["Authorization"]})
    assert r.status_code == 403 and r.json()["detail"]["code"] == "DEVICE_REQUIRED"

    csrf = _admin(client)
    page = client.get("/admin/devices").text
    assert "Samsung SM-G9508" in page and "待批准" in page and "设备测试" in page
    assert "待批准设备" in client.get("/admin").text

    # approval opens the API
    r = client.post("/admin/devices/dev-a-111111111111/approve", data={"csrf": csrf}, follow_redirects=True)
    assert r.status_code == 200 and "已批准 Samsung SM-G9508" in r.text
    ok = {"Authorization": u["Authorization"], **A}
    assert client.get("/api/shops", headers=ok).status_code == 200
    assert client.get("/api/me/achievements", headers=ok).status_code == 200

    # the same account on a second device: pending, and the first device keeps working
    r = _login(client, "dev_user", B)
    assert r.status_code == 200
    ub = r.json()
    assert client.get("/api/shops", headers={"Authorization": f"Bearer {ub['access_token']}", **B}).json()["detail"]["code"] == "DEVICE_PENDING"
    assert client.get("/api/shops", headers=ok).status_code == 200

    # approving the second device unbinds the first (one device per account)
    r = client.post("/admin/devices/dev-b-222222222222/approve", data={"csrf": csrf}, follow_redirects=True)
    assert "同时解绑了原来的 1 台设备" in r.text
    assert client.get("/api/shops", headers=ok).status_code == 403 and client.get("/api/shops", headers=ok).json()["detail"]["code"] == "DEVICE_REVOKED"
    okb = {"Authorization": f"Bearer {ub['access_token']}", **B}
    assert client.get("/api/shops", headers=okb).status_code == 200

    # another account cannot log in on a device that belongs to somebody else
    r = client.post("/api/auth/register", json={"username": "dev_other", "password": "secret123", "real_name": "另一个人"}, headers=B)
    assert r.status_code == 403 and r.json()["detail"]["code"] == "DEVICE_BOUND"
    # a session of another account presented on the bound device is refused too
    v = _register(client, "dev_other", C)
    assert client.get("/api/shops", headers={"Authorization": v["Authorization"], **B}).status_code == 403
    assert client.get("/api/shops", headers={"Authorization": v["Authorization"], **C}).status_code == 403  # pending

    # unbind: the device is locked out until it is approved again
    client.post("/admin/devices/dev-b-222222222222/revoke", data={"csrf": csrf})
    assert client.get("/api/shops", headers=okb).json()["detail"]["code"] == "DEVICE_REVOKED"
    client.post("/admin/devices/dev-b-222222222222/approve", data={"csrf": csrf})
    assert client.get("/api/shops", headers=okb).status_code == 200

    # refresh works on a bound device and is refused for an old app
    r = client.post("/api/auth/refresh", json={"refresh": ub["refresh_token"]}, headers=B)
    assert r.status_code == 200
    # the same, fresh, refresh token presented by an app that sends no device id
    assert client.post("/api/auth/refresh", json={"refresh": r.json()["refresh_token"]}).status_code == 403
    assert client.post("/api/auth/login", json={"username": "dev_user", "password": "secret123"}).status_code == 403


def test_accounts_existing_at_deployment_are_approved_once(client: TestClient, gate):
    """A user that existed before the whitelist was deployed gets their first device approved without an
    admin; the next device of the same account needs approval like anybody else's."""
    with SessionLocal() as db:
        legacy = User(username="dev_legacy", password_hash="x", nickname="老用户", real_name="部署前的用户")
        db.add(legacy)
        db.flush()
        db.get(AppMeta, "device_migration_max_user_id").value = str(legacy.id)  # the migration wrote it at startup
        db.commit()
        legacy_id = legacy.id
    # the dummy password hash cannot be verified, so issue a session directly and use it on a new device
    from app.security import create_access_token

    token = {"Authorization": f"Bearer {create_access_token(legacy_id)}"}
    r = client.get("/api/shops", headers={**token, **D})
    assert r.status_code == 200, r.text  # first device of an old account: approved on sight
    with SessionLocal() as db:
        from app.models import Device

        dev = db.get(Device, D["X-Device-Id"])
        assert dev.status == "approved" and dev.user_id == legacy_id and dev.android_id == "android-dddd" and dev.model == "Huawei P60"
        dev_id = dev.id
    page = client.get("/admin/devices?status=approved").text
    assert dev_id[:12] in page and "部署前的用户" in page
    # a second device of the same account is not covered by the migration
    assert client.get("/api/shops", headers={**token, **C}).status_code == 403
    # an account created after the deployment gets no automatic approval either
    with SessionLocal() as db:
        later = User(username="dev_later", password_hash="x", nickname="新用户", real_name="部署后的用户")
        db.add(later)
        db.commit()
        later_id = later.id
    tok2 = {"Authorization": f"Bearer {create_access_token(later_id)}"}
    r = client.get("/api/shops", headers={**tok2, **E})
    assert r.status_code == 403 and r.json()["detail"]["code"] == "DEVICE_PENDING"


def test_gate_off_leaves_everything_open(client: TestClient):
    """The emergency switch: with the gate off, the API behaves as before (no device headers needed)."""
    r = client.post("/api/auth/register", json={"username": "dev_open", "password": "secret123", "real_name": "开关关闭"})
    assert r.status_code == 201
    h = {"Authorization": f"Bearer {r.json()['access_token']}"}
    assert client.get("/api/shops", headers=h).status_code == 200
