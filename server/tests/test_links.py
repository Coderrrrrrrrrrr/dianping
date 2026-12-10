"""Share-link resolution and coordinate conversion tests (HTTP mocked; pure functions only)."""
import httpx
import pytest

from app.geo import to_bd09
from app.routers import links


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
    from app.config import get_settings

    monkeypatch.setattr(get_settings(), "baidu_server_ak", "test")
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
    from app.config import get_settings

    monkeypatch.setattr(get_settings(), "amap_web_key", "")
    monkeypatch.setattr(links, "place_search_items", lambda q, city=None: [{"name": q, "lat": 1.0, "lng": 2.0}])
    r = links.parse_amap_url("https://www.amap.com/ssr/place/B03670723B?id=B03670723B&name=%E6%98%86%E6%98%8E%E5%B8%82%E7%AC%AC%E4%B8%89%E4%BA%BA%E6%B0%91%E5%8C%BB%E9%99%A2%E5%90%B4%E4%BA%95%E9%99%A2%E5%8C%BA")
    assert r["pending"] is True and r["name"] == "昆明市第三人民医院吴井院区" and r["candidates"][0]["name"].startswith("昆明市")


def test_detect_provider_and_pasted_text():
    assert links.detect_provider("https://surl.amap.com/abc123") == "amap"
    assert links.detect_provider("https://j.map.baidu.com/ab/cd") == "baidu"
    assert links.detect_provider("https://example.com/x") is None
