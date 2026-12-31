"""How hot or cold the region that buys the dams' power is, and is forecast to be: what drives demand for hydropower most.

SWPA sells the power of these dams across Arkansas, Oklahoma, Missouri, Kansas and Texas, and runs them for the peaks: hot afternoons,
cold mornings. Each day's figures are the average high and low of six cities there, from the National Weather Service's National Blend
of Models, made at 7 PM (6 PM in winter) Central the evening before.

The model must learn from forecasts, not from what the weather then did: that would make it look better in a test than it is in use.
So data/demand-weather keeps the forecasts as they were made, since June 2020 (NOAA's own archive), and the collector adds each new
day's. For the years before, measured.json holds what was measured, and the usual error of a forecast that many days ahead is added.
"""
from __future__ import annotations

import json
import re
import urllib.request
from pathlib import Path

import numpy as np
import pandas as pd

import net

URL = "https://noaa-nbm-grib2-pds.s3.amazonaws.com/blend.{d:%Y%m%d}/00/text/blend_nbetx.t00z"
CITIES = ("KLIT", "KTUL", "KSGF", "KOKC", "KMCI", "KDFW")
FOLDER = Path(__file__).resolve().parents[1] / "data" / "demand-weather"
FIRST = pd.Timestamp("2020-06-01")  # forecasts are archived from here on
DAYS = 7
# Forecast minus measured, June 2020 to December 2026: (mean, standard deviation) in F by days ahead
HIGH_ERROR = [(-0.3, 1.9), (-0.4, 2.3), (-0.4, 2.6), (-0.4, 3.1), (-0.4, 3.5), (-0.4, 4.3), (-0.4, 5.1)]
LOW_ERROR = [(1.1, 2.7), (1.1, 2.7), (1.1, 2.9), (1.1, 3.0), (1.0, 3.3), (1.0, 3.7), (1.0, 4.2)]


def parse(text: str, day: pd.Timestamp) -> dict:
    """{"high": [today, tomorrow, ...], "next_low": [tomorrow morning, ...]}: the mean of the six cities, 7 of each."""
    rows = []
    for city in CITIES:
        m = re.search(rf"^ ?{city} +NBM.*?(?=^ ?\S+ +NBM |\Z)", text, re.M | re.S)
        if not m or f"{day.month}/{day.day:02d}/{day.year}  0000 UTC" not in m[0]:
            raise ValueError(f"no forecast of {day.date()} for {city}")
        line = {x[1:4]: x for x in m[0].splitlines()[1:]}
        at = [(int(h[0]), h.end()) for h in re.finditer(r"\d+", line["FHR"])]
        temps = line.get("TXN") or line["X/N"]
        got = {h: float(v[-1]) for h, end in at if (v := re.findall(r"-?\d+", temps[max(4, end - 3):end]))}
        rows.append([got[24 * k] for k in range(1, DAYS + 1)] + [got[24 * k + 12] for k in range(1, DAYS + 1)])
    v = np.array(rows)
    if v.min() < -60 or v.max() > 130:
        raise ValueError("a temperature that can't be right")
    v = [round(float(x), 1) for x in v.mean(axis=0)]
    return {"high": v[:DAYS], "next_low": v[DAYS:]}


def archive(now: pd.Timestamp, folder: Path = FOLDER, get=net.fetch) -> bool:
    """Adds today's forecast, once a day. If NOAA can't be read, `temperatures` uses the last one it has."""
    day = now.tz_convert("America/Chicago").tz_localize(None).normalize()
    f = folder / f"{day.year}.json"
    kept = json.loads(f.read_text()) if f.exists() else {}
    if str(day.date()) in kept:
        return False
    text = get(urllib.request.Request(URL.format(d=day), headers={"User-Agent": "ArkansasTailwaters/1.0"}), 30, net.Deadline("NOAA temperatures", 60))
    kept[str(day.date())] = parse(text.decode("latin-1"), day)
    f.write_text("{\n" + ",\n".join(f'"{k}":{json.dumps(v, separators=(",", ":"))}' for k, v in sorted(kept.items())) + "\n}\n")
    return True


def temperatures(days: pd.DatetimeIndex, folder: Path = FOLDER) -> tuple[np.ndarray, np.ndarray]:
    """(high, low), each [day the forecast is made, days ahead 0-6], for these consecutive days. A day without a forecast uses the ones
    of up to three days before, then the normal for the time of year."""
    days = days.tz_localize(None)
    m = json.loads((folder / "measured.json").read_text())
    real = pd.DataFrame({k: m[k] for k in ("high", "low")}, index=pd.date_range(m["from"], periods=len(m["high"]), freq="D"), dtype=float)
    byday = real.groupby(real.index.dayofyear).mean()
    normal = pd.concat([byday] * 3).rolling(15, center=True).mean().iloc[len(byday):2 * len(byday)]
    made = {}
    for f in folder.glob("2*.json"):
        made |= json.loads(f.read_text())
    made = {pd.Timestamp(k): v for k, v in made.items()}
    out = []
    for name, error in (("high", HIGH_ERROR), ("low", LOW_ERROR)):
        a = np.full((len(days), DAYS), np.nan)
        for i, d in enumerate(days):
            for back in range(4):
                if not (r := made.get(d - pd.Timedelta(days=back))):
                    continue
                v = r["high"][back:] if name == "high" else ([np.nan] + r["next_low"] if back == 0 else r["next_low"][back - 1:])
                v = np.array(v[:DAYS], float)
                a[i, :len(v)] = np.where(np.isnan(a[i, :len(v)]), v, a[i, :len(v)])
        for k in range(DAYS):
            t = days + pd.Timedelta(days=k)
            before = days < FIRST
            guess = real[name].reindex(t).values + np.random.default_rng(k).normal(*error[k], len(t))
            a[:, k] = np.where(before, guess, a[:, k])
            a[:, k] = np.where(np.isnan(a[:, k]), normal[name].reindex(t.dayofyear).values, a[:, k])
        out.append(a)
    return tuple(out)
