"""Resolve share links from Amap / Baidu Maps into a shop name, address and BD-09 coordinates.

Supported inputs (all followed through redirects first):
- Baidu: api.map.baidu.com/marker|geocoder?location=..., map.baidu.com/poi/<name>/@lng_mc,lat_mc,z
         (Baidu Mercator metres), map.baidu.com/@lng_mc,lat_mc, place/detail?uid=..., j.map.baidu.com short links
- Amap:  uri.amap.com/marker|navigation|search with position= / to= / center=, surl.amap.com short links,
         www.amap.com/(ssr/)place/<poi_id> (exact via XZ_AMAP_WEB_KEY, otherwise Baidu candidates by name)
"""
import re
from urllib.parse import parse_qs, unquote, urlparse

import httpx
from fastapi import APIRouter, HTTPException

from ..config import get_settings
from ..deps import CurrentUser
from ..geo import to_bd09
from .baidu import baidu_get, place_search_items

router = APIRouter(prefix="/api/geo", tags=["geo"])

UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36"


class LinkError(ValueError):
    """User-facing error."""


# ----------------------------------------------------------------------------- pure parsing helpers
def _q(url: str) -> dict[str, list[str]]:
    return parse_qs(urlparse(url).query)


def _first(q: dict, key: str) -> str | None:
    v = q.get(key)
    return v[0].strip() if v and v[0].strip() else None


def _f(v: str | None) -> float | None:
    try:
        return float(v) if v not in (None, "") else None
    except ValueError:
        return None


def _bd09mc_to_ll(lng_mc: float, lat_mc: float) -> tuple[float, float] | None:
    ak = get_settings().baidu_server_ak
    if not ak:
        return None
    data = baidu_get("https://api.map.baidu.com/geoconv/v1/", {"coords": f"{lng_mc:.6f},{lat_mc:.6f}", "from": 6, "to": 5, "ak": ak})
    items = data.get("result") or []
    if not items:
        return None
    return float(items[0]["y"]), float(items[0]["x"])


def parse_baidu_url(url: str) -> dict | None:
    u = urlparse(url)
    host, path, q = u.netloc.lower(), u.path, _q(url)
    if host == "api.map.baidu.com" and path in ("/marker", "/geocoder"):
        loc = _first(q, "location")
        if not loc or "," not in loc:
            raise LinkError("链接里没有坐标信息")
        lat_s, lng_s = loc.split(",", 1)
        lat, lng = _f(lat_s), _f(lng_s)
        if lat is None or lng is None:
            raise LinkError("链接里的坐标格式不正确")
        coord = _first(q, "coord_type") or "bd09ll"
        if coord == "bd09mc":
            conv = _bd09mc_to_ll(lng, lat)
            if not conv:
                raise LinkError("无法转换百度墨卡托坐标（服务器未配置百度 Key）")
            lat, lng = conv
        else:
            lat, lng = to_bd09(lat, lng, coord)
        return {"provider": "baidu", "name": _first(q, "title") or _first(q, "address") or "", "address": _first(q, "content") or _first(q, "address") or "", "lat": lat, "lng": lng}

    m = re.search(r"/poi/(.*?)/@([-\d.]+),([-\d.]+)", path)
    if host.endswith("map.baidu.com") and m:
        name = unquote(m.group(1)).strip("/")
        lng_mc, lat_mc = _f(m.group(2)), _f(m.group(3))
        uid = _first(q, "uid")
        if uid:
            d = _baidu_detail(uid)
            if d:
                return d
        conv = _bd09mc_to_ll(lng_mc, lat_mc) if lng_mc and lat_mc else None
        if not conv:
            raise LinkError("无法解析百度地图坐标（服务器未配置百度 Key）")
        return {"provider": "baidu", "name": name, "address": "", "lat": conv[0], "lng": conv[1]}

    uid = _first(q, "uid")
    if host.endswith("map.baidu.com") and uid and ("detail" in path or "/poi/" in path):
        d = _baidu_detail(uid)
        if d:
            return d

    m = re.search(r"@([-\d.]+),([-\d.]+)", path)
    if host.endswith("map.baidu.com") and m:
        conv = _bd09mc_to_ll(_f(m.group(1)), _f(m.group(2)))
        if not conv:
            raise LinkError("无法解析百度地图坐标（服务器未配置百度 Key）")
        return {"provider": "baidu", "name": "", "address": "", "lat": conv[0], "lng": conv[1]}

    if host.endswith("map.baidu.com") and path.startswith("/dir"):
        raise LinkError("这是路线分享链接，请分享一个地点")
    return None


def _baidu_detail(uid: str) -> dict | None:
    ak = get_settings().baidu_server_ak
    if not ak:
        return None
    data = baidu_get("https://api.map.baidu.com/place/v2/detail", {"uid": uid, "scope": 2, "output": "json", "ak": ak})
    p = data.get("result") or {}
    if not p.get("location"):
        return None
    loc = p["location"]
    return {
        "provider": "baidu",
        "name": (p.get("name") or "").strip(),
        "address": (p.get("address") or "").strip(),
        "lat": float(loc["lat"]),
        "lng": float(loc["lng"]),
        "province": (p.get("province") or "").strip(),
        "city": (p.get("city") or "").strip(),
        "district": (p.get("area") or "").strip(),
        "phone": p.get("telephone") or "",
    }


