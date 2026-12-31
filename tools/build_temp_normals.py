#!/usr/bin/env python3
"""Water-temperature gauges per river and their normal range by day of year.

Writes data/water_temp/<river>.json: the USGS sites that report water temperature
(parameter 00010), with day-of-year 10th/50th/90th percentiles of daily mean
temperature (F) from USGS daily values, smoothed over +/-7 days. The app reads
live readings from USGS IV and draws them against this band.

USGS has no daily values for some gauges. The Corps of Engineers keeps hourly readings of the one below Bull Shoals Dam
since 1995 (the same probe: over a week in Dec 2026 the two agreed within 0.1 F on average, the Corps' clock an hour
later), so its daily means are made from those. The probes below that dam give no readings from February to April.

Usage: python tools/build_temp_normals.py [river ...]     (no river = all of them)
Re-run a few times a year; it needs only waterservices.usgs.gov and cwms-data.usace.army.mil.
"""
import json, pathlib, sys, urllib.request
import pandas as pd, numpy as np

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "backend"))
import cwms  # noqa: E402

RIVERS = {
    "greers_ferry": [("07076000", "Below Greers Ferry Dam, by the JFK Park hatchery", 0.2),
                     ("07076517", "Below the trout water, at Dewey (several miles below Pangburn)", None)],
    "bull_shoals": [("07054502", "Below Bull Shoals Dam, at the State Park", 0.7),
                    ("07054527", "Mile 3 below Bull Shoals Dam, above Gaston's", 3.0),
                    ("07060500", "At Calico Rock, mile 60 below Bull Shoals Dam", 60.3)],
    "norfork": [("07060000", "Below Norfork Dam, just above Dry Run Creek", 0.3)],
    "beaver": [("07049691", "Below Beaver Dam, at the dam outlet", 0.0)],
    "ouachita": [("07359002", "Below Remmel Dam", None)],
}
START = "1995-01-01"
CORPS = {"07054502": "Bull_Shoals_Dam-Tailwater_Right_Bank.Temp-Water.Inst.1Hour.0.Decodes-rev"}
MIN_YEARS = 10  # for the Corps' record, whose edges (January, May) have readings in only some years

def dv(site):
    url = (f"https://waterservices.usgs.gov/nwis/dv/?format=json&sites={site}&parameterCd=00010"
           f"&statCd=00003&startDT={START}")
    req = urllib.request.Request(url, headers={"User-Agent": "arkansas-tailwaters/1.0"})
    d = json.load(urllib.request.urlopen(req, timeout=120))
    rows = []
    for ts in d["value"]["timeSeries"]:
        for v in ts["values"][0]["value"]:
            try:
                rows.append((v["dateTime"][:10], float(v["value"])))
            except ValueError:
                pass
    s = pd.Series(dict(rows), dtype=float)
    s.index = pd.to_datetime(s.index)
    return s[(s > -5) & (s < 40)] * 9 / 5 + 32

def corps_dv(name):
    """Daily mean temperature (F) from the Corps' hourly readings, without the faulty ones."""
    now, parts = pd.Timestamp.now(tz="UTC"), []
    for y in range(int(START[:4]), now.year + 1, 4):
        begin = pd.Timestamp(f"{y}-01-01", tz="UTC")
        parts.append(cwms.fetch(name, begin, min(begin + pd.DateOffset(years=4), now)))
    return daily(pd.concat(parts))

def daily(h):
    """Daily means of hourly readings (F). A probe that is out of order reports 0, 32, -146 or 1600 F, or jumps for a day."""
    h = h[~h.index.duplicated()].sort_index().tz_convert("America/Chicago")
    h = h[(h > 35) & (h < 75)]
    days = h.groupby(h.index.normalize().tz_localize(None))
    s = days.mean()[days.count() >= 12]
    return s[(s - s.rolling("15D", center=True).median()).abs() <= 6]

for river in sys.argv[1:] or RIVERS:
    sites = RIVERS[river]
    out = {"river": river, "updated": pd.Timestamp.today().strftime("%Y-%m-%d"),
           "source": "USGS NWIS daily mean water temperature (parameter 00010)", "units": "F", "sites": []}
    for site, name, mile in sites:
        s = corps_dv(CORPS[site]) if site in CORPS else dv(site)
        if len(s) < 365:
            out["sites"].append({"usgs": site, "name": name, "mile": mile, "years": None, "days": int(len(s)),
                                 "normal_by_doy": None, "note": "Live readings only (no daily history at USGS)"})
            print(river, site, "live only"); continue
        doy = np.minimum(np.asarray(s.index.dayofyear), 365)
        bands = []
        for day in range(1, 366):
            w = [(day + k - 1) % 365 + 1 for k in range(-7, 8)]
            x = s[np.isin(doy, w)]
            bands.append([round(float(np.percentile(x, q)), 1) for q in (10, 50, 90)] if len(x) >= 30 and (site not in CORPS or x.index.year.nunique() >= MIN_YEARS) else None)
        out["sites"].append({"usgs": site, "name": name, "mile": mile, "years": f"{s.index.min().year}-{s.index.max().year}",
                             "days": int(len(s)), "normal_by_doy": bands})
        if site in CORPS:
            out["sites"][-1]["note"] = "Normal range from the Corps of Engineers' hourly readings of this gauge"
            out["source"] = "USGS NWIS daily mean water temperature (parameter 00010) and U.S. Army Corps of Engineers hourly readings"
        print(river, site, len(s), "Jan15", bands[14], "Jul15", bands[195])
    (ROOT / "data/water_temp" / f"{river}.json").write_text(json.dumps(out, separators=(",", ":")) + "\n")
