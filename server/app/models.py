"""ORM models. JSON columns hold small dicts/lists (SQLite stores them as text)."""
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import JSON, Boolean, Float, ForeignKey, Integer, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from .db import Base


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class User(Base):
    __tablename__ = "users"

    id: Mapped[int] = mapped_column(primary_key=True)
    username: Mapped[str] = mapped_column(String(40), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(255))
    nickname: Mapped[str] = mapped_column(String(40))
    # private fields: visible to the user themself and to admins only
    real_name: Mapped[str] = mapped_column(String(40), default="")
    phone: Mapped[Optional[str]] = mapped_column(String(30), nullable=True)
    wechat: Mapped[Optional[str]] = mapped_column(String(40), nullable=True)
    avatar: Mapped[Optional[str]] = mapped_column(String(255), nullable=True)  # /media/...
    bio: Mapped[str] = mapped_column(String(200), default="")
    is_admin: Mapped[bool] = mapped_column(Boolean, default=False)
    is_banned: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)
    last_login_at: Mapped[Optional[datetime]] = mapped_column(nullable=True)
    # achievements (see achievements.py): cached totals, always recomputed from point_events
    points: Mapped[int] = mapped_column(Integer, default=0)
    board_points: Mapped[Optional[dict]] = mapped_column(JSON, nullable=True)  # {"food": 35, ...}
    badges: Mapped[Optional[list]] = mapped_column(JSON, nullable=True)  # [{"key": "pioneer", "at": ..., "note": ...}]

    reviews: Mapped[list["Review"]] = relationship(back_populates="author")


class Category(Base):
    __tablename__ = "categories"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(30), unique=True)
    emoji: Mapped[str] = mapped_column(String(8), default="📍")
    sort: Mapped[int] = mapped_column(Integer, default=0)
    dims: Mapped[list] = mapped_column(JSON, default=list)  # scoring dimension names
    # board this category belongs to (see groups.py); "" means "use the board's own value"
    group: Mapped[str] = mapped_column(String(20), default="life", index=True)
    color: Mapped[str] = mapped_column(String(9), default="")
    ai_hint: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(default=utcnow)

    shops: Mapped[list["Shop"]] = relationship(back_populates="category")


class Shop(Base):
    __tablename__ = "shops"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(80), index=True)
    category_id: Mapped[int] = mapped_column(ForeignKey("categories.id"))
    address: Mapped[str] = mapped_column(String(200), default="")
    city: Mapped[str] = mapped_column(String(40), default="", index=True)
    district: Mapped[str] = mapped_column(String(40), default="", index=True)
    lat: Mapped[float] = mapped_column(Float, default=0.0)
    lng: Mapped[float] = mapped_column(Float, default=0.0)
    baidu_uid: Mapped[Optional[str]] = mapped_column(String(64), unique=True, nullable=True)
    phone: Mapped[str] = mapped_column(String(40), default="")
    business_hours: Mapped[str] = mapped_column(String(80), default="")
    # public: everyone sees address and coordinates; private: only the user who added it does,
    # everyone else gets a city-level fuzzed copy (see privacy.py)
    visibility: Mapped[str] = mapped_column(String(10), default="public", index=True)  # public | private
    # board-specific fields declared in groups.py (e.g. source: products / stage / contact_wechat)
    meta: Mapped[Optional[dict]] = mapped_column(JSON, nullable=True)
    # AI aggregate (recomputed whenever a review's score changes)
    ai_score: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    ai_dims: Mapped[Optional[dict]] = mapped_column(JSON, nullable=True)
    profile_tags: Mapped[Optional[list]] = mapped_column(JSON, nullable=True)
    review_count: Mapped[int] = mapped_column(Integer, default=0)
    favorite_count: Mapped[int] = mapped_column(Integer, default=0)
    status: Mapped[str] = mapped_column(String(16), default="active")  # active | hidden
    merged_into_id: Mapped[Optional[int]] = mapped_column(ForeignKey("shops.id"), nullable=True)
    created_by: Mapped[Optional[int]] = mapped_column(ForeignKey("users.id"), nullable=True)
    # the admin took this place's points back (inaccurate position / duplicate): never award them again
    points_revoked: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(default=utcnow, onupdate=utcnow)

    category: Mapped["Category"] = relationship(back_populates="shops")
    photos: Mapped[list["ShopPhoto"]] = relationship(
        back_populates="shop", cascade="all, delete-orphan", order_by="ShopPhoto.sort"
    )
    reviews: Mapped[list["Review"]] = relationship(back_populates="shop")


class ShopPhoto(Base):
    __tablename__ = "shop_photos"

    id: Mapped[int] = mapped_column(primary_key=True)
    shop_id: Mapped[int] = mapped_column(ForeignKey("shops.id"), index=True)
    path: Mapped[str] = mapped_column(String(255))
    thumb: Mapped[str] = mapped_column(String(255))
    sort: Mapped[int] = mapped_column(Integer, default=0)

    shop: Mapped["Shop"] = relationship(back_populates="photos")