def parse_amap_url(url: str) -> dict | None:
    u = urlparse(url)
    host, path, q = u.netloc.lower(), u.path, _q(url)
    if host == "uri.amap.com":
        coord = name = None
        if path == "/marker":
            coord, name = _first(q, "position"), _first(q, "name")
            address = _first(q, "address") or ""
        elif path == "/navigation":
            to = _first(q, "to") or ""
            parts = to.split(",")
            coord, name = ",".join(parts[:2]) if len(parts) >= 2 else None, unquote(parts[2]) if len(parts) >= 3 else None
            address = ""
        elif path == "/search":
            coord, name, address = _first(q, "center"), _first(q, "keyword") or "", ""
        else:
            return None
        if not coord or "," not in coord:
            raise LinkError("链接里没有坐标信息")
        lng_s, lat_s = coord.split(",", 1)
        lng, lat = _f(lng_s), _f(lat_s)
        if lat is None or lng is None:
            raise LinkError("链接里的坐标格式不正确")
        lat, lng = to_bd09(lat, lng, _first(q, "coordinate") or "gcj02")
        return {"provider": "amap", "name": name or "", "address": address, "lat": lat, "lng": lng}

    m = re.search(r"/(?:ssr/)?(?:place|detail)/([A-Z0-9]+)", path, re.I)
    if host.endswith("amap.com") and m:
        poi_id, name = m.group(1), _first(q, "name") or ""
        key = get_settings().amap_web_key
        if key:
            r = httpx.get("https://restapi.amap.com/v3/place/detail", params={"id": poi_id, "key": key}, timeout=10)
            data = r.json()
            pois = data.get("pois") or []
            if pois:
                p = pois[0]
                lng_s, lat_s = (p.get("location") or "0,0").split(",")
                lat, lng = to_bd09(float(lat_s), float(lng_s), "gcj02")
                return {"provider": "amap", "name": (p.get("name") or name).strip(), "address": (p.get("address") or "").strip(), "lat": lat, "lng": lng, "city": (p.get("cityname") or "").strip(), "district": (p.get("adname") or "").strip()}
            raise LinkError(f"高德地图返回错误：{data.get('info')}")
        if not name:
            raise LinkError("这是高德的地点页链接，但链接里没有地点名称；请在高德里改用「分享位置」生成链接")
        return {"provider": "amap", "pending": True, "name": name, "candidates": place_search_items(name, city=None)}
    return None


def detect_provider(url: str) -> str | None:
    host = urlparse(url).netloc.lower()
    if any(host == h or host.endswith("." + h) for h in ("amap.com",)):
        return "amap"
    if any(host == h or host.endswith("." + h) for h in ("baidu.com", "map.baidu.com", "j.map.baidu.com")):
        return "baidu"
    return None


def resolve_share_link(url: str) -> dict:
    url = url.strip()
    if not re.match(r"^https?://", url, re.I):
        url = "https://" + url
    provider = detect_provider(url)
    if provider is None:
        # allow pasted text that contains a link
        m = re.search(r"https?://[\w\-./?%&=:#]+", url)
        if m and detect_provider(m.group(0)):
            url, provider = m.group(0), detect_provider(m.group(0))
        else:
            raise LinkError("暂不支持这个链接，目前支持高德地图和百度地图的分享链接")
    try:
        r = httpx.get(url, headers={"User-Agent": UA, "Accept-Language": "zh-CN,zh;q=0.9"}, timeout=15, follow_redirects=True)
        final = str(r.url)
    except httpx.HTTPError as e:
        raise LinkError(f"打不开这个链接：{e.__class__.__name__}") from e
    parsed = parse_amap_url(final) if provider == "amap" else parse_baidu_url(final)
    if parsed is None:
        parsed = parse_amap_url(url) if provider == "amap" else parse_baidu_url(url)
    if parsed is None:
        raise LinkError("没有从链接里解析出地点信息，请换一种分享方式（分享位置/地点）再试")
    return parsed


# ----------------------------------------------------------------------------- endpoints
@router.get("/convert")
def convert(user: CurrentUser, lat: float, lng: float, coord: str = "wgs84"):
    """Phone GPS (WGS-84) or Amap/Tencent (GCJ-02) coordinates -> BD-09 used by the app."""
    try:
        if coord == "bd09mc":
            conv = _bd09mc_to_ll(lng, lat)
            if not conv:
                raise HTTPException(503, "服务器未配置百度地图 Key")
            return {"lat": conv[0], "lng": conv[1]}
        lat2, lng2 = to_bd09(lat, lng, coord)
    except ValueError as e:
        raise HTTPException(400, str(e))
    return {"lat": lat2, "lng": lng2}


@router.get("/reverse_geocode")
def reverse_geocode(user: CurrentUser, lat: float, lng: float):
    """BD-09 coordinates -> address parts (for 'create shop at my location')."""
    ak = get_settings().baidu_server_ak
    if not ak:
        raise HTTPException(503, "服务器未配置百度地图 Key")
    data = baidu_get("https://api.map.baidu.com/reverse_geocoding/v3/", {"location": f"{lat},{lng}", "output": "json", "coordtype": "bd09ll", "extensions_poi": "1", "ak": ak})
    res = data.get("result") or {}
    ac = res.get("addressComponent") or {}
    pois = [p.get("name") for p in (res.get("pois") or []) if p.get("name")]
    return {
        "address": res.get("formatted_address") or "",
        "province": ac.get("province") or "",
        "city": ac.get("city") or ac.get("province") or "",
        "district": ac.get("district") or ac.get("area") or "",
        "street": " ".join(x for x in (ac.get("street"), ac.get("street_number")) if x),
        "nearby_pois": pois[:5],
    }


@router.post("/import_link")
def import_link(user: CurrentUser, payload: dict):
    url = (payload or {}).get("url") or ""
    if not url.strip():
        raise HTTPException(400, "请粘贴分享链接")
    try:
        return resolve_share_link(url.strip())
    except LinkError as e:
        raise HTTPException(400, str(e))
