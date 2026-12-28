"""USGS river gauges (flow, stage, water temperature, lake level), fetched once per collector run.

The apps used to call waterservices.usgs.gov/nwis/iv directly. USGS is retiring that service
(wind-down Nov 2026 - Feb 2027, gone Q1 2027), so the server now reads the replacement OGC API at
api.waterdata.usgs.gov and publishes one small file per gauge:

    docs/data/gauges/<site>.json
    {"site": "07359002", "generated_at": "...", "source": "...",
     "series": {"00060": [[epoch_seconds, value], ...], "00010": [...], ...}}

Points are 15-minute for the last 48 hours and hourly before that, 7 days in all. A gauge that fails is
skipped here, and collect.py then publishes the last good copy again.

The API key comes from the USGS_API_KEY environment variable (a repo secret). Without it the API still
answers, at a much lower rate limit. The key is only ever sent to api.waterdata.usgs.gov.
"""
from __future__ import annotations

import json
import os
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from functools import partial
from pathlib import Path

import net

UA = "ArkansasTailwaters/1.0 (arkansastailwaters.com; github.com/CRCaldwell/little-red-river)"
API = "https://api.waterdata.usgs.gov/ogcapi/v1/collections/continuous/items"
KEY_HOST = "api.waterdata.usgs.gov"

# 00060 discharge cfs, 00065 gage height ft, 00010 water temp C, 62614/62615 lake elevation (NGVD29/NAVD88).
PARAMS = ("00060", "00065", "00010", "62614", "62615")
DAYS = 7
FINE_HOURS = 48


def _get(url: str, within: net.Deadline | None = None) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/geo+json"})
    key = os.environ.get("USGS_API_KEY", "").strip()
    if key and urllib.parse.urlsplit(url).hostname == KEY_HOST and url.startswith("https://"):
        req.add_unredirected_header("X-Api-Key", key)  # not sent along when the server points somewhere else
    return json.loads(net.fetch(req, 30, within))


def sites(root: Path) -> list[str]:
    """Every USGS site the apps show: river-map gauges plus water-temperature sites."""
    out: list[str] = []
    for kind, part in (("rivermaps", "gauges"), ("water_temp", "sites")):
        for f in sorted((root / "data" / kind).glob("*.json")):
            try:
                out += [g["usgs"] for g in json.loads(f.read_text()).get(part) or [] if g.get("usgs") and str(g["usgs"]) == g["usgs"]]
            except (ValueError, AttributeError, TypeError) as e:  # one damaged file must not stop the rest
                print(f"warn: gauges of {kind} {f.name}: {e}")
    return list(dict.fromkeys(out))


def _url(site: str) -> str:
    q = {
        "monitoring_location_id": f"USGS-{site}",
        "time": f"P{DAYS}D",
        "skipGeometry": "true",
        "properties": "time,value,parameter_code",
        "limit": "50000",
        "f": "json",
    }
    return API + "?" + urllib.parse.urlencode(q)


def _parse_time(s: str) -> datetime:
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def thin(points: list[tuple[datetime, float]], now: datetime) -> list[tuple[datetime, float]]:
    """Keep every point in the last FINE_HOURS, one per clock hour before that (the last in each hour)."""
    cut = now - timedelta(hours=FINE_HOURS)
    old: dict[datetime, tuple[datetime, float]] = {}
    fine = []
    for t, v in sorted(points):
        if t >= cut:
            fine.append((t, v))
        else:
            old[t.replace(minute=0, second=0, microsecond=0)] = (t, v)
    return list(old.values()) + fine


def fetch(site: str, now: datetime, get=_get) -> dict[str, list[list[float]]]:
    raw: dict[str, list[tuple[datetime, float]]] = {}
    url: str | None = _url(site)
    pages = 0
    while url and pages < 10:
        page = get(url)
        pages += 1
        for f in page.get("features") or []:
            p = f.get("properties") or {}
            code, val, t = p.get("parameter_code"), p.get("value"), p.get("time")
            if code not in PARAMS or val is None or not t:
                continue
            try:
                raw.setdefault(code, []).append((_parse_time(t), float(val)))
            except ValueError:
                continue
        url = next((l.get("href") for l in page.get("links") or [] if l.get("rel") == "next"), None)
    return {code: [[int(t.timestamp()), v] for t, v in thin(pts, now)] for code, pts in raw.items() if pts}


def publish(root: Path, out_dir: Path, now: datetime | None = None, get=None) -> list[str]:
    now = now or datetime.now(timezone.utc)
    get = get or partial(_get, within=net.Deadline("USGS gauges", 120))
    out_dir.mkdir(parents=True, exist_ok=True)
    done = []
    for site in sites(root):
        try:
            series = fetch(site, now, get)
        except Exception as e:  # one bad gauge must not stop the feed
            print(f"gauges: {site} failed: {e}")
            continue
        if not series:
            print(f"gauges: {site} returned no readings")
            continue
        doc = {
            "site": site,
            "generated_at": now.isoformat(timespec="seconds"),
            "source": "USGS Water Data OGC API (api.waterdata.usgs.gov), provisional",
            "series": series,
        }
        (out_dir / f"{site}.json").write_text(json.dumps(doc, separators=(",", ":")))
        done.append(site)
    return done
