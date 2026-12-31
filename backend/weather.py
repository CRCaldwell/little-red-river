"""Weather per river from the National Weather Service, fetched once per collector run for every user.

Writes docs/data/weather/<river id>.json with the same pieces the apps used to fetch themselves
(nearest reporting station's latest observation, 24 hourly and 14 daily forecast periods, radar site),
so thousands of phones read one cached file instead of each calling api.weather.gov ~6 times.

Alerts are NOT published here on purpose: the apps keep reading them live (one small call), because a
flash-flood warning should not wait for the next collector run.

The site per river matches the apps (RiverMap.weatherSite): the map's weatherAnchor if it has one, else the dam.
"""
from __future__ import annotations

import json
import math
import urllib.request
from datetime import datetime, timedelta, timezone
from functools import partial
from pathlib import Path

import net

UA = "ArkansasTailwaters/1.0 (arkansastailwaters.com; github.com/CRCaldwell/little-red-river)"
API = "https://api.weather.gov"

# Only the observation fields the apps read (raw NWS units: degC, km/h, Pa, %).
OBS_FIELDS = ("timestamp", "textDescription", "temperature", "windSpeed", "windGust", "windDirection",
              "relativeHumidity", "barometricPressure")
PERIOD_FIELDS = ("number", "name", "startTime", "endTime", "isDaytime", "temperature", "temperatureUnit",
                 "windSpeed", "windDirection", "shortForecast", "detailedForecast", "probabilityOfPrecipitation", "icon")


def _get(url: str, within: net.Deadline | None = None) -> dict:
    return json.loads(net.fetch(urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/geo+json"}), 20, within))


def miles(a: list[float], b: list[float]) -> float:
    """Great-circle miles between two [lon, lat] pairs (same formula as the apps)."""
    r, p = 3958.8, math.pi / 180
    dlat, dlon = (b[1] - a[1]) * p, (b[0] - a[0]) * p
    h = math.sin(dlat / 2) ** 2 + math.cos(a[1] * p) * math.cos(b[1] * p) * math.sin(dlon / 2) ** 2
    return 2 * r * math.asin(min(1.0, math.sqrt(h)))


def site_for(river_map: dict) -> list[float]:
    """[lon, lat] the apps use for a river's weather."""
    a = river_map.get("weatherAnchor")
    if a and "lat" in a and "lon" in a:
        return [a["lon"], a["lat"]]
    return list(river_map["dam"])


def _trim(period: dict) -> dict:
    return {k: period[k] for k in PERIOD_FIELDS if k in period}


def fetch(site: list[float], now: datetime, get=_get) -> dict:
    lat, lon = f"{site[1]:.4f}", f"{site[0]:.4f}"
    point = get(f"{API}/points/{lat},{lon}")["properties"]
    hourly = get(point["forecastHourly"])["properties"]["periods"][:24]
    daily = get(point["forecast"])["properties"]["periods"][:14]
    stations = get(point["observationStations"])["features"]
    stations.sort(key=lambda f: miles(site, f["geometry"]["coordinates"]))
    station, obs = None, None
    for f in stations[:4]:
        sid = f["properties"]["stationIdentifier"]
        try:
            o = get(f"{API}/stations/{sid}/observations/latest")["properties"]
            t = datetime.fromisoformat(o["timestamp"].replace("Z", "+00:00"))
        except Exception:
            continue
        if now - t < timedelta(hours=2) and (o.get("temperature") or {}).get("value") is not None:
            station = {"id": sid, "name": f["properties"]["name"],
                       "miles": round(miles(site, f["geometry"]["coordinates"]), 1)}
            obs = {k: o.get(k) for k in OBS_FIELDS}
            break
    return {
        "generated_at": now.isoformat(timespec="seconds"),
        "site": site,
        "station": station,
        "observation": obs,
        "hourly": [_trim(p) for p in hourly],
        "daily": [_trim(p) for p in daily],
        "radar_station": point.get("radarStation") or "KLZK",
        "source": "National Weather Service, api.weather.gov",
    }


def publish(rivermaps_dir: Path, out_dir: Path, now: datetime | None = None, get=None) -> list[str]:
    """Write weather/<id>.json for every river map. A river that fails is skipped (the apps then ask NWS
    directly), so one NWS hiccup never breaks the feed. Returns the ids written."""
    now = now or datetime.now(timezone.utc)
    get = get or partial(_get, within=net.Deadline("NWS weather", 120))
    out_dir.mkdir(parents=True, exist_ok=True)
    done = []
    for m in sorted(rivermaps_dir.glob("*.json")):
        try:
            doc = {"river": m.stem, **fetch(site_for(json.loads(m.read_text())), now, get)}
        except Exception as e:
            print(f"warn: weather {m.stem}: {e}")
            continue
        (out_dir / m.name).write_text(json.dumps(doc, separators=(",", ":"), ensure_ascii=False))
        done.append(m.stem)
    return done
