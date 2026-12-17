"""Web admin (cookie session, server-rendered with Jinja2). Only reachable by admins."""
import base64
import hashlib
import json
import secrets
import shutil
from pathlib import Path

from fastapi import APIRouter, Depends, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, RedirectResponse
from fastapi.templating import Jinja2Templates
from sqlalchemy import func, or_
from sqlalchemy.orm import joinedload

from ..achievements import adjust, revoke_place_bonus, revoke_review, revoke_shop, settle_comment, settle_favorite
from ..devices import approve_device
from ..ai.profile import recompute_shop
from ..ai.scoring import DEFAULT_RUBRIC
from ..ai.worker import enqueue, wake
from ..config import get_settings
from ..db import get_db
from ..deps import admin_user_from_cookie
from ..groups import GROUP_ORDER, GROUPS, clean_meta, group_of, group_order_key
from ..models import (
    AIJob,
    AISettings,
    AppVersion,
    Category,
    Device,
    Favorite,
    Notification,
    PointEvent,
    RefreshToken,
    Review,
    ReviewComment,
    ReviewLike,
    ReviewPhoto,
    Shop,
    ShopPhoto,
    ShopShare,
    User,
)
from ..schemas import user_admin
from ..security import create_admin_session, decode_token, hash_password, random_filename, verify_password
from ..storage import delete_media
from ..sync_state import bump_categories, bump_category_data

router = APIRouter(prefix="/admin", tags=["admin"])
templates = Jinja2Templates(directory=str(Path(__file__).parent / "templates"))
router.mount("/static", __import__("fastapi").staticfiles.StaticFiles(directory=str(Path(__file__).parent / "static")), name="admin_static")


# ---------------- helpers ----------------

def _csrf_token(request: Request) -> str:
    tok = request.cookies.get("xz_csrf")
    if not tok:
        tok = secrets.token_urlsafe(24)
    return tok


def _set_csrf(response, token: str) -> None:
    response.set_cookie("xz_csrf", token, httponly=True, samesite="lax", max_age=3600 * 12, secure=not get_settings().is_dev)


def _flash(response, message: str, kind: str = "ok") -> None:
    payload = base64.b64encode(json.dumps({"m": message, "k": kind}, ensure_ascii=False).encode()).decode()
    response.set_cookie("xz_flash", payload, httponly=True, samesite="lax", max_age=60, secure=not get_settings().is_dev)


def _pop_flash(request: Request):
    raw = request.cookies.get("xz_flash")
    if not raw:
        return None
    try:
        return json.loads(base64.b64decode(raw).decode())
    except Exception:  # noqa: BLE001
        return None


def _render(request: Request, template: str, context: dict, status_code: int = 200):
    admin = admin_user_from_cookie(next(get_db()), request)
    ctx = {"admin": admin, "flash": _pop_flash(request), "csrf": _csrf_token(request), "base_url": get_settings().base_url}
    ctx.update(context)
    resp = templates.TemplateResponse(request, template, ctx, status_code=status_code)
    _set_csrf(resp, ctx["csrf"])
    return resp


def require_admin(request: Request):
    admin = admin_user_from_cookie(next(get_db()), request)
    if admin is None:
        if request.method == "GET":
            raise HTTPException(302, headers={"Location": "/admin/login"})
        raise HTTPException(403, "需要管理员登录")
    return admin


def check_csrf(request: Request):
    form = getattr(request, "_form", None)
    token = request.cookies.get("xz_csrf")
    if not token or not form or form.get("csrf") != token:
        raise HTTPException(403, "表单已过期，请刷新页面后重试")


def redirect(path: str, message: str | None = None, kind: str = "ok") -> RedirectResponse:
    resp = RedirectResponse(path, status_code=303)
    if message:
        _flash(resp, message, kind)
    return resp


# ---------------- login ----------------

@router.get("/login", response_class=HTMLResponse)
def login_page(request: Request):
    if admin_user_from_cookie(next(get_db()), request):
        return RedirectResponse("/admin", status_code=302)
    return _render(request, "login.html", {"error": None})


