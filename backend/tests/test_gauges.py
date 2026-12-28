from datetime import datetime, timedelta, timezone
import urllib.request
from pathlib import Path
import io
import json

import gauges

NOW = datetime(2026, 12, 13, 18, 0, tzinfo=timezone.utc)


def _feature(code, minutes_ago, value):
    t = (NOW - timedelta(minutes=minutes_ago)).isoformat().replace("+00:00", "Z")
    return {"properties": {"parameter_code": code, "time": t, "value": value}}


def test_fetch_filters_thins_and_pages():
    page1 = {"features": [_feature("00060", m, 500 + m) for m in range(0, 7 * 24 * 60, 15)],
             "links": [{"rel": "next", "href": "https://api.waterdata.usgs.gov/next"}]}
    page2 = {"features": [_feature("00010", 0, "9.5"), _feature("00095", 0, 300), _feature("00065", 5, None)],
             "links": []}
    calls = []

    def get(url):
        calls.append(url)
        return page1 if len(calls) == 1 else page2

    s = gauges.fetch("07359002", NOW, get)
    assert "monitoring_location_id=USGS-07359002" in calls[0] and len(calls) == 2
    assert set(s) == {"00060", "00010"}          # unknown code and null value dropped
    assert s["00010"] == [[int(NOW.timestamp()), 9.5]]
    flow = s["00060"]
    assert flow == sorted(flow)
    # 48 h of 15-min points (193 incl. both ends) + ~one per hour for the 5 days before
    assert 190 <= len(flow) <= 193 + 5 * 24 + 1


def test_key_only_sent_to_usgs(monkeypatch):
    seen = {}

    def fake(req, timeout):
        seen[req.full_url] = req.get_header("X-api-key")
        return io.BytesIO(b"{}")

    monkeypatch.setenv("USGS_API_KEY", "k")
    monkeypatch.setattr(gauges.urllib.request, "urlopen", fake)
    gauges._get("https://api.waterdata.usgs.gov/x")
    gauges._get("https://example.com/x")
    assert seen["https://api.waterdata.usgs.gov/x"] == "k"
    assert seen["https://example.com/x"] is None


def test_key_does_not_follow_a_redirect(monkeypatch):
    """urllib repeats a request's headers wherever the server sends it (R2-08)."""
    sent = []
    monkeypatch.setenv("USGS_API_KEY", "k")
    monkeypatch.setattr(gauges.net, "fetch", lambda req, *a: sent.append(req) or b"{}")
    gauges._get("https://api.waterdata.usgs.gov/x")
    there = urllib.request.HTTPRedirectHandler().redirect_request(sent[0], None, 302, "Found", {}, "https://example.com/x")
    assert sent[0].get_header("X-api-key") == "k" and there.get_header("X-api-key") is None
    assert there.get_header("User-agent") == gauges.UA


def test_sites_lists_map_and_temp_gauges(tmp_path: Path):
    (tmp_path / "data/rivermaps").mkdir(parents=True)
    (tmp_path / "data/water_temp").mkdir(parents=True)
    (tmp_path / "data/rivermaps/a.json").write_text(json.dumps({"gauges": [{"usgs": "1"}, {"usgs": "2"}]}))
    (tmp_path / "data/water_temp/a.json").write_text(json.dumps({"sites": [{"usgs": "2"}, {"usgs": "3"}]}))
    assert gauges.sites(tmp_path) == ["1", "2", "3"]
