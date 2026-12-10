"""Baidu Map server-side helpers (POI search for shop creation, shared HTTP helper)."""
import httpx
from fastapi import APIRouter, HTTPException

from ..config import get_settings
from ..deps import CurrentUser

router = APIRouter(prefix="/api/baidu", tags=["baidu"])

PLACE_URL = "https://api.map.baidu.com/place/v2/search"
STATUS_MSG = {
    0: "正常",
    2: "请求参数无效",
    3: "权限校验失败",
    4: "配额校验失败",
    5: "AK 不存在或者非法",
    101: "服务禁用",
    102: "不通过白名单或者安全码不对",
    201: "AK 校验失败",
    210: "IP 校验失败",
    240: "APP 服务被禁用",
    250: "未授权",
    251: "签名检验失败",
    302: "天配额超限",
    401: "当前并发量超限",
}


def baidu_get(url: str, params: dict) -> dict:
    """GET a Baidu web API and raise a 502 with the Baidu message on any error."""
    try:
        r = httpx.get(url, params=params, timeout=10)
        data = r.json()
    except (httpx.HTTPError, ValueError) as e:
        raise HTTPException(502, f"百度地图服务暂时不可用：{e.__class__.__name__}") from e
    status_code = data.get("status")
    if status_code not in (0, None):
        msg = data.get("message") or data.get("msg") or STATUS_MSG.get(status_code, "未知错误")
        raise HTTPException(502, f"百度地图返回错误 {status_code}：{msg}")
    return data


def _poi_item(p: dict) -> dict | None:
    loc = p.get("location") or {}
    name = (p.get("name") or "").strip()
    city = (p.get("city") or "").strip()
    province = (p.get("province") or "").strip()
    area = (p.get("area") or p.get("district") or "").strip()
    # Nationwide queries return province/city aggregate rows (name == city/province) that are not places.
    if not name or name in (city, province, area) or (name.endswith(("省", "市", "自治区")) and not p.get("uid")):
        return None
    if loc.get("lat") is None or loc.get("lng") is None:
        return None
    detail = p.get("detail_info") if isinstance(p.get("detail_info"), dict) else {}
    return {
        "name": name,
        "address": p.get("address"),
        "province": province,
        "city": city,
        "district": area,
        "lat": loc.get("lat"),
        "lng": loc.get("lng"),
        "uid": p.get("uid"),
        "phone": p.get("telephone"),
        "tag": detail.get("tag"),
        "price": detail.get("price"),
    }


def place_search_items(q: str, city: str | None = None, lat: float | None = None, lng: float | None = None) -> list[dict]:
    ak = get_settings().baidu_server_ak
    if not ak:
        raise HTTPException(503, "服务器未配置百度地图 Key")
    q = q.strip()
    if not q:
        return []
    params = {"query": q, "output": "json", "ak": ak, "page_size": 10, "page_num": 0, "scope": 2}
    if lat is not None and lng is not None:
        params["location"] = f"{lat},{lng}"
        params["radius"] = 5000
        if city:
            params["region"] = city
    else:
        params["region"] = city or "全国"
    data = baidu_get(PLACE_URL, params)
    items = []
    for p in data.get("results") or []:
        item = _poi_item(p)
        if item:
            items.append(item)
    return items


@router.get("/place_search")
def place_search(user: CurrentUser, q: str, city: str | None = None, lat: float | None = None, lng: float | None = None):
    if not q.strip():
        raise HTTPException(400, "请输入要搜索的地点")
    return {"items": place_search_items(q, city, lat, lng)}
