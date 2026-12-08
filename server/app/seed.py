"""First-run data: categories with scoring dims, AI rubric, admin account."""
from .ai.scoring import DEFAULT_RUBRIC
from .config import get_settings
from .db import session_scope
from .models import AISettings, Category, User
from .security import hash_password

DEFAULT_CATEGORIES = [
    ("美食", "🍜", ["口味", "环境", "服务", "性价比"]),
    ("饮品/咖啡", "☕", ["口味", "环境", "服务", "性价比"]),
    ("甜品/烘焙", "🍰", ["口味", "环境", "服务", "性价比"]),
    ("酒吧/清吧", "🍸", ["口味", "环境", "服务", "性价比"]),
    ("购物", "🛍️", ["服务", "环境", "性价比"]),
    ("丽人/美发", "💅", ["服务", "环境", "性价比"]),
    ("休闲娱乐", "🎮", ["服务", "环境", "性价比"]),
    ("运动健身", "🏋️", ["服务", "环境", "性价比"]),
    ("生活服务", "🧰", ["服务", "环境", "性价比"]),
    ("景点/户外", "⛰️", ["环境", "服务", "性价比"]),
    ("住宿", "🛏️", ["服务", "环境", "性价比"]),
    ("其他", "📍", ["服务", "环境", "性价比"]),
]


def seed() -> None:
    s = get_settings()
    with session_scope() as db:
        if db.query(Category).count() == 0:
            for i, (name, emoji, dims) in enumerate(DEFAULT_CATEGORIES):
                db.add(Category(name=name, emoji=emoji, dims=dims, sort=i))
        if db.get(AISettings, 1) is None:
            db.add(
                AISettings(
                    id=1,
                    rubric=DEFAULT_RUBRIC,
                    model=s.ai_model,
                    base_url=s.ai_base_url,
                    temperature=0.2,
                )
            )
        if db.query(User).filter(User.is_admin.is_(True)).count() == 0:
            if db.query(User).filter(User.username == s.admin_username).first() is None:
                db.add(
                    User(
                        username=s.admin_username,
                        password_hash=hash_password(s.admin_password),
                        nickname="管理员",
                        real_name="管理员",
                        is_admin=True,
                    )
                )
            else:
                db.query(User).filter(User.username == s.admin_username).update({"is_admin": True})
