"""Authentication and self-profile endpoints."""
import re
from datetime import datetime, timezone

from fastapi import APIRouter, File, HTTPException, Request, UploadFile, status
from pydantic import BaseModel, Field
from sqlalchemy import func
from sqlalchemy.orm import Session

from ..config import get_settings
from ..deps import CurrentUser, DbSession
from ..devices import bind_device, device_headers, enabled as device_gate
from ..models import RefreshToken, Review, User
from ..schemas import user_private
from ..security import (
    create_access_token,
    create_refresh_token,
    hash_password,
    hash_token,
    verify_password,
)
from ..storage import ImageError, delete_media, save_image

router = APIRouter(prefix="/api/auth", tags=["auth"])
USERNAME_RE = re.compile(r"^\w{3,20}$", re.U)


class RegisterIn(BaseModel):
    username: str = Field(min_length=3, max_length=20)
    password: str = Field(min_length=6, max_length=64)
    real_name: str = Field(min_length=1, max_length=40)
    phone: str | None = Field(default=None, max_length=30)
    wechat: str | None = Field(default=None, max_length=40)


class LoginIn(BaseModel):
    username: str
    password: str


class RefreshIn(BaseModel):
    refresh: str


class ChangePasswordIn(BaseModel):
    old_password: str
    new_password: str = Field(min_length=6, max_length=64)


class UpdateMeIn(BaseModel):
    nickname: str | None = Field(default=None, min_length=1, max_length=20)
    bio: str | None = Field(default=None, max_length=200)
    real_name: str | None = Field(default=None, min_length=1, max_length=40)
    phone: str | None = Field(default=None, max_length=30)
    wechat: str | None = Field(default=None, max_length=40)


def issue_tokens(db: Session, user: User) -> dict:
    refresh, exp = create_refresh_token(user.id)
    db.add(RefreshToken(user_id=user.id, token_hash=hash_token(refresh), expires_at=exp.replace(tzinfo=None)))
    db.commit()
    return {
        "access_token": create_access_token(user.id),
        "refresh_token": refresh,
        "token_type": "bearer",
        "user": user_private(user),
    }


def authenticate(db: Session, username: str, password: str) -> User | None:
    user = db.query(User).filter(func.lower(User.username) == username.strip().lower()).first()
    if user is None or not verify_password(password, user.password_hash):
        return None
    return user


def _clean(v: str | None) -> str | None:
    v = (v or "").strip()
    return v or None


@router.post("/register", status_code=status.HTTP_201_CREATED)
def register(body: RegisterIn, request: Request, db: DbSession):
    username = body.username.strip()
    if not USERNAME_RE.match(username):
        raise HTTPException(400, "用户名需为 3～20 个字母、数字、下划线或汉字")
    if db.query(User).filter(func.lower(User.username) == username.lower()).first():
        raise HTTPException(409, "这个用户名已经被占用了")
    user = User(
        username=username,
        password_hash=hash_password(body.password),
        nickname=username,
        real_name=body.real_name.strip(),
        phone=_clean(body.phone),
        wechat=_clean(body.wechat),
    )
    db.add(user)
    db.flush()
    if device_gate():
        bind_device(db, user, device_headers(request))  # the first login on a device is its whitelist request
    db.commit()
    db.refresh(user)
    return issue_tokens(db, user)


@router.post("/login")
def login(body: LoginIn, request: Request, db: DbSession):
    user = authenticate(db, body.username, body.password)
    if user is None:
        raise HTTPException(401, "用户名或密码不正确")
    if user.is_banned:
        raise HTTPException(403, "这个账号已被停用，请联系管理员")
    user.last_login_at = datetime.now(timezone.utc).replace(tzinfo=None)
    db.commit()
    if device_gate():
        bind_device(db, user, device_headers(request))  # 403 when this device belongs to another account
    return issue_tokens(db, user)


@router.post("/refresh")
def refresh(body: RefreshIn, request: Request, db: DbSession):
    rt = db.query(RefreshToken).filter(RefreshToken.token_hash == hash_token(body.refresh)).first()
    if rt is None or rt.revoked or rt.expires_at < datetime.utcnow():
        raise HTTPException(401, "登录已过期，请重新登录")
    rt.revoked = True
    user = db.get(User, rt.user_id)
    if user is None or user.is_banned:
        raise HTTPException(403, "账号不可用")
    if device_gate():
        bind_device(db, user, device_headers(request))
    return issue_tokens(db, user)


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(body: RefreshIn, db: DbSession):
    rt = db.query(RefreshToken).filter(RefreshToken.token_hash == hash_token(body.refresh)).first()
    if rt:
        rt.revoked = True
        db.commit()


@router.get("/me")
def me(user: CurrentUser):
    return user_private(user)


@router.put("/me")
def update_me(body: UpdateMeIn, user: CurrentUser, db: DbSession):
    if body.nickname is not None:
        user.nickname = body.nickname.strip()[:20]
    if body.bio is not None:
        user.bio = body.bio.strip()[:200]
    if body.real_name is not None:
        user.real_name = body.real_name.strip()[:40]
    if body.phone is not None:
        user.phone = _clean(body.phone)
    if body.wechat is not None:
        user.wechat = _clean(body.wechat)
    db.commit()
    return user_private(user)


@router.post("/avatar")
async def upload_avatar(user: CurrentUser, db: DbSession, file: UploadFile = File(...)):
    data = await file.read()
    try:
        img = save_image(data, "avatars", file.content_type)
    except ImageError as e:
        raise HTTPException(400, str(e)) from e
    delete_media(user.avatar)
    user.avatar = img["path"]
    db.commit()
    return user_private(user)


@router.post("/change-password", status_code=status.HTTP_204_NO_CONTENT)
def change_password(body: ChangePasswordIn, user: CurrentUser, db: DbSession):
    if not verify_password(body.old_password, user.password_hash):
        raise HTTPException(400, "当前密码不正确")
    user.password_hash = hash_password(body.new_password)
    # revoke all refresh tokens except we keep the client's current session via a fresh access token
    db.query(RefreshToken).filter(RefreshToken.user_id == user.id, RefreshToken.revoked.is_(False)).update({"revoked": True})
    db.commit()
