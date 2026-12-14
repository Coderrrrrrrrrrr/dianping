"""Share-link resolution and coordinate conversion tests (HTTP mocked; no network)."""
import httpx
import pytest

from app.geo import to_bd09
from app.routers import links

AMAP_SURL = "https://surl.amap.com/2mDV9CV41t356"
# the real redirect chain of that link (2026-12-14): everything useful sits in the wb.amap.com hop
AMAP_CHAIN = [
    AMAP_SURL,
    "https://wb.amap.com/?p=B036705HAG%2C25.002683755048203%2C102.72491991519927%2C%E8%88%AA%E7%A9%BA%E5%B0%8F%E5%8C%BA%2C%E6%97%A5%E6%96%B0%E8%B7%AF2280%E5%8F%B7",
    "http://www.amap.com/?p=B036705HAG,25.002683755048203,102.72491991519927,%E8%88%AA%E7%A9%BA%E5%B0%8F%E5%8C%BA,%E6%97%A5%E6%96%B0%E8%B7%AF2280%E5%8F%B7",
    "https://www.amap.com/__amap_cookie_probe/?p=B036705HAG,25.002683755048203,102.72491991519927,x",
    "https://www.amap.com/ssr/place/B036705HAG",
]
BAIDU_SURL = "https://j.map.baidu.com/9c/UtEK"
BAIDU_UID = "b44d7f8298c9b19ec4effb2c"
BAIDU_CHAIN = [BAIDU_SURL, f"https://map.baidu.com/?newmap=1&s=inf%26uid%3D{BAIDU_UID}&sharecallbackflag=poiDetailPage"]


def _resp(url, status=302, location=None):
    return httpx.Response(status, headers={"location": location} if location else {}, request=httpx.Request("GET", url))


def _chain(*urls):
    """A landing response whose `history` is the redirect chain urls[0] -> ... -> urls[-1]."""
    final = _resp(urls[-1], 200)
    final.history = [_resp(u, 302, n) for u, n in zip(urls[:-1], urls[1:])]
    return final


def _settings(monkeypatch, **values):
    from app.config import get_settings

    s = get_settings()
    for k, v in values.items():
        monkeypatch.setattr(s, k, v)
    return s


def test_geo_conversion_offsets():
    # Tiananmen area: WGS-84 -> BD-09 shifts ~0.0125 deg east, ~0.0088 deg north (well-known offset)
    lat, lng = to_bd09(39.9075, 116.3914, "wgs84")
    assert 0.010 < lng - 116.3914 < 0.016
    assert 0.006 < lat - 39.9075 < 0.012
    # out of China: unchanged
    assert to_bd09(35.6762, 139.6503, "wgs84") == (35.6762, 139.6503)
    # identity for bd09ll
    assert to_bd09(39.9, 116.4, "bd09ll") == (39.9, 116.4)


def test_parse_baidu_marker_link():
    r = links.parse_baidu_url("https://api.map.baidu.com/marker?location=39.915,116.404&title=%E5%A4%A9%E5%AE%89%E9%97%A8&content=%E5%B9%BF%E5%9C%BA&output=html&coord_type=bd09ll")
    assert r["name"] == "天安门" and r["lat"] == 39.915 and r["lng"] == 116.404 and r["provider"] == "baidu"
    r = links.parse_baidu_url("https://api.map.baidu.com/marker?location=39.9075,116.3914&title=x&coord_type=wgs84ll")
    assert r["lat"] > 39.913 and r["lng"] > 116.40  # converted to BD-09


def test_parse_baidu_mercator_link(monkeypatch):
    def fake_get(url, params=None, **kw):
        assert params["from"] == 6 and params["to"] == 5
        return httpx.Response(200, json={"status": 0, "result": [{"x": 116.4039, "y": 39.9151}]})

    monkeypatch.setattr(httpx, "get", fake_get)

    _settings(monkeypatch, baidu_server_ak="test")
    r = links.parse_baidu_url("https://map.baidu.com/poi/%E5%A4%A9%E5%AE%89%E9%97%A8/@12958175.21,4825925.39,19z")
    assert r["name"] == "天安门" and abs(r["lat"] - 39.9151) < 1e-6 and abs(r["lng"] - 116.4039) < 1e-6


