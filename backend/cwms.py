"""Minimal client for the USACE CWMS Data API (public, no key, CORS-enabled)."""
from __future__ import annotations

import json
import time
import urllib.parse
import urllib.request

import pandas as pd

BASE = "https://cwms-data.usace.army.mil/cwms-data/timeseries"
UA = "little-red-river-app (github.com/CRCaldwell/little-red-river)"

SERIES = {
    "gen":    "{p}.Energy-Gen_Plant.Total.1Hour.1Hour.CCP-Comp",       # MWh, stamped at hour end
    "plant":  "{p}.Flow-Plant.Ave.1Hour.1Hour.CCP-Comp",               # turbine cfs
    "spill":  "{p}.Flow-Tainter Total.Ave.1Hour.1Hour.Regi-Comp",      # spillway cfs
    "out":    "{p}.Flow-Res Out.Ave.1Hour.1Hour.Regi-Comp",            # total release cfs
    "elev":   "{p}-Headwater.Elev.Inst.1Hour.0.Decodes-rev",           # lake ft
    "tw":     "{p}-Tailwater.Elev-Downstream.Inst.1Hour.0.Decodes-rev",# tailwater ft
    "inflow": "{p}.Flow-Res In.Ave.~1Day.1Day.Adj",                    # daily cfs
    "precip": "{p}.Precip-Basin.Total.~1Day.1Day.Comp-7a",             # daily in
    "fcout":  "{p}.Flow-Res Out.Ave.~1Day.1Day.Forecast",             # USACE daily release forecast, cfs (~5 days ahead, overwritten daily)
}


def fetch(name: str, begin: pd.Timestamp, end: pd.Timestamp, office: str = "SWL", tries: int = 3) -> pd.Series:
    q = urllib.parse.urlencode({
        "name": name, "office": office, "units": "EN", "page-size": 500000,
        "begin": begin.tz_convert("UTC").strftime("%Y-%m-%dT%H:%M:%SZ"),
        "end": end.tz_convert("UTC").strftime("%Y-%m-%dT%H:%M:%SZ"),
    })
    req = urllib.request.Request(f"{BASE}?{q}", headers={"Accept": "application/json;version=2", "User-Agent": UA})
    for k in range(tries):
        try:
            d = json.load(urllib.request.urlopen(req, timeout=120))
            break
        except Exception:
            if k == tries - 1:
                raise
            time.sleep(5 * (k + 1))
    vals = [(t, x) for t, x, *_ in d.get("values") or [] if x is not None]
    s = pd.Series([x for _, x in vals], index=pd.to_datetime([t for t, _ in vals], unit="ms", utc=True), dtype=float)
    return s[~s.index.duplicated()].sort_index()


def series(prefix: str, key: str, begin, end, chunk_years: int = 2) -> pd.Series:
    name = SERIES[key].format(p=prefix)
    begin, end = pd.Timestamp(begin), pd.Timestamp(end)
    parts, t = [], begin
    while t < end:
        u = min(t + pd.DateOffset(years=chunk_years), end)
        try:
            parts.append(fetch(name, t, u))
        except Exception as e:  # one missing series shouldn't kill the run
            print(f"warn: {name} {t.date()}..{u.date()}: {e}")
        t = u
    if not parts:
        return pd.Series(dtype=float, index=pd.DatetimeIndex([], tz="UTC"))
    s = pd.concat(parts)
    return s[~s.index.duplicated()].sort_index()
