"""Resolve share links - or a whole pasted share text - from Amap / Baidu Maps / Tencent Maps into a place
name, address and BD-09 coordinates.

Short links are followed through their redirects and EVERY hop is offered to the parsers, because the useful
data usually sits in an intermediate hop rather than in the landing page (which is an empty JS shell):

    surl.amap.com/xxxx          -> wb.amap.com/?p=<poi_id>,<lat>,<lng>,<name>,<address>  -> www.amap.com/ssr/place/<id>
    j.map.baidu.com/x/y         -> map.baidu.com/?newmap=1&s=inf%26uid%3D<uid>            (uid inside the encoded `s`)

Also understood: uri.amap.com/marker|navigation|search, ditu.amap.com/regeo, amap.com/place/<id>?name=...,
api.map.baidu.com/marker|geocoder, map.baidu.com/poi/<name>/@lng_mc,lat_mc, any Baidu URL carrying a uid,
Baidu search shares (s=...wd=...), apis.map.qq.com/uri/v1/marker and map.qq.com?pointx=&pointy=.
Whenever coordinates are known but the city is not, it is filled in with Baidu reverse geocoding.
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
HEADERS = {"User-Agent": UA, "Accept-Language": "zh-CN,zh;q=0.9"}
# ASCII only on purpose: with the Unicode \w class, Chinese text glued behind the link would be swallowed.
# The comma matters: Baidu marker links and Tencent URIs carry raw `lat,lng` pairs.
URL_RE = re.compile(r"https?://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+;=,%]+", re.I)
BARE_RE = re.compile(r"((?:[A-Za-z0-9-]+\.)+(?:amap|baidu)\.com/[^\s，。；！]+)", re.I)
BAIDU_UID_RE = re.compile(r"uid=([0-9A-Fa-f]{16,32})")
PROVIDER_HOSTS = {
    "amap": ("amap.com",),
    "baidu": ("baidu.com",),
    "tencent": ("map.qq.com", "apis.map.qq.com", "surl.map.qq.com"),
}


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


def _in_china(lat: float, lng: float) -> bool:
    return 3.0 < lat < 54.5 and 73.0 < lng < 136.5


def extract_url(text: str) -> str | None:
    """First map link inside pasted text; accepts a bare `surl.amap.com/xxx` without the scheme too."""
    m = URL_RE.search(text)
    if m:
        return m.group(0).rstrip(".,;:!?)]}'\"")
    m = BARE_RE.search(text)
    return f"https://{m.group(1)}" if m else None


def text_name(text: str) -> str:
    """Place name from the non-link lines of a share text, e.g. 航空小区 / 住宅区 / 日新路2280号 / <link>."""
    for line in text.splitlines():
        s = re.sub(r"【[^】]*】", "", line).strip()
        if not s or URL_RE.search(line) or BARE_RE.search(line) or len(s) > 40:
            continue
        return s
    return ""


def detect_provider(url: str) -> str | None:
    host = urlparse(url).netloc.lower()
    for provider, hosts in PROVIDER_HOSTS.items():
        if any(host == h or host.endswith("." + h) for h in hosts):
            return provider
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


def _reverse_geocode(lat: float, lng: float) -> dict:
    """BD-09 -> address parts; empty dict when the server has no Baidu key or the call fails."""
    ak = get_settings().baidu_server_ak
    if not ak:
        return {}
    try:
        data = baidu_get("https://api.map.baidu.com/reverse_geocoding/v3/", {"location": f"{lat},{lng}", "output": "json", "coordtype": "bd09ll", "extensions_poi": "0", "ak": ak})
    except HTTPException:
        return {}
    res = data.get("result") or {}
    ac = res.get("addressComponent") or {}
    return {
        "address": res.get("formatted_address") or "",
        "city": ac.get("city") or ac.get("province") or "",
        "district": ac.get("district") or ac.get("area") or "",
    }


# ----------------------------------------------------------------------------- Baidu
def parse_baidu_url(url: str) -> dict | None:
    u = urlparse(url)
    host, path, q = u.netloc.lower(), u.path, _q(url)
    if not host.endswith("baidu.com"):
        return None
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
    if m:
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

    # `s` is a query string in disguise: s=inf&uid=... (a place), s=s&wd=... (a search), s=con... (a route)
    inner = parse_qs(_first(q, "s") or "")
    uid = _first(q, "uid") or _first(inner, "uid") or (BAIDU_UID_RE.search(url).group(1) if BAIDU_UID_RE.search(url) else None)
    if uid:
        if not get_settings().baidu_server_ak:
            raise LinkError("服务器未配置百度地图 Key，无法查询这个地点")
        d = _baidu_detail(uid)
        if d:
            return d
        raise LinkError("百度地图里没有查到这个地点，请手动录入")

    if path.startswith("/dir"):
        raise LinkError("这是路线分享链接，请分享一个地点")

    wd = _first(inner, "wd") or _first(q, "wd")
    if wd:
        return {"provider": "baidu", "pending": True, "name": wd, "candidates": place_search_items(wd, city=None)}

    m = re.search(r"@([-\d.]+),([-\d.]+)", path)
    if m:
        conv = _bd09mc_to_ll(_f(m.group(1)), _f(m.group(2)))
        if not conv:
            raise LinkError("无法解析百度地图坐标（服务器未配置百度 Key）")
        return {"provider": "baidu", "name": "", "address": "", "lat": conv[0], "lng": conv[1]}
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
        "city": (p.get("city") or "").strip(),
        "district": (p.get("area") or "").strip(),
        "uid": uid,
        "phone": p.get("telephone") or "",
    }


# ----------------------------------------------------------------------------- Amap
def _parse_amap_p(p: str) -> dict:
    """`wb.amap.com/?p=<poi_id>,<lat>,<lng>,<name>,<address>` - the hop every Amap short link goes through."""
    tokens = p.split(",")
    for i in range(len(tokens) - 1):
        lat, lng = _f(tokens[i]), _f(tokens[i + 1])
        if lat is not None and lng is not None and _in_china(lat, lng):
            name = tokens[i + 2].strip() if len(tokens) > i + 2 else ""
            address = ",".join(tokens[i + 3:]).strip()
            lat, lng = to_bd09(lat, lng, "gcj02")
            return {"provider": "amap", "name": name, "address": address, "lat": lat, "lng": lng}
    raise LinkError("高德链接里的位置信息不完整")


def parse_amap_url(url: str) -> dict | None:
    u = urlparse(url)
    host, path, q = u.netloc.lower(), u.path, _q(url)
    if not host.endswith("amap.com"):
        return None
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

    p = _first(q, "p")
    if p:
        return _parse_amap_p(p)

    lat, lng = _f(_first(q, "lat")), _f(_first(q, "lng"))
    if lat is not None and lng is not None and _in_china(lat, lng):  # ditu.amap.com/regeo?lng=..&lat=..&name=..
        lat, lng = to_bd09(lat, lng, "gcj02")
        return {"provider": "amap", "name": _first(q, "name") or "", "address": _first(q, "address") or _first(q, "addr") or "", "lat": lat, "lng": lng}

    m = re.search(r"/(?:ssr/)?(?:place|detail)/([A-Z0-9]+)", path, re.I)
    if m:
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
            raise LinkError("这是高德的地点页链接，但链接里没有地点名称")
        return {"provider": "amap", "pending": True, "name": name, "candidates": place_search_items(name, city=None)}
    return None


# ----------------------------------------------------------------------------- Tencent
def parse_tencent_url(url: str) -> dict | None:
    u = urlparse(url)
    host, path, q = u.netloc.lower(), u.path, _q(url)
    if not host.endswith("qq.com"):
        return None
    marker = _first(q, "marker")
    if path.startswith("/uri/v1/") and marker:
        # marker=coord:<lat>,<lng>;title:<name>;addr:<address>
        parts = {}
        for seg in marker.split(";"):
            if ":" in seg:
                k, v = seg.split(":", 1)
                parts[k.strip()] = v.strip()
        coord = parts.get("coord") or ""
        if "," not in coord:
            raise LinkError("链接里没有坐标信息")
        lat_s, lng_s = coord.split(",", 1)
        lat, lng = _f(lat_s), _f(lng_s)
        if lat is None or lng is None:
            raise LinkError("链接里的坐标格式不正确")
        lat, lng = to_bd09(lat, lng, "gcj02")
        return {"provider": "tencent", "name": parts.get("title") or _first(q, "name") or "", "address": parts.get("addr") or "", "lat": lat, "lng": lng}
    lat, lng = _f(_first(q, "pointy")), _f(_first(q, "pointx"))
    if lat is not None and lng is not None and _in_china(lat, lng):
        lat, lng = to_bd09(lat, lng, "gcj02")
        name = _first(q, "name") or ""
        return {"provider": "tencent", "name": "" if name == "default" else name, "address": _first(q, "addr") or "", "lat": lat, "lng": lng}
    if host in PROVIDER_HOSTS["tencent"] or host.endswith(".map.qq.com"):
        raise LinkError("暂不支持这个腾讯地图链接，请在腾讯地图里用「分享位置」生成链接后再试")
    return None


# ----------------------------------------------------------------------------- resolution
PARSERS = {"amap": parse_amap_url, "baidu": parse_baidu_url, "tencent": parse_tencent_url}


def _fetch_chain(url: str) -> list[str]:
    """Follows the redirects and returns the request URL of every hop, the landing page last."""
    r = httpx.get(url, headers=HEADERS, timeout=12, follow_redirects=True)
    hops = [str(h.url) for h in r.history] + [str(r.url)]
    return list(dict.fromkeys(hops))


def _complete(result: dict, text: str) -> dict:
    """Fills what the link did not carry: the place name from the share text, the city / district by reverse geocoding."""
    if result.get("pending"):
        return result
    if not (result.get("name") or "").strip():
        n = text_name(text)
        if n:
            result["name"] = n
    if result.get("lat") and result.get("lng"):
        result["lat"], result["lng"] = round(result["lat"], 6), round(result["lng"], 6)  # ~0.1 m: enough, and readable in the form
        if not (result.get("city") or result.get("district")):
            geo = _reverse_geocode(result["lat"], result["lng"])
            for k in ("city", "district", "address"):
                if geo.get(k) and not result.get(k):
                    result[k] = geo[k]
    return result


def resolve_share_link(text: str) -> dict:
    url = extract_url(text)
    if not url:
        raise LinkError("没有找到链接，请粘贴高德 / 百度 / 腾讯地图的分享链接或整段分享文字")
    provider = detect_provider(url)
    if provider is None:
        raise LinkError("暂不支持这个链接，目前支持高德地图、百度地图和腾讯地图的分享链接")
    try:
        hops = _fetch_chain(url)
    except httpx.HTTPError as e:
        raise LinkError(f"打不开这个链接（{e.__class__.__name__}），请检查网络后重试") from e
    parser = PARSERS[provider]
    problems: list[str] = []
    for hop in hops:
        try:
            parsed = parser(hop)
        except LinkError as e:
            problems.append(str(e))
            continue
        if parsed:
            return _complete(parsed, text)
    if provider == "amap" and text_name(text):
        # an Amap place page without a name in the URL: look the share text's name up in Baidu instead
        m = re.search(r"/(?:ssr/)?place/[A-Z0-9]+", hops[-1] if hops else url, re.I)
        if m:
            return {"provider": "amap", "pending": True, "name": text_name(text), "candidates": place_search_items(text_name(text), city=None)}
    raise LinkError(problems[-1] if problems else "没有从链接里解析出地点信息，请换一种分享方式（分享地点 / 位置）再试")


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
