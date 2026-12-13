"""Boards (板块): the four top-level groups that every category belongs to.

A group defines what its categories share by default: scoring dimensions, what the price field
means, how favorites are labelled, the extra per-place fields (stored in ``shops.meta``) and the
hint the AI scorer gets. Name / emoji / dims / ai_hint of a single category stay editable in the
admin panel.
"""
from __future__ import annotations

GROUP_ORDER = ["food", "play", "source", "life"]

GROUPS: dict[str, dict] = {
    "food": {
        "key": "food",
        "name": "吃喝",
        "emoji": "🍽️",
        "color": "#F0623A",
        "dims": ["口味", "环境", "服务", "性价比"],
        "price_label": "人均",
        "price_hint": "如 88",
        "favorite_labels": ["想去", "去过"],
        "default_visibility": "public",
        "review_hint": "吃了什么、环境如何、服务怎么样、值不值",
        "ai_hint": "餐饮地点：标签围绕口味、食材、环境氛围和适合的场景，例如“麻辣”“适合约会”“排队久”“性价比高”。",
        "fields": [
            {"key": "must_try", "label": "招牌 / 必点", "type": "text", "placeholder": "例如：牛肉面、凉拌折耳根"},
        ],
    },
    "play": {
        "key": "play",
        "name": "玩乐",
        "emoji": "🎡",
        "color": "#2E9E6B",
        "dims": ["趣味体验", "风景氛围", "便利度", "性价比"],
        "price_label": "门票 / 花费",
        "price_hint": "如 30，免费填 0",
        "favorite_labels": ["想去", "去过"],
        "default_visibility": "public",
        "review_hint": "好玩在哪、风景如何、人多不多、怎么去方便",
        "ai_hint": "玩乐地点：标签围绕体验、风景、人流量、可达性和适合的人群，例如“人少景美”“免费停车”“适合遛娃”“日落绝佳”。",
        "fields": [
            {"key": "best_time", "label": "最佳季节 / 时段", "type": "text", "placeholder": "例如：10–11 月，清晨"},
            {"key": "ticket", "label": "门票", "type": "choice", "options": ["免费", "收费", "不确定"]},
            {"key": "access", "label": "停车与交通", "type": "text", "placeholder": "例如：门口能停车，公交 23 路"},
            {"key": "suitable", "label": "适合人群", "type": "text", "placeholder": "例如：亲子、露营、拍照"},
        ],
    },
    "source": {
        "key": "source",
        "name": "溯源",
        "emoji": "🌿",
        "color": "#8E6BD6",
        "dims": ["货品品质", "价格优势", "货源稳定", "沟通履约"],
        "price_label": "参考单价",
        "price_hint": "如 25（元 / 斤）",
        "favorite_labels": ["关注货源", "实地验过"],
        "default_visibility": "private",
        "review_hint": "货品成色、价格、是否实地看过、发货靠不靠谱",
        "ai_hint": "溯源货源：标签围绕货品品质、价格、货源是否稳定、沟通与履约，例如“源头直发”“品控稳”“老板实在”“可寄样”“支持邮寄”。",
        "fields": [
            {"key": "products", "label": "主营产品", "type": "text", "placeholder": "例如：古树茶、野生菌、草莓"},
            {"key": "stage", "label": "所处环节", "type": "choice", "options": ["产地", "合作社", "加工厂 / 作坊", "批发档口", "直发点", "其他"]},
            {"key": "trade", "label": "交易方式", "type": "text", "placeholder": "例如：可零售、可批发、可寄样、支持邮寄"},
            {"key": "season", "label": "应季月份", "type": "text", "placeholder": "例如：6–10 月"},
            {"key": "contact_name", "label": "联系人", "type": "text", "sensitive": True},
            {"key": "contact_phone", "label": "联系电话", "type": "text", "sensitive": True},
            {"key": "contact_wechat", "label": "微信", "type": "text", "sensitive": True},
        ],
    },
    "life": {
        "key": "life",
        "name": "实用",
        "emoji": "🔧",
        "color": "#2F86C9",
        "dims": ["专业靠谱", "便利度", "性价比"],
        "price_label": "参考价",
        "price_hint": "如 50",
        "favorite_labels": ["想去", "去过"],
        "default_visibility": "public",
        "review_hint": "做工或服务是否专业、方不方便、价格实在吗",
        "ai_hint": "生活服务地点：标签围绕专业程度、方便程度、价格和态度，例如“手艺好”“不用排队”“价格透明”“老板靠谱”。",
        "fields": [
            {"key": "services", "label": "服务项目", "type": "text", "placeholder": "例如：改衣、修表、换屏"},
        ],
    },
}

# (board, name, emoji) of the categories a fresh installation starts with
DEFAULT_CATEGORIES: list[tuple[str, str, str]] = [
    ("food", "正餐", "🍚"),
    ("food", "小吃苍蝇馆", "🍜"),
    ("food", "咖啡茶饮", "☕"),
    ("food", "甜品烘焙", "🍰"),
    ("food", "酒馆夜市", "🍻"),
    ("play", "自然风光 / 徒步", "⛰️"),
    ("play", "露营野餐", "⛺"),
    ("play", "展馆演出", "🎭"),
    ("play", "市集活动", "🎪"),
    ("play", "休闲娱乐", "🎮"),
    ("play", "亲子遛娃", "🎠"),
    ("play", "拍照机位", "📷"),
    ("play", "住宿民宿", "🛏️"),
    ("source", "农产原产地", "🌾"),
    ("source", "加工制作", "🏭"),
    ("source", "批发市场档口", "📦"),
    ("source", "合作社 / 直发", "🤝"),
    ("source", "匠人工坊", "🔨"),
    ("life", "购物买物", "🛍️"),
    ("life", "丽人美发", "💅"),
    ("life", "运动健身", "🏋️"),
    ("life", "生活服务", "🔧"),
    ("life", "其他", "📍"),
]

# v1 had twelve flat categories; when a database already has places they are kept and tagged with their board
LEGACY_GROUPS: dict[str, str] = {
    "美食": "food",
    "饮品/咖啡": "food",
    "甜品/烘焙": "food",
    "酒吧/清吧": "food",
    "景点/户外": "play",
    "住宿": "play",
    "休闲娱乐": "play",
    "购物": "life",
    "丽人/美发": "life",
    "运动健身": "life",
    "生活服务": "life",
    "其他": "life",
}

# value stored in categories.group for rows that existed before boards were introduced
LEGACY = "legacy"


def get_group(key: str | None) -> dict:
    return GROUPS.get(key or "", GROUPS["life"])


def group_of(category) -> dict:
    """Board of a Category ORM row (falls back to 实用 when the category is missing or untagged)."""
    return get_group(getattr(category, "group", None) if category is not None else None)


def clean_meta(group: dict, meta: dict | None) -> dict:
    """Keeps only the board's declared fields, trimmed; choice fields must hold one of their options."""
    defs = {f["key"]: f for f in group["fields"]}
    out: dict[str, str] = {}
    for k, v in (meta or {}).items():
        f = defs.get(k)
        if not f or v is None:
            continue
        s = str(v).strip()
        if not s:
            continue
        if f.get("type") == "choice" and f.get("options") and s not in f["options"]:
            continue
        out[k] = s[:200]
    return out


def sensitive_keys(group: dict) -> set[str]:
    return {f["key"] for f in group["fields"] if f.get("sensitive")}


def group_order_key(key: str | None) -> int:
    return GROUP_ORDER.index(key) if key in GROUP_ORDER else len(GROUP_ORDER)