@router.post("/login")
async def login_submit(request: Request):
    form = await request.form()
    db = next(get_db())
    user = db.query(User).filter(func.lower(User.username) == str(form.get("username", "")).strip().lower()).first()
    if user is None or not user.is_admin or user.is_banned or not verify_password(str(form.get("password", "")), user.password_hash):
        return _render(request, "login.html", {"error": "用户名或密码不正确，或者这个账号不是管理员"}, status_code=401)
    resp = RedirectResponse("/admin", status_code=303)
    resp.set_cookie("xz_admin", create_admin_session(user.id), httponly=True, samesite="lax", max_age=3600 * 12, secure=not get_settings().is_dev)
    return resp


@router.post("/logout")
async def logout(request: Request):
    resp = RedirectResponse("/admin/login", status_code=303)
    resp.delete_cookie("xz_admin")
    return resp


# ---------------- dashboard ----------------

def _dir_bytes_and_count(root: Path) -> tuple[int, int]:
    total = 0
    count = 0
    if not root.exists():
        return 0, 0
    for p in root.rglob("*"):
        if p.is_file():
            count += 1
            try:
                total += p.stat().st_size
            except OSError:
                pass
    return total, count


def _storage_stats(db) -> dict:
    s = get_settings()
    db_file = Path(s.db_path)
    db_bytes = 0
    for suffix in ("", "-wal", "-shm"):
        p = Path(str(db_file) + suffix)
        if p.exists():
            try:
                db_bytes += p.stat().st_size
            except OSError:
                pass
    media_bytes, media_files = _dir_bytes_and_count(Path(s.media_root))
    apk_bytes, apk_files = _dir_bytes_and_count(Path(s.apk_root))
    target = db_file.parent if db_file.parent.exists() else Path(".")
    try:
        usage = shutil.disk_usage(target)
        disk_free_gb = round(usage.free / (1024**3), 2)
        disk_total_gb = round(usage.total / (1024**3), 1)
        disk_used_pct = round((usage.used / usage.total) * 100, 1) if usage.total else 0.0
    except OSError:
        disk_free_gb, disk_total_gb, disk_used_pct = 0.0, 0.0, 0.0
    return {
        "disk_free_gb": disk_free_gb,
        "disk_total_gb": disk_total_gb,
        "disk_used_pct": disk_used_pct,
        "disk_low": disk_free_gb < 2.0,
        "db_kb": round(db_bytes / 1024, 1),
        "media_mb": round(media_bytes / (1024**2), 2),
        "media_files": media_files,
        "apk_mb": round(apk_bytes / (1024**2), 1),
        "apk_files": apk_files,
        "photos_rows": (db.query(func.count(ShopPhoto.id)).scalar() or 0) + (db.query(func.count(ReviewPhoto.id)).scalar() or 0),
        "private_shops": db.query(func.count(Shop.id)).filter(Shop.status == "active", Shop.visibility == "private").scalar() or 0,
    }


@router.get("", response_class=HTMLResponse)
@router.get("/", response_class=HTMLResponse)
def dashboard(request: Request, _=Depends(require_admin)):
    db = next(get_db())
    counts = {
        "users": db.query(func.count(User.id)).scalar(),
        "shops": db.query(func.count(Shop.id)).filter(Shop.status == "active").scalar(),
        "reviews": db.query(func.count(Review.id)).filter(Review.status == "active").scalar(),
        "pending_jobs": db.query(func.count(AIJob.id)).filter(AIJob.status.in_(["pending", "processing"])).scalar(),
        "pending_devices": db.query(func.count(Device.id)).filter(Device.status == "pending").scalar() or 0,
        "failed_jobs": db.query(func.count(AIJob.id)).filter(AIJob.status == "failed").scalar(),
    }
    latest = db.query(AppVersion).filter(AppVersion.is_latest.is_(True)).order_by(AppVersion.version_code.desc()).first()
    recent_reviews = db.query(Review).options(joinedload(Review.author), joinedload(Review.shop)).order_by(Review.created_at.desc()).limit(8).all()
    storage = _storage_stats(db)
    return _render(request, "dashboard.html", {"counts": counts, "latest": latest, "recent_reviews": recent_reviews, "storage": storage})


# ---------------- users ----------------

@router.get("/users", response_class=HTMLResponse)
def users_page(request: Request, _=Depends(require_admin), q: str | None = None):
    db = next(get_db())
    query = db.query(User)
    if q:
        like = f"%{q.strip()}%"
        query = query.filter(or_(User.username.like(like), User.nickname.like(like), User.real_name.like(like), User.phone.like(like), User.wechat.like(like)))
    users = query.order_by(User.created_at.desc()).all()
    rc = dict(db.query(Review.user_id, func.count(Review.id)).filter(Review.status == "active").group_by(Review.user_id).all())
    fc = dict(db.query(Favorite.user_id, func.count(Favorite.id)).group_by(Favorite.user_id).all())
    rows = [user_admin(u, rc.get(u.id, 0), fc.get(u.id, 0)) for u in users]
    return _render(request, "users.html", {"rows": rows, "q": q or ""})


