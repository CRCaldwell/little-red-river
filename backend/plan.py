"""Puts SWPA's posted schedule first in the forecast.

SWPA posts what it plans to run, hour by hour, one to four days ahead. For a day that is posted, that plan says far more than any model:
from December 11 to 29, 2026 it had generation or not right on 68 of 72 dam-days, "same as yesterday" on 60. The dams don't always follow
it, so it is not a certainty either: `learn` counts how often each dam did, over all the schedules this project has kept, and those
counts set the chances. They start from what all four dams did in December 2026 and count for more as the archive grows.
"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pandas as pd

import model

WEIGHT = 20  # the starting figures count as much as this many days (or, for the hours, this many days of 24 hours)
# (chance that the dam runs that day, by what was scheduled) and (chance that it runs in an hour scheduled on, beside one, or away from one)
START = {"day": {"on": 0.94, "off": 0.05}, "hour": {"on": 0.6, "beside": 0.3, "off": 0.02}}
FRESH = pd.Timedelta(hours=24)  # a schedule not seen on SWPA's site for longer than this may have been replaced
MORNING = pd.Timedelta(hours=6)  # the collector often first sees a day's schedule in that day's early hours


def _hours(mw) -> list[str]:
    on = np.asarray(mw, float) >= model.ON_MWH
    near = np.convolve(on, [1, 1, 1], "same") > 0
    return ["on" if a else "beside" if b else "off" for a, b in zip(on, near)]


def _day(mw) -> str:
    return "on" if sum(mw) >= model.DAY_ON_MWH else "off"


def learn(archive: Path, code: str, H: pd.Series) -> dict:
    """What the dam did after each schedule that was seen before the day began (or early that morning): {"day": {"on": [days it ran,
    days], ...}, "hour": {...}}. A schedule first seen later could have been corrected to what happened, and is left out."""
    got = {k: {x: [0, 0] for x in v} for k, v in START.items()}
    H = H.dropna()
    for f in sorted(archive.glob("*.json")):
        try:
            rec = json.loads(f.read_text())
            start = pd.Timestamp(rec["date"], tz=model.TZ)
            seen = [v["projects"][code] for v in rec["versions"] if pd.Timestamp(v["fetched_at"]) <= start + MORNING]
            if not seen or len(seen[-1]) != 24:
                continue
        except (KeyError, TypeError, ValueError):
            continue  # collect.py says so when a file is damaged
        ran = H[(H.index >= start) & (H.index < start + pd.DateOffset(days=1))]
        ran = ran.groupby(ran.index.hour).max().reindex(range(24))
        if ran.isna().sum() > 1:
            continue
        for kind, said, did in (("day", [_day(seen[-1])], [ran.sum() >= model.DAY_ON_MWH]), ("hour", _hours(seen[-1]), ran >= model.ON_MWH)):
            for s, d in zip(said, did):
                got[kind][s][0] += int(d)
                got[kind][s][1] += 1
    return got


def chance(learned: dict | None, kind: str, said: str) -> float:
    ran, of = ((learned or {}).get(kind) or {}).get(said, (0, 0))
    weight = WEIGHT * (24 if kind == "hour" else 1)
    return (ran + weight * START[kind][said]) / (of + weight)


def apply(forecast: list[dict], schedules: dict, dam: dict, learned: dict | None, now: pd.Timestamp) -> list[dict]:
    """The forecast with the scheduled days in it. `basis` says where each day comes from: "schedule" or "model"."""
    out = []
    for day in forecast:
        rec = schedules.get(day["date"])
        mw = rec["versions"][-1]["projects"].get(dam["swpa_code"]) if rec and rec["versions"] else None
        if mw is None or len(mw) != 24 or not pd.Timedelta(0) <= now - pd.Timestamp(rec["checked_at"]) <= FRESH:
            out.append({**day, "basis": "model"})
            continue
        p = float(np.clip(chance(learned, "day", _day(mw)), 0.02, 0.98))
        hourly = [float(np.clip(min(chance(learned, "hour", s), p), 0.01, 0.98)) for s in _hours(mw)]
        units = np.clip(np.floor(np.asarray(mw, float) / dam["unit_mw"] + 0.5), 0, dam["units"])
        out.append({**model.day_entry(day["date"], day["lead"], p, float(sum(mw)), hourly, units), "basis": "schedule"})
    return out
