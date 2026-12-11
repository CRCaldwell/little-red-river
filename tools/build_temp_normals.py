#!/usr/bin/env python3
"""Water-temperature gauges per river and their normal range by day of year.

Writes data/water_temp/<river>.json: the USGS sites that report water temperature
(parameter 00010), with day-of-year 10th/50th/90th percentiles of daily mean
temperature (F) from USGS daily values, smoothed over +/-7 days. The app reads
live readings from USGS IV and draws them against this band.
Re-run a few times a year; it needs only waterservices.usgs.gov.
"""
import json, pathlib, io, urllib.request
import pandas as pd, numpy as np

ROOT = pathlib.Path(__file__).resolve().parent.parent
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

for river, sites in RIVERS.items():
    out = {"river": river, "updated": pd.Timestamp.today().strftime("%Y-%m-%d"),
           "source": "USGS NWIS daily mean water temperature (parameter 00010)", "units": "F", "sites": []}
    for site, name, mile in sites:
        s = dv(site)
        if len(s) < 365:
            out["sites"].append({"usgs": site, "name": name, "mile": mile, "years": None, "days": int(len(s)),
                                 "normal_by_doy": None, "note": "Live readings only (no daily history at USGS)"})
            print(river, site, "live only"); continue
        doy = np.minimum(np.asarray(s.index.dayofyear), 365)
        bands = []
        for day in range(1, 366):
            w = [(day + k - 1) % 365 + 1 for k in range(-7, 8)]
            x = s[np.isin(doy, w)]
            bands.append([round(float(np.percentile(x, q)), 1) for q in (10, 50, 90)] if len(x) >= 30 else None)
        out["sites"].append({"usgs": site, "name": name, "mile": mile, "years": f"{s.index.min().year}-{s.index.max().year}",
                             "days": int(len(s)), "normal_by_doy": bands})
        print(river, site, len(s), "Jan15", bands[14], "Jul15", bands[195])
    (ROOT / "data/water_temp" / f"{river}.json").write_text(json.dumps(out, separators=(",", ":")) + "\n")
