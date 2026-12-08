"""Password hashing (Argon2) and JWT helpers."""
import hashlib
import secrets
from datetime import datetime, timedelta, timezone

import jwt
from pwdlib import PasswordHash

from .config import get_settings

_pwd = PasswordHash.recommended()
ALGORITHM = "HS256"


def hash_password(password: str) -> str:
    return _pwd.hash(password)


def verify_password(password: str, password_hash: str) -> bool:
    return _pwd.verify(password, password_hash)


def _now() -> datetime:
    return datetime.now(timezone.utc)


def create_access_token(user_id: int) -> str:
    s = get_settings()
    exp = _now() + timedelta(days=s.access_token_days)
    return jwt.encode({"sub": str(user_id), "type": "access", "exp": exp}, s.secret_key, algorithm=ALGORITHM)


def create_refresh_token(user_id: int) -> tuple[str, datetime]:
    """Returns (raw_token, expires_at). Only a hash of the raw token is stored."""
    s = get_settings()
    exp = _now() + timedelta(days=s.refresh_token_days)
    raw = secrets.token_urlsafe(48)
    return raw, exp


def create_admin_session(user_id: int) -> str:
    s = get_settings()
    exp = _now() + timedelta(hours=12)
    return jwt.encode({"sub": str(user_id), "type": "admin_session", "exp": exp}, s.secret_key, algorithm=ALGORITHM)


def decode_token(token: str, expected_type: str) -> int | None:
    """Returns the user id or None if invalid/expired/wrong type."""
    s = get_settings()
    try:
        payload = jwt.decode(token, s.secret_key, algorithms=[ALGORITHM])
    except jwt.PyJWTError:
        return None
    if payload.get("type") != expected_type:
        return None
    try:
        return int(payload["sub"])
    except (KeyError, TypeError, ValueError):
        return None


def hash_token(raw: str) -> str:
    return hashlib.sha256(raw.encode()).hexdigest()


def random_filename(ext: str) -> str:
    return secrets.token_hex(16) + ext
