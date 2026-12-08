"""Shared FastAPI dependencies."""
from typing import Annotated

from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from .db import get_db
from .models import User

bearer = HTTPBearer(auto_error=False)
DbSession = Annotated[Session, Depends(get_db)]


def _user_from_token(db: Session, token: str | None, expected_type: str) -> User | None:
    if not token:
        return None
    from .security import decode_token

    uid = decode_token(token, expected_type)
    if uid is None:
        return None
    user = db.get(User, uid)
    if user is None or user.is_banned:
        return None
    return user


def current_user(
    db: DbSession, creds: HTTPAuthorizationCredentials | None = Depends(bearer)
) -> User:
    user = _user_from_token(db, creds.credentials if creds else None, "access")
    if user is None:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="未登录或登录已过期")
    return user


def admin_user_from_cookie(db: Session, request: Request) -> User | None:
    token = request.cookies.get("xz_admin")
    return _user_from_token(db, token, "admin_session") if token else None


CurrentUser = Annotated[User, Depends(current_user)]


def optional_user(db: DbSession, creds: HTTPAuthorizationCredentials | None = Depends(bearer)) -> User | None:
    return _user_from_token(db, creds.credentials if creds else None, "access")


OptionalUser = Annotated[User | None, Depends(optional_user)]