def test_parse_amap_links():
    r = links.parse_amap_url("https://uri.amap.com/marker?position=116.481,39.99&name=%E6%9C%9B%E4%BA%AC&src=mypage&coordinate=gaode&callnative=1")
    assert r["name"] == "望京" and r["lat"] > 39.99 and r["lng"] > 116.481
    r = links.parse_amap_url("https://uri.amap.com/navigation?to=116.481,39.99,%E6%9C%9B%E4%BA%ACSOHO&mode=car")
    assert r["name"] == "望京SOHO"
    with pytest.raises(links.LinkError):
        links.parse_amap_url("https://uri.amap.com/marker?name=x")


def test_amap_place_page_falls_back_to_baidu_candidates(monkeypatch):
    _settings(monkeypatch, amap_web_key="")
    monkeypatch.setattr(links, "place_search_items", lambda q, city=None: [{"name": q, "lat": 1.0, "lng": 2.0}])
    r = links.parse_amap_url("https://www.amap.com/ssr/place/B03670723B?id=B03670723B&name=%E6%98%86%E6%98%8E%E5%B8%82%E7%AC%AC%E4%B8%89%E4%BA%BA%E6%B0%91%E5%8C%BB%E9%99%A2%E5%90%B4%E4%BA%95%E9%99%A2%E5%8C%BA")
    assert r["pending"] is True and r["name"] == "昆明市第三人民医院吴井院区" and r["candidates"][0]["name"].startswith("昆明市")


def test_detect_provider_and_pasted_text():
    assert links.detect_provider("https://surl.amap.com/abc123") == "amap"
    assert links.detect_provider("https://j.map.baidu.com/ab/cd") == "baidu"
    assert links.detect_provider("https://apis.map.qq.com/uri/v1/marker") == "tencent"
    assert links.detect_provider("https://example.com/x") is None


def test_extract_url_and_name_from_share_text():
    # the exact text the Amap app copies: name / type / address / short link
    assert links.extract_url("航空小区\n住宅区\n日新路2280号\nhttps://surl.amap.com/2mDV9CV41t356") == AMAP_SURL
    # Chinese glued behind the link must not be swallowed; scheme-less links get one
    assert links.extract_url("【百度地图】航空小区 https://j.map.baidu.com/9c/UtEK复制打开链接。") == BAIDU_SURL
    assert links.extract_url("surl.amap.com/2mDV9CV41t356") == AMAP_SURL
    assert links.extract_url("随便一段没有链接的文字") is None
    # raw commas inside a URL must not cut it (regression: Tencent / Baidu marker coordinates)
    tencent = "https://apis.map.qq.com/uri/v1/marker?marker=coord:25.002684,102.724920;title:%E8%88%AA%E7%A9%BA%E5%B0%8F%E5%8C%BA;addr:x&referer=x"
    assert links.extract_url("【腾讯地图】航空小区 " + tencent) == tencent
    assert links.extract_url("https://api.map.baidu.com/marker?location=39.915,116.404&title=x。") == "https://api.map.baidu.com/marker?location=39.915,116.404&title=x"
    assert links.text_name("航空小区\n住宅区\n日新路2280号\nhttps://surl.amap.com/x") == "航空小区"
    assert links.text_name("【百度地图】航空小区\nhttps://j.map.baidu.com/x") == "航空小区"
    assert links.text_name("https://surl.amap.com/x") == ""


def test_amap_short_link_reads_the_intermediate_hop(monkeypatch):
    calls = []

    def fake_get(url, **kw):
        calls.append(url)
        assert kw["follow_redirects"] is True
        return _chain(*AMAP_CHAIN)

    monkeypatch.setattr(httpx, "get", fake_get)
    r = links.resolve_share_link("航空小区\n住宅区\n日新路2280号\n" + AMAP_SURL)
    assert calls == [AMAP_SURL]
    assert r["provider"] == "amap" and r["name"] == "航空小区" and r["address"] == "日新路2280号"
    assert 25.0026 < r["lat"] < 25.0095 and 102.7249 < r["lng"] < 102.7315  # GCJ-02 -> BD-09
    assert "city" not in r and "uid" not in r  # no Baidu key here -> no reverse geocoding; an Amap POI id is not a Baidu uid


def test_link_gets_city_from_reverse_geocoding(monkeypatch):
    _settings(monkeypatch, baidu_server_ak="test")

    def fake_baidu_get(url, params):
        assert "reverse_geocoding" in url and params["coordtype"] == "bd09ll"
        return {"result": {"formatted_address": "云南省昆明市官渡区日新路2280号", "addressComponent": {"city": "昆明市", "district": "官渡区"}}}

    monkeypatch.setattr(links, "baidu_get", fake_baidu_get)
    monkeypatch.setattr(httpx, "get", lambda url, **kw: _chain(*AMAP_CHAIN))
    r = links.resolve_share_link(AMAP_SURL)
    assert r["city"] == "昆明市" and r["district"] == "官渡区"
    assert r["address"] == "日新路2280号"  # what the share carried is kept, reverse geocoding only fills gaps