@router.post("/users/{user_id}/ban")
async def user_ban(request: Request, user_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    u = db.get(User, user_id)
    if u is None:
        return redirect("/admin/users", "用户不存在", "err")
    u.is_banned = not u.is_banned
    db.commit()
    return redirect("/admin/users", f"已{'解封' if not u.is_banned else '封禁'} {u.username}")


@router.post("/users/{user_id}/reset-password")
async def user_reset_password(request: Request, user_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    u = db.get(User, user_id)
    if u is None:
        return redirect("/admin/users", "用户不存在", "err")
    new = secrets.token_urlsafe(8)
    u.password_hash = hash_password(new)
    db.commit()
    return redirect("/admin/users", f"已为 {u.username} 重置密码，临时密码：{new}（请尽快告诉对方修改）")


@router.post("/users/{user_id}/delete")
async def user_delete(request: Request, user_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    u = db.get(User, user_id)
    if u is None:
        return redirect("/admin/users", "用户不存在", "err")
    if u.is_admin and db.query(func.count(User.id)).filter(User.is_admin.is_(True)).scalar() <= 1:
        return redirect("/admin/users", "不能删除最后一个管理员", "err")
    shop_ids = {r.shop_id for r in db.query(Review).filter(Review.user_id == user_id).all()}
    for r in db.query(ReviewPhoto).join(Review, Review.id == ReviewPhoto.review_id).filter(Review.user_id == user_id).all():
        delete_media(r.path)
    db.query(ReviewLike).filter(ReviewLike.user_id == user_id).delete()
    db.query(Notification).filter(or_(Notification.user_id == user_id, Notification.actor_user_id == user_id)).delete()
    db.query(ReviewComment).filter(ReviewComment.user_id == user_id).delete()
    db.query(RefreshToken).filter(RefreshToken.user_id == user_id).delete()
    db.query(Device).filter(Device.user_id == user_id).delete()
    db.query(ShopShare).filter(ShopShare.user_id == user_id).delete()
    db.query(Favorite).filter(Favorite.user_id == user_id).delete()
    db.query(Review).filter(Review.user_id == user_id).delete()
    db.query(PointEvent).filter(PointEvent.user_id == user_id).delete()  # the points ledger goes with the account
    # shops the user created stay, but no longer point at the account
    db.query(Shop).filter(Shop.created_by == user_id).update({"created_by": None})
    delete_media(u.avatar)
    db.delete(u)
    db.commit()
    for sid in shop_ids:
        recompute_shop(db, sid)
    return redirect("/admin/users", f"已删除用户 {u.username}")


@router.post("/users/{user_id}/points")
async def user_points(request: Request, user_id: int, _=Depends(require_admin)):
    """Manual correction of a user's points (kept as a ledger line so it can be traced)."""
    await _check(request)
    db = next(get_db())
    u = db.get(User, user_id)
    if u is None:
        return redirect("/admin/users", "用户不存在", "err")
    f = request._form  # type: ignore[attr-defined]
    try:
        delta = int(str(f.get("delta") or "").replace("+", "").strip())
    except ValueError:
        return redirect("/admin/users", "积分必须是整数（可带负号）", "err")
    if delta == 0:
        return redirect("/admin/users", "积分变动不能为 0", "err")
    if abs(delta) > 10000:
        return redirect("/admin/users", "单次调整不能超过 10000 分", "err")
    note = str(f.get("note") or "").strip()[:80] or "管理员调整"
    adjust(db, u, delta, note)
    db.commit()
    verb = "增加" if delta > 0 else "扣除"
    return redirect("/admin/users", f"已为 {u.username} {verb} {abs(delta)} 分（{note}），当前 {u.points} 分")


async def _check(request: Request) -> None:
    require_admin(request)
    form = await request.form()
    request._form = form  # type: ignore[attr-defined]
    check_csrf(request)


# ---------------- devices (whitelist, DESIGN.md §13) ----------------


@router.get("/devices", response_class=HTMLResponse)
def devices_page(request: Request, _=Depends(require_admin), status: str | None = None):
    db = next(get_db())
    q = db.query(Device).options(joinedload(Device.user))
    if status in ("pending", "approved", "revoked"):
        q = q.filter(Device.status == status)
    order = {"pending": 0, "approved": 1, "revoked": 2}
    devices = sorted(q.all(), key=lambda d: (order.get(d.status, 9), -(d.last_seen_at or d.created_at).timestamp() if (d.last_seen_at or d.created_at) else 0))

    def when(dt) -> str:
        return dt.strftime("%Y-%m-%d %H:%M") if dt else "—"

    rows = [
        {
            "id": d.id,
            "model": d.model or "未知机型",
            "android_id": d.android_id or "",
            "app_version": d.app_version or "—",
            "status": d.status,
            "created": when(d.created_at),
            "seen": when(d.last_seen_at),
            "user": {"real_name": d.user.real_name if d.user else "", "username": d.user.username if d.user else "", "id": d.user.id if d.user else 0},
        }
        for d in devices
    ]
    return _render(request, "devices.html", {"rows": rows, "status": status or "", "pending": db.query(func.count(Device.id)).filter(Device.status == "pending").scalar() or 0})


@router.post("/devices/{device_id}/approve")
async def device_approve(request: Request, device_id: str, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    dev = db.get(Device, device_id)
    if dev is None:
        return redirect("/admin/devices", "设备不存在", "err")
    replaced = approve_device(db, dev)
    db.commit()
    who = dev.user.real_name if dev.user else ""
    msg = f"已批准 {dev.model or device_id[:8]}（{who}）的设备"
    if replaced:
        msg += f"，同时解绑了原来的 {replaced} 台设备"
    return redirect("/admin/devices", msg)


@router.post("/devices/{device_id}/revoke")
async def device_revoke(request: Request, device_id: str, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    dev = db.get(Device, device_id)
    if dev is None:
        return redirect("/admin/devices", "设备不存在", "err")
    dev.status = "revoked"
    dev.approved_at = None
    db.commit()
    who = dev.user.real_name if dev.user else ""
    return redirect("/admin/devices", f"已解绑 {dev.model or device_id[:8]}（{who}），对方需要重新申请批准")


# ---------------- shops ----------------

@router.get("/shops", response_class=HTMLResponse)
def shops_page(request: Request, _=Depends(require_admin), q: str | None = None, status: str | None = None, group: str | None = None, visibility: str | None = None):
    db = next(get_db())
    query = db.query(Shop).options(joinedload(Shop.category))
    if q:
        like = f"%{q.strip()}%"
        query = query.filter(or_(Shop.name.like(like), Shop.address.like(like), Shop.city.like(like), Shop.district.like(like)))
    if status:
        query = query.filter(Shop.status == status)
    if visibility in ("public", "private"):
        query = query.filter(Shop.visibility == visibility)
    if group and group in GROUPS:
        cat_ids = [c.id for c in db.query(Category.id).filter(Category.group == group).all()]
        query = query.filter(Shop.category_id.in_(cat_ids)) if cat_ids else query.filter(Shop.id == -1)
    shops = query.order_by(Shop.updated_at.desc()).all()
    return _render(
        request,
        "shops.html",
        {
            "shops": shops,
            "q": q or "",
            "status": status or "",
            "group": group or "",
            "visibility": visibility or "",
            "groups": [GROUPS[k] for k in GROUP_ORDER],
            "groups_map": GROUPS,
        },
    )


@router.get("/shops/{shop_id}", response_class=HTMLResponse)
def shop_edit_page(request: Request, shop_id: int, _=Depends(require_admin)):
    db = next(get_db())
    shop = db.query(Shop).options(joinedload(Shop.category)).filter(Shop.id == shop_id).first()
    if shop is None:
        raise HTTPException(404)
    cats = db.query(Category).order_by(Category.sort, Category.id).all()
    cats.sort(key=lambda c: (group_order_key(c.group), c.sort, c.id))
    others = db.query(Shop).filter(Shop.id != shop_id, Shop.status == "active").order_by(Shop.name).all()
    grp = group_of(shop.category)
    return _render(request, "shop_edit.html", {"s": shop, "cats": cats, "others": others, "grp": grp, "groups_map": GROUPS})


@router.post("/shops/{shop_id}")
async def shop_edit_save(request: Request, shop_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404)
    f = request._form  # type: ignore[attr-defined]
    old_cat_id = shop.category_id
    shop.name = str(f.get("name", shop.name)).strip()[:80]
    if f.get("category_id"):
        shop.category_id = int(f.get("category_id"))  # type: ignore[arg-type]
    for k in ("address", "city", "district", "phone", "business_hours", "status"):
        if f.get(k) is not None:
            setattr(shop, k, str(f.get(k)).strip())
    if f.get("visibility") in ("public", "private"):
        shop.visibility = str(f.get("visibility"))
    for k in ("lat", "lng"):
        try:
            setattr(shop, k, float(f.get(k) or 0))
        except ValueError:
            pass
    cat = db.get(Category, shop.category_id)
    raw_meta = {k[5:]: str(v) for k, v in f.items() if k.startswith("meta:")}
    if raw_meta:
        shop.meta = clean_meta(group_of(cat), raw_meta) or None
    if f.get("ai_overridden_score"):
        try:
            shop.ai_score = round(float(f.get("ai_overridden_score")), 1)  # type: ignore[arg-type]
        except ValueError:
            pass
    bump_category_data(db, shop.category_id)
    if old_cat_id != shop.category_id:
        bump_category_data(db, old_cat_id)
    db.commit()
    return redirect(f"/admin/shops/{shop_id}", "已保存")


@router.post("/shops/{shop_id}/visibility")
async def shop_toggle_visibility(request: Request, shop_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404)
    shop.visibility = "public" if (shop.visibility or "public") == "private" else "private"
    bump_category_data(db, shop.category_id)
    db.commit()
    label = "私密（对外仅城市级）" if shop.visibility == "private" else "公开"
    return redirect("/admin/shops", f"已将「{shop.name}」切换为{label}")


@router.post("/shops/{shop_id}/delete")
async def shop_delete(request: Request, shop_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404)
    cat_id = shop.category_id
    for p in db.query(ShopPhoto).filter(ShopPhoto.shop_id == shop_id).all():
        delete_media(p.path)
    for r in db.query(ReviewPhoto).join(Review, Review.id == ReviewPhoto.review_id).filter(Review.shop_id == shop_id).all():
        delete_media(r.path)
    review_ids = [r.id for r in db.query(Review.id).filter(Review.shop_id == shop_id).all()]
    if review_ids:
        db.query(ReviewLike).filter(ReviewLike.review_id.in_(review_ids)).delete()
        db.query(ReviewComment).filter(ReviewComment.review_id.in_(review_ids)).delete()
        db.query(Notification).filter(Notification.review_id.in_(review_ids)).delete()
    db.query(Review).filter(Review.shop_id == shop_id).delete()
    db.query(Favorite).filter(Favorite.shop_id == shop_id).delete()
    db.query(ShopShare).filter(ShopShare.shop_id == shop_id).delete()
    revoke_shop(db, shop_id, "地点已删除")  # achievements: a deleted place gives no points
    db.delete(shop)
    bump_category_data(db, cat_id)
    db.commit()
    return redirect("/admin/shops", f"已删除地点「{shop.name}」及其点评")


@router.post("/shops/{shop_id}/revoke-points")
async def shop_revoke_points(request: Request, shop_id: int, _=Depends(require_admin)):
    """The place was judged inaccurate (a duplicate is merged instead): its creation points go back and are
    never granted again; the place itself stays."""
    await _check(request)
    db = next(get_db())
    shop = db.get(Shop, shop_id)
    if shop is None:
        raise HTTPException(404)
    reason = str(request._form.get("reason") or "").strip()[:40] or "位置不准确"
    touched = revoke_place_bonus(db, shop, f"管理员撤销加分：{reason}")
    db.commit()
    return redirect(f"/admin/shops/{shop_id}", f"已撤销「{shop.name}」的加分（{reason}）" + ("，地点保留" if touched else "，该地点本就没有建点加分"))


@router.post("/shops/{shop_id}/merge")
async def shop_merge(request: Request, shop_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    src = db.get(Shop, shop_id)
    target_id = int(request._form.get("target_id") or 0)  # type: ignore[attr-defined]
    dst = db.get(Shop, target_id) if target_id else None
    if src is None or dst is None or src.id == dst.id:
        return redirect(f"/admin/shops/{shop_id}", "合并目标无效", "err")
    for r in db.query(Review).filter(Review.shop_id == src.id).all():
        r.shop_id = dst.id
    for fav in db.query(Favorite).filter(Favorite.shop_id == src.id).all():
        exists = db.query(Favorite).filter(Favorite.user_id == fav.user_id, Favorite.shop_id == dst.id).first()
        if exists:
            db.delete(fav)
        else:
            fav.shop_id = dst.id
    for p in db.query(ShopPhoto).filter(ShopPhoto.shop_id == src.id).all():
        p.shop_id = dst.id
    src.status = "hidden"
    src.merged_into_id = dst.id
    db.query(ShopShare).filter(ShopShare.shop_id == src.id).delete()
    revoke_shop(db, src.id, "重复地点被合并")  # achievements: a duplicate was never a new place
    db.flush()
    # the reviews and favourites that moved to the target place may earn its creator comment / favourite points
    for uid in {r.user_id for r in db.query(Review).filter(Review.shop_id == dst.id).all()}:
        settle_comment(db, dst, uid)
    for uid in {f.user_id for f in db.query(Favorite).filter(Favorite.shop_id == dst.id).all()}:
        settle_favorite(db, dst, uid)
    bump_category_data(db, src.category_id)
    bump_category_data(db, dst.category_id)
    db.commit()
    recompute_shop(db, dst.id)
    return redirect(f"/admin/shops/{dst.id}", f"已把「{src.name}」合并到「{dst.name}」")


# ---------------- reviews ----------------

@router.get("/reviews", response_class=HTMLResponse)
def reviews_page(request: Request, _=Depends(require_admin), q: str | None = None, ai: str | None = None, flagged: int = 0):
    db = next(get_db())
    query = db.query(Review).options(joinedload(Review.author), joinedload(Review.shop))
    if q:
        query = query.filter(Review.content.like(f"%{q.strip()}%"))
    if ai:
        query = query.filter(Review.ai_status == ai)
    if flagged:
        query = query.filter(Review.ai_flags.like("%广告嫌疑%"))
    rows = query.order_by(Review.created_at.desc()).limit(200).all()
    return _render(request, "reviews.html", {"rows": rows, "q": q or "", "ai": ai or "", "flagged": flagged})


@router.get("/reviews/{review_id}", response_class=HTMLResponse)
def review_detail_page(request: Request, review_id: int, _=Depends(require_admin)):
    db = next(get_db())
    r = db.query(Review).options(joinedload(Review.author), joinedload(Review.shop), joinedload(Review.photos)).filter(Review.id == review_id).first()
    if r is None:
        raise HTTPException(404)
    cats = db.query(Category).order_by(Category.sort).all()
    return _render(request, "review_detail.html", {"r": r, "cats": cats, "raw": json.dumps(r.ai_raw, ensure_ascii=False, indent=2) if r.ai_raw else None})


@router.post("/reviews/{review_id}/override")
async def review_override(request: Request, review_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    r = db.get(Review, review_id)
    if r is None:
        raise HTTPException(404)
    f = request._form  # type: ignore[attr-defined]
    dims = {}
    for key, val in f.items():
        if key.startswith("dim:"):
            dims[key[4:]] = round(float(val), 1) if val else None
    r.ai_score = round(float(f.get("total") or 0), 1) if f.get("total") else None
    r.ai_dims = dims or None
    r.ai_overridden = True
    r.ai_status = "done"
    db.commit()
    recompute_shop(db, r.shop_id)
    return redirect(f"/admin/reviews/{review_id}", "已人工改分（重新打分不会覆盖这个结果）")


@router.post("/reviews/{review_id}/rescore")
async def review_rescore(request: Request, review_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    r = db.get(Review, review_id)
    if r is None:
        raise HTTPException(404)
    r.ai_overridden = False
    r.ai_status = "pending"
    r.ai_error = None
    db.commit()
    enqueue(db, "score_review", r.id)
    db.commit()
    return redirect(f"/admin/reviews/{review_id}", "已加入重新打分队列")


@router.post("/reviews/{review_id}/status")
async def review_status(request: Request, review_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    r = db.get(Review, review_id)
    if r is None:
        raise HTTPException(404)
    r.status = str(request._form.get("status") or "active")  # type: ignore[attr-defined]
    if r.status != "active":
        revoke_review(db, r.id, "点评已隐藏")  # legacy first-review awards were tied to the review itself
        db.flush()
        settle_comment(db, r.shop, r.user_id)  # achievements: comment points follow the content
    db.commit()
    recompute_shop(db, r.shop_id)
    return redirect("/admin/reviews", "已更新状态")


@router.post("/reviews/{review_id}/delete")
async def review_delete(request: Request, review_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    r = db.get(Review, review_id)
    if r is None:
        raise HTTPException(404)
    r.status = "deleted"
    for p in r.photos:
        delete_media(p.path)
    db.query(Notification).filter(Notification.review_id == r.id).delete()
    revoke_review(db, r.id, "点评已删除")
    db.flush()
    settle_comment(db, r.shop, r.user_id)  # achievements: comment points follow the content
    db.commit()
    recompute_shop(db, r.shop_id)
    return redirect("/admin/reviews", "已删除点评")


# ---------------- categories ----------------

@router.get("/categories", response_class=HTMLResponse)
def categories_page(request: Request, _=Depends(require_admin)):
    db = next(get_db())
    cats = db.query(Category).order_by(Category.sort, Category.id).all()
    cats.sort(key=lambda c: (group_order_key(c.group), c.sort, c.id))
    counts = dict(db.query(Shop.category_id, func.count(Shop.id)).group_by(Shop.category_id).all())
    return _render(
        request,
        "categories.html",
        {"cats": cats, "counts": counts, "groups": [GROUPS[k] for k in GROUP_ORDER], "groups_map": GROUPS},
    )


@router.post("/categories")
async def category_save(request: Request, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    f = request._form  # type: ignore[attr-defined]
    cid = int(f.get("id") or 0)
    c = db.get(Category, cid) if cid else Category()
    c.name = str(f.get("name", "")).strip()[:30]
    c.emoji = str(f.get("emoji", "📍")).strip()[:8] or "📍"
    grp_key = str(f.get("group") or c.group or "life").strip()
    c.group = grp_key if grp_key in GROUPS else "life"
    c.color = str(f.get("color") or "").strip()[:9]
    c.ai_hint = str(f.get("ai_hint") or "").strip()[:500]
    c.dims = [d.strip()[:10] for d in str(f.get("dims", "")).replace("，", ",").split(",") if d.strip()]
    try:
        c.sort = int(f.get("sort") or 0)
    except ValueError:
        c.sort = 0
    if not c.name:
        return redirect("/admin/categories", "品类名称不能为空", "err")
    if not c.dims:
        c.dims = list(GROUPS[c.group]["dims"])
    db.add(c)
    bump_categories(db)
    db.commit()
    return redirect("/admin/categories", "已保存品类")


@router.post("/categories/{category_id}/delete")
async def category_delete(request: Request, category_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    c = db.get(Category, category_id)
    if c is None:
        raise HTTPException(404)
    if db.query(Shop).filter(Shop.category_id == category_id).count():
        return redirect("/admin/categories", "这个品类下还有地点，不能删除", "err")
    db.delete(c)
    bump_categories(db)
    db.commit()
    return redirect("/admin/categories", "已删除品类")


# ---------------- AI ----------------

@router.get("/ai", response_class=HTMLResponse)
def ai_page(request: Request, _=Depends(require_admin)):
    db = next(get_db())
    s = db.get(AISettings, 1)
    jobs = db.query(AIJob).order_by(AIJob.updated_at.desc()).limit(50).all()
    targets = {}
    for j in jobs:
        if j.kind == "score_review":
            r = db.get(Review, j.target_id)
            targets[j.id] = f"点评 #{j.target_id}" + (f"（{r.shop.name}）" if r and r.shop else "")
        else:
            sh = db.get(Shop, j.target_id)
            targets[j.id] = f"店铺 #{j.target_id}" + (f"（{sh.name}）" if sh else "")
    counts = {k: v for k, v in db.query(AIJob.status, func.count(AIJob.id)).group_by(AIJob.status).all()}
    return _render(request, "ai.html", {"s": s, "jobs": jobs, "targets": targets, "counts": counts, "default_rubric": DEFAULT_RUBRIC})


@router.post("/ai/settings")
async def ai_settings_save(request: Request, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    s = db.get(AISettings, 1)
    f = request._form  # type: ignore[attr-defined]
    s.model = str(f.get("model") or s.model).strip()
    s.base_url = str(f.get("base_url") or s.base_url).strip().rstrip("/")
    try:
        s.temperature = max(0.0, min(1.5, float(f.get("temperature", 0.2))))
    except ValueError:
        pass
    rubric = str(f.get("rubric") or "").strip()
    if rubric:
        s.rubric = rubric
    db.commit()
    return redirect("/admin/ai", "已保存 AI 设置（下一条点评开始生效）")


@router.post("/ai/rescore-all")
async def ai_rescore_all(request: Request, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    rows = db.query(Review).filter(Review.status == "active", Review.ai_overridden.is_(False)).all()
    n = 0
    for r in rows:
        r.ai_status = "pending"
        enqueue(db, "score_review", r.id)
        n += 1
    db.commit()
    wake()
    return redirect("/admin/ai", f"已把 {n} 条点评加入重新打分队列")


@router.post("/ai/retry")
async def ai_retry(request: Request, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    n = db.query(AIJob).filter(AIJob.status == "failed").update({"status": "pending", "attempts": 0, "next_run_at": None})
    db.commit()
    wake()
    return redirect("/admin/ai", f"已重新排队 {n} 个失败任务")


# ---------------- app versions ----------------

@router.get("/apps", response_class=HTMLResponse)
def apps_page(request: Request, _=Depends(require_admin)):
    db = next(get_db())
    versions = db.query(AppVersion).order_by(AppVersion.version_code.desc()).all()
    return _render(request, "apps.html", {"versions": versions})


@router.post("/apps")
async def apps_upload(request: Request, _=Depends(require_admin)):
    await _check(request)
    settings = get_settings()
    f = request._form  # type: ignore[attr-defined]
    upload: UploadFile | None = f.get("apk")  # type: ignore[assignment]
    if upload is None or not upload.filename or not upload.filename.lower().endswith(".apk"):
        return redirect("/admin/apps", "请选择一个 .apk 文件", "err")
    data = await upload.read()
    if len(data) > settings.max_apk_mb * 1024 * 1024:
        return redirect("/admin/apps", f"文件超过 {settings.max_apk_mb}MB 限制", "err")
    if not data.startswith(b"PK\x03\x04"):
        return redirect("/admin/apps", "这不是有效的 APK 文件", "err")
    try:
        version_code = int(f.get("version_code") or 0)
    except ValueError:
        version_code = 0
    if version_code <= 0:
        return redirect("/admin/apps", "version_code 必须是正整数", "err")
    version_name = str(f.get("version_name") or "").strip() or f"{version_code}"
    apk_root = Path(settings.apk_root)
    apk_root.mkdir(parents=True, exist_ok=True)
    fname = f"{version_code}-{random_filename('.apk')}"
    (apk_root / fname).write_bytes(data)
    make_latest = bool(f.get("is_latest")) or version_code >= max([v.version_code for v in next(get_db()).query(AppVersion).all()] or [0])
    db = next(get_db())
    if make_latest:
        db.query(AppVersion).update({"is_latest": False})
    db.add(
        AppVersion(
            version_name=version_name[:30],
            version_code=version_code,
            apk_path=fname,
            size=len(data),
            sha256=hashlib.sha256(data).hexdigest(),
            notes=str(f.get("notes") or "").strip()[:2000],
            is_latest=make_latest,
            is_force=bool(f.get("is_force")),
        )
    )
    db.commit()
    return redirect("/admin/apps", f"已上传 {version_name}（{len(data) // 1024} KB）")


@router.post("/apps/{version_id}/latest")
async def apps_set_latest(request: Request, version_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    v = db.get(AppVersion, version_id)
    if v is None:
        raise HTTPException(404)
    db.query(AppVersion).update({"is_latest": False})
    v.is_latest = True
    db.commit()
    return redirect("/admin/apps", f"已把 {v.version_name} 设为最新版本")


@router.post("/apps/{version_id}/delete")
async def apps_delete(request: Request, version_id: int, _=Depends(require_admin)):
    await _check(request)
    db = next(get_db())
    v = db.get(AppVersion, version_id)
    if v is None:
        raise HTTPException(404)
    was_latest = v.is_latest
    try:
        (Path(get_settings().apk_root) / v.apk_path).unlink(missing_ok=True)
    except OSError:
        pass
    db.delete(v)
    db.commit()
    if was_latest:
        nxt = db.query(AppVersion).order_by(AppVersion.version_code.desc()).first()
        if nxt:
            nxt.is_latest = True
            db.commit()
    return redirect("/admin/apps", "已删除该版本")


# ---------------- helpers used by routers (unused import guard) ----------------
_ = shutil, FileResponse, decode_token
