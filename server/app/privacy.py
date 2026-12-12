"""Privacy enforcement and official city-centre lookup.

Single rule (DESIGN.md §10.3): a place's exact location and sensitive metadata are visible only
when ``shop.visibility != 'private'`` or ``viewer_id == shop.created_by``. The web admin panel
reads ORM rows directly and is always transparent to administrators.

Fuzzed coordinates for private places ALWAYS come from official city centres (built-in table or
Baidu geocoding cached in ``city_centers``) and are NEVER derived from any private place's coords.
"""
from __future__ import annotations

import logging
import re

import httpx
from sqlalchemy.orm import Session

from .config import get_settings
from .groups import group_of, sensitive_keys
from .models import CityCenter, Shop

log = logging.getLogger("xz.privacy")

# Built-in BD-09 official city centres (municipalities, provincial capitals, major Yunnan & popular cities).
# Keeps unit tests and common cities fast & offline-safe; any other city falls back to Baidu geocoding.
BUILTIN_CITY_CENTERS: dict[str, tuple[float, float]] = {
    "北京市": (39.915119, 116.403963),
    "上海市": (31.236276, 121.480539),
    "天津市": (39.091103, 117.208093),
    "重庆市": (29.569209, 106.558434),
    "昆明市": (25.045806, 102.710002),
    "大理白族自治州": (25.609585, 100.270958),
    "丽江市": (26.860657, 100.233026),
    "西双版纳傣族自治州": (22.012466, 100.803038),
    "普洱市": (22.790888, 100.972571),
    "保山市": (25.118054, 99.168083),
    "玉溪市": (24.357711, 102.553599),
    "曲靖市": (25.496177, 103.802719),
    "红河哈尼族彝族自治州": (23.369889, 103.381529),
    "昭通市": (27.344201, 103.723225),
    "楚雄彝族自治州": (25.038909, 101.534636),
    "文山壮族苗族自治州": (23.405046, 104.222548),
    "临沧市": (23.890297, 100.095451),
    "德宏傣族景颇族自治州": (24.439128, 98.591294),
    "怒江傈僳族自治州": (25.824024, 98.863274),
    "迪庆藏族自治州": (27.825185, 99.709547),
    "广州市": (23.135336, 113.271431),
    "深圳市": (22.548456, 114.064552),
    "成都市": (30.578994, 104.072747),
    "杭州市": (30.253082, 120.215512),
    "南京市": (32.064653, 118.802422),
    "武汉市": (30.598467, 114.311582),
    "西安市": (34.347269, 108.946466),
    "苏州市": (31.303564, 120.592412),
    "长沙市": (28.234889, 112.945473),
    "郑州市": (34.753439, 113.631419),
    "青岛市": (36.073049, 120.389455),
    "厦门市": (24.485407, 118.096435),
    "福州市": (26.080429, 119.303470),
    "合肥市": (31.826578, 117.233443),
    "济南市": (36.656554, 117.126399),
    "沈阳市": (41.683400, 123.471329),
    "大连市": (38.919729, 121.621392),
    "哈尔滨市": (45.807781, 126.541615),
    "长春市": (43.821996, 125.330602),
    "石家庄市": (38.048684, 114.521532),
    "太原市": (37.876989, 112.556391),
    "呼和浩特市": (40.848423, 111.755509),
    "南昌市": (28.687616, 115.864589),
    "南宁市": (22.823037, 108.373451),
    "海口市": (20.024694, 110.325782),
    "贵阳市": (26.653325, 106.636577),
    "拉萨市": (29.650088, 91.120789),
    "兰州市": (36.066366, 103.840521),
    "西宁市": (36.623178, 101.784450),
    "银川市": (38.492460, 106.238976),
    "乌鲁木齐市": (43.831942, 87.624440),
    "无锡市": (31.496519, 120.318583),
    "宁波市": (29.874556, 121.556686),
    "佛山市": (23.027707, 113.128431),
    "东莞市": (23.026770, 113.758419),
    "三亚市": (18.258217, 109.518646),
}

# Short aliases (e.g. "昆明" -> "昆明市", "大理" -> "大理白族自治州")
_SHORT_ALIAS: dict[str, str] = {}
for _full in BUILTIN_CITY_CENTERS:
    _short = re.sub(r"(市|白族自治州|傣族自治州|哈尼族彝族自治州|彝族自治州|壮族苗族自治州|傣族景颇族自治州|傈僳族自治州|藏族自治州|自治州)$", "", _full)
    if _short:
        _SHORT_ALIAS[_short] = _full


def normalize_city(city: str | None) -> str:
    """Strips province prefix / whitespace and normalises common short names to official city names."""
    s = (city or "").strip()
    if not s:
        return ""
    # e.g. "云南省昆明市" -> "昆明市"
    m = re.search(r"(?:省|自治区)(.+)$", s)
    if m and m.group(1).strip():
        s = m.group(1).strip()
    if s in BUILTIN_CITY_CENTERS:
        return s
    if s in _SHORT_ALIAS:
        return _SHORT_ALIAS[s]
    if not s.endswith(("市", "州", "盟", "地区")) and (s + "市") in BUILTIN_CITY_CENTERS:
        return s + "市"
    return s


def can_see_full(shop: Shop, viewer_id: int | None) -> bool:
    """Single source of truth for API privacy enforcement."""
    if (shop.visibility or "public") != "private":
        return True
    return viewer_id is not None and shop.created_by == viewer_id


def filter_meta(shop: Shop, full: bool) -> dict:
    raw = dict(shop.meta or {})
    if full or not raw:
        return raw
    hidden = sensitive_keys(group_of(shop.category))
    return {k: v for k, v in raw.items() if k not in hidden}


def resolve_city_center(db: Session, city: str | None) -> tuple[float, float] | None:
    """Returns BD-09 official centre for *city*, cached in ``city_centers``.

    Returns None when the city is blank or cannot be geocoded (never fabricates coords from
    private places).
    """
    norm = normalize_city(city)
    if not norm:
        return None
    cached = db.get(CityCenter, norm)
    if cached is not None:
        return (cached.lat, cached.lng)

    if norm in BUILTIN_CITY_CENTERS:
        lat, lng = BUILTIN_CITY_CENTERS[norm]
        db.add(CityCenter(city=norm, lat=lat, lng=lng, source="builtin"))
        db.commit()
        return (lat, lng)

    ak = get_settings().baidu_server_ak
    if not ak:
        return None
    try:
        r = httpx.get(
            "https://api.map.baidu.com/geocoding/v3/",
            params={"address": norm, "output": "json", "ret_coordtype": "bd09ll", "ak": ak},
            timeout=6,
        )
        data = r.json()
        loc = (data.get("result") or {}).get("location") or {}
        if data.get("status") == 0 and loc.get("lat") is not None and loc.get("lng") is not None:
            lat, lng = float(loc["lat"]), float(loc["lng"])
            db.add(CityCenter(city=norm, lat=lat, lng=lng, source="geocode"))
            db.commit()
            return (lat, lng)
    except Exception as e:  # noqa: BLE001
        log.warning("city geocode failed for %s: %s", norm, e)
    return None