def test_baidu_short_link_finds_the_uid_inside_s(monkeypatch):
    _settings(monkeypatch, baidu_server_ak="test")

    def fake_baidu_get(url, params):
        assert "place/v2/detail" in url and params["uid"] == BAIDU_UID
        return {"result": {"name": "悦云天地购物公园", "address": "昆明市西山区前卫西路", "location": {"lat": 24.99, "lng": 102.70}, "city": "昆明市", "area": "西山区", "telephone": "0871-12345678"}}

    monkeypatch.setattr(links, "baidu_get", fake_baidu_get)
    monkeypatch.setattr(httpx, "get", lambda url, **kw: _chain(*BAIDU_CHAIN))
    r = links.resolve_share_link("【百度地图】悦云天地购物公园\n" + BAIDU_SURL)
    assert r["provider"] == "baidu" and r["name"] == "悦云天地购物公园" and r["uid"] == BAIDU_UID
    assert (r["lat"], r["lng"], r["city"], r["district"]) == (24.99, 102.70, "昆明市", "西山区") and r["phone"] == "0871-12345678"
    # the same uid spelled out in the path of a mobile page is understood too
    monkeypatch.setattr(httpx, "get", lambda url, **kw: _resp(url, 200))
    r = links.resolve_share_link(f"https://map.baidu.com/mobile/webapp/place/detail/foo=bar&uid={BAIDU_UID}")
    assert r["name"] == "悦云天地购物公园"


def test_baidu_search_share_gives_candidates(monkeypatch):
    monkeypatch.setattr(links, "place_search_items", lambda q, city=None: [{"name": q, "lat": 1.0, "lng": 2.0}] if q == "翠湖" else [])
    monkeypatch.setattr(httpx, "get", lambda url, **kw: _chain("https://j.map.baidu.com/aa/bb", "https://map.baidu.com/?newmap=1&s=s%26wd%3D%E7%BF%A0%E6%B9%96%26c%3D68"))
    r = links.resolve_share_link("https://j.map.baidu.com/aa/bb")
    assert r["pending"] is True and r["name"] == "翠湖" and r["candidates"][0]["name"] == "翠湖"


def test_amap_place_page_uses_the_name_from_the_share_text(monkeypatch):
    _settings(monkeypatch, amap_web_key="")
    monkeypatch.setattr(links, "place_search_items", lambda q, city=None: [{"name": q + "店", "lat": 1.0, "lng": 2.0}])
    monkeypatch.setattr(httpx, "get", lambda url, **kw: _resp(url, 200))
    r = links.resolve_share_link("航空小区\nhttps://www.amap.com/place/B036705HAG")
    assert r["pending"] is True and r["name"] == "航空小区" and r["candidates"][0]["name"] == "航空小区店"


def test_tencent_marker_link(monkeypatch):
    share = "https://apis.map.qq.com/uri/v1/marker?marker=coord:25.002684,102.724920;title:%E8%88%AA%E7%A9%BA%E5%B0%8F%E5%8C%BA;addr:%E6%97%A5%E6%96%B0%E8%B7%AF2280%E5%8F%B7&referer=x"
    landing = "https://map.qq.com?isopeninfowin=1&markertype=1&name=default&pointx=102.724920&pointy=25.002684"
    seen = []

    def fake_get(url, **kw):
        seen.append(url)
        return _chain(share, landing)

    monkeypatch.setattr(httpx, "get", fake_get)
    r = links.resolve_share_link("【腾讯地图】航空小区 " + share)
    assert seen == [share]  # the whole URI is requested, commas included
    assert r["provider"] == "tencent" and r["name"] == "航空小区" and r["address"] == "日新路2280号"
    assert 25.0026 < r["lat"] < 25.0095 and 102.7249 < r["lng"] < 102.7315


def test_link_errors(monkeypatch):
    with pytest.raises(links.LinkError, match="没有找到链接"):
        links.resolve_share_link("随便一段没有链接的文字")
    with pytest.raises(links.LinkError, match="暂不支持"):
        links.resolve_share_link("https://example.com/x")

    def boom(url, **kw):
        raise httpx.ConnectTimeout("slow")

    monkeypatch.setattr(httpx, "get", boom)
    with pytest.raises(links.LinkError, match="打不开这个链接"):
        links.resolve_share_link(AMAP_SURL)