class Review(Base):
    __tablename__ = "reviews"

    id: Mapped[int] = mapped_column(primary_key=True)
    shop_id: Mapped[int] = mapped_column(ForeignKey("shops.id"), index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    content: Mapped[str] = mapped_column(Text, default="")
    price_per_person: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    # AI result
    ai_score: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    ai_dims: Mapped[Optional[dict]] = mapped_column(JSON, nullable=True)
    ai_tags: Mapped[Optional[list]] = mapped_column(JSON, nullable=True)
    ai_price: Mapped[Optional[float]] = mapped_column(Float, nullable=True)
    ai_flags: Mapped[Optional[list]] = mapped_column(JSON, nullable=True)
    ai_raw: Mapped[Optional[dict]] = mapped_column(JSON, nullable=True)
    ai_model: Mapped[Optional[str]] = mapped_column(String(60), nullable=True)
    ai_status: Mapped[str] = mapped_column(String(16), default="pending")  # pending | done | failed
    ai_error: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    ai_overridden: Mapped[bool] = mapped_column(Boolean, default=False)
    # counters / status
    like_count: Mapped[int] = mapped_column(Integer, default=0)
    comment_count: Mapped[int] = mapped_column(Integer, default=0)
    status: Mapped[str] = mapped_column(String(16), default="active")  # active | hidden | deleted
    created_at: Mapped[datetime] = mapped_column(default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(default=utcnow, onupdate=utcnow)

    shop: Mapped["Shop"] = relationship(back_populates="reviews")
    author: Mapped["User"] = relationship(back_populates="reviews")
    photos: Mapped[list["ReviewPhoto"]] = relationship(
        back_populates="review", cascade="all, delete-orphan", order_by="ReviewPhoto.sort"
    )


class ReviewPhoto(Base):
    __tablename__ = "review_photos"

    id: Mapped[int] = mapped_column(primary_key=True)
    review_id: Mapped[int] = mapped_column(ForeignKey("reviews.id"), index=True)
    path: Mapped[str] = mapped_column(String(255))
    thumb: Mapped[str] = mapped_column(String(255))
    sort: Mapped[int] = mapped_column(Integer, default=0)

    review: Mapped["Review"] = relationship(back_populates="photos")


class ReviewLike(Base):
    __tablename__ = "review_likes"
    __table_args__ = (UniqueConstraint("review_id", "user_id", name="uq_review_like"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    review_id: Mapped[int] = mapped_column(ForeignKey("reviews.id"), index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)


class ReviewComment(Base):
    __tablename__ = "review_comments"

    id: Mapped[int] = mapped_column(primary_key=True)
    review_id: Mapped[int] = mapped_column(ForeignKey("reviews.id"), index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    content: Mapped[str] = mapped_column(String(500))
    status: Mapped[str] = mapped_column(String(16), default="active")
    created_at: Mapped[datetime] = mapped_column(default=utcnow)

    author: Mapped["User"] = relationship()


class Favorite(Base):
    __tablename__ = "favorites"
    __table_args__ = (UniqueConstraint("user_id", "shop_id", name="uq_favorite_shop_user"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    shop_id: Mapped[int] = mapped_column(ForeignKey("shops.id"), index=True)
    kind: Mapped[str] = mapped_column(String(8), default="want")  # want | been
    created_at: Mapped[datetime] = mapped_column(default=utcnow)


class Notification(Base):
    __tablename__ = "notifications"

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)  # recipient
    # like | comment | achievement | badge  (the last two carry `text` and no review / actor)
    type: Mapped[str] = mapped_column(String(16))
    actor_user_id: Mapped[Optional[int]] = mapped_column(ForeignKey("users.id"), nullable=True)
    review_id: Mapped[Optional[int]] = mapped_column(ForeignKey("reviews.id"), nullable=True)
    comment_id: Mapped[Optional[int]] = mapped_column(nullable=True)
    text: Mapped[Optional[str]] = mapped_column(String(160), nullable=True)
    is_read: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)

    actor: Mapped[Optional["User"]] = relationship(foreign_keys=[actor_user_id])
    review: Mapped[Optional["Review"]] = relationship()


class PointEvent(Base):
    """One line of the points ledger. Every grant and every revocation is a row, so a user's total is
    always ``SUM(delta)`` and an award can be undone exactly when its reason disappears.
    """

    __tablename__ = "point_events"

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    delta: Mapped[int] = mapped_column(Integer)
    # place_new | place_commented | place_favorited | place_shared | comment_other | admin | revoked
    # (legacy, kept for the 2026-12-13 rules: place_meta | place_photos | first_review)
    reason: Mapped[str] = mapped_column(String(20))
    group: Mapped[str] = mapped_column(String(20), default="")  # board the points count towards ("" = none)
    shop_id: Mapped[Optional[int]] = mapped_column(nullable=True, index=True)
    review_id: Mapped[Optional[int]] = mapped_column(nullable=True, index=True)
    # machine key of a countable award ("fav:<user>:<kind>", "commenter:<user>", "share:<user>"); the points
    # of such an award are settled against SUM(delta) of the rows with the same key, so the key must not be
    # shown to users - ``note`` carries the readable text
    ref: Mapped[Optional[str]] = mapped_column(String(40), nullable=True)
    note: Mapped[str] = mapped_column(String(160), default="")
    created_at: Mapped[datetime] = mapped_column(default=utcnow)


class ShopShare(Base):
    """One row per (user, place) share reported by the app; feeds the creator's 被分享 points."""

    __tablename__ = "shop_shares"
    __table_args__ = (UniqueConstraint("user_id", "shop_id", name="uq_shop_share_user"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    shop_id: Mapped[int] = mapped_column(ForeignKey("shops.id"), index=True)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)


class Device(Base):
    """A whitelisted installation (DESIGN.md §13): bound to one real-name account, approved by an admin."""

    __tablename__ = "devices"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)  # installation id generated by the app
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    android_id: Mapped[Optional[str]] = mapped_column(String(64), nullable=True)
    model: Mapped[str] = mapped_column(String(80), default="")
    app_version: Mapped[str] = mapped_column(String(20), default="")
    status: Mapped[str] = mapped_column(String(12), default="pending", index=True)  # pending | approved | revoked
    created_at: Mapped[datetime] = mapped_column(default=utcnow)
    last_seen_at: Mapped[datetime | None] = mapped_column(nullable=True)
    approved_at: Mapped[datetime | None] = mapped_column(nullable=True)

    user: Mapped["User"] = relationship()


class AppMeta(Base):
    """Small key/value store for one-off facts written by migrations."""

    __tablename__ = "app_meta"

    key: Mapped[str] = mapped_column(String(60), primary_key=True)
    value: Mapped[str] = mapped_column(Text, default="")


class AIJob(Base):
    __tablename__ = "ai_jobs"

    id: Mapped[int] = mapped_column(primary_key=True)
    kind: Mapped[str] = mapped_column(String(20))  # score_review | profile_shop
    target_id: Mapped[int] = mapped_column(Integer)
    status: Mapped[str] = mapped_column(String(16), default="pending", index=True)  # pending|processing|done|failed
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    next_run_at: Mapped[Optional[datetime]] = mapped_column(nullable=True)
    error: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(default=utcnow, onupdate=utcnow)


class CityCenter(Base):
    """BD-09 centre of a city, used for map bubbles and for fuzzed private places.

    Never derived from private places: either built-in official coords or Baidu geocoding.
    """

    __tablename__ = "city_centers"

    city: Mapped[str] = mapped_column(String(40), primary_key=True)
    lat: Mapped[float] = mapped_column(Float)
    lng: Mapped[float] = mapped_column(Float)
    source: Mapped[str] = mapped_column(String(20), default="geocode")  # builtin | geocode
    updated_at: Mapped[datetime] = mapped_column(default=utcnow, onupdate=utcnow)


class SyncVersion(Base):
    """Monotonic revision counters so clients can check /api/sync/versions in ~200 bytes.

    Scopes: 'categories', 'group:<key>', 'cat:<id>'.
    """

    __tablename__ = "sync_versions"

    scope: Mapped[str] = mapped_column(String(40), primary_key=True)
    version: Mapped[int] = mapped_column(Integer, default=1)
    updated_at: Mapped[datetime] = mapped_column(default=utcnow, onupdate=utcnow)


class AppVersion(Base):
    __tablename__ = "app_versions"

    id: Mapped[int] = mapped_column(primary_key=True)
    version_name: Mapped[str] = mapped_column(String(30))
    version_code: Mapped[int] = mapped_column(Integer, index=True)
    apk_path: Mapped[str] = mapped_column(String(255))  # file name under apk_root
    size: Mapped[int] = mapped_column(Integer, default=0)
    sha256: Mapped[str] = mapped_column(String(64), default="")
    notes: Mapped[str] = mapped_column(Text, default="")
    is_latest: Mapped[bool] = mapped_column(Boolean, default=False)
    is_force: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    expires_at: Mapped[datetime] = mapped_column()
    revoked: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(default=utcnow)


class AISettings(Base):
    __tablename__ = "ai_settings"

    id: Mapped[int] = mapped_column(primary_key=True)
    rubric: Mapped[str] = mapped_column(Text)
    model: Mapped[str] = mapped_column(String(60))
    base_url: Mapped[str] = mapped_column(String(200))
    temperature: Mapped[float] = mapped_column(Float, default=0.2)
    updated_at: Mapped[datetime] = mapped_column(default=utcnow, onupdate=utcnow)
