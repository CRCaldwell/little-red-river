"""The forecast by a model saved before December 30, 2026. After a change to model.py the saved model stays in use until the new one is
trained, which can take days when the Corps' server fails (as on December 29, 2026). This file only reads those: delete it, and the
line in collect.py that uses it, once all four dams have a model of the new kind.
"""
from __future__ import annotations

import numpy as np
import pandas as pd

import model

TZ = "America/Chicago"
ON_MWH = 10        # an hour counts as "generating" at >= 10 MWh
DAY_ON_MWH = 20    # a day counts as "generating" at >= 20 MWh
LEADS = range(1, 8)
F = ["elev", "delev7", "g7", "g3", "gdays7", "p3", "p14", "inf3", "lead", "sdoy", "cdoy", "dow"]
FH = F + ["hour", "hf"]


def _base(fr, i):
    D, eD, pD, iD = fr["D"], fr["eD"], fr["pD"], fr["iD"]
    el = eD.iloc[i - 1]
    return dict(elev=el, delev7=el - eD.iloc[i - 8], g7=D.iloc[i - 7:i].sum(), g3=D.iloc[i - 3:i].sum(),
                gdays7=(D.iloc[i - 7:i] >= DAY_ON_MWH).sum(), p3=pD.iloc[i - 3:i].sum(skipna=False),
                p14=pD.iloc[i - 14:i].sum(skipna=False), inf3=iD.iloc[i - 3:i].mean(skipna=False))


def _calendar(t):
    doy = t.dayofyear
    return dict(sdoy=np.sin(2 * np.pi * doy / 365.25), cdoy=np.cos(2 * np.pi * doy / 365.25), dow=t.dayofweek)


def predict(m, fr, today=None):
    """Forecast for the 7 days starting today (local). The rain and the inflow may be unknown (see `late_inputs`), nothing else."""
    today = (today or pd.Timestamp.now(tz=TZ)).normalize()
    if today not in fr["D"].index:  # no data yet today: extend the daily frames to today
        idx = pd.date_range(fr["D"].index[0], today, freq="D", tz=TZ)
        fr = dict(fr, **{k: fr[k].reindex(idx) for k in ("D", "eD", "pD", "iD", "onmat")})
    D = fr["D"]
    i = D.index.get_indexer([today])[0]
    if i < 0:
        raise ValueError(f"no data frame row for {today.date()}")
    for name, x in (("generation", D.iloc[i - 7:i]), ("lake level", fr["eD"].iloc[[i - 8, i - 1]])):
        if i < 14 or x.isna().any():
            raise ValueError(f"the {name} of the days before {today.date()} is not known")
    base = _base(fr, i)
    if not m.get("knows_late_inputs") and any(np.isnan(base[k]) for k in ("p3", "p14", "inf3")):
        raise ValueError("the rain or inflow is missing, and this older model was not trained to do without it")
    hfrac = fr["onmat"].iloc[i - 7:i].mean().values
    out = []
    for L in LEADS:
        t = today + pd.Timedelta(days=L - 1)
        row = dict(base, **_calendar(t), lead=L)
        X = pd.DataFrame([row])[F]
        p_day = float(np.clip(m["day_cal"].predict(m["day"].predict_proba(X)[:, 1])[0], 0.02, 0.98))
        mwh = max(0.0, float(m["mwh"].predict(X)[0]))
        XH = pd.DataFrame([dict(row, hour=h, hf=hfrac[h]) for h in range(24)])[FH]
        ph = np.clip(m["hour_cal"].predict(m["hour"].predict_proba(XH)[:, 1]), 0.01, 0.99)
        out.append({"date": str(t.date()), "lead": L, "p_generate": round(p_day, 3),
                    "expected_mwh": round(mwh), "hourly_p": [round(float(x), 3) for x in ph]})
    return out


# ---------------------------------------------------------------------------
# Unit-count forecast: how many units, for how many hours, at each level.
#
# An hour's "units" = hourly MWh / one unit's full-load MW, rounded (>= half a unit
# counts as one), clipped to the plant's unit count. This is "unit-equivalents":
# two units at half load read as one.
#
# Backtests (2022 onward) showed that persistence ("tomorrow looks like yesterday")
# is very hard to beat for the next day, and that a model helps from day 2-3 on.
# So the forecast for each day is a blend of a model and yesterday's pattern, with
# the blend weight per lead day chosen on held-out years:
#   daily unit-hours  = w[lead] * model + (1 - w[lead]) * yesterday
#   daily gen-hours   = same, separately
#   hourly shape      = yesterday's hours (or the last-7-day profile if yesterday
#                       was dark), scaled to the forecast unit-hours.
# ---------------------------------------------------------------------------
UF = F + ["hy_uh", "hy_gh", "hy_pk", "h7_uh", "umax7"]
# The USACE daily release forecast (fc_uh) is computed but NOT a feature yet: CWMS keeps only the
# last-issued value per day, so its history can't show how good a 3-day-ahead issue is. collect.py
# archives each issue (data/usace-forecast-archive) so it can be tested and added later.
TARGETS = ("uh", "gh", "pk")
WEIGHTS = [0.0, 0.25, 0.5, 0.75, 1.0]


def _profile(Um, i):
    """Hourly shape for day i, from what was known before day i."""
    y = Um[i - 1]
    if not np.isnan(y).any() and np.nansum(y) > 0:
        return y.astype(float)
    p = np.nanmean(Um[max(0, i - 7):i], axis=0)
    p = np.nan_to_num(p)
    if p.sum() > 0:
        return p
    p = np.nan_to_num(np.nanmean(Um[max(0, i - 60):i], axis=0))
    return p if p.sum() > 0 else np.ones(24)


def _ustats(Um, i):
    y = np.nan_to_num(Um[i - 1])
    last7 = np.nan_to_num(np.nanmean(Um[i - 7:i], axis=0))
    return dict(hy_uh=float(y.sum()), hy_gh=float((y > 0).sum()), hy_pk=float(y.max()), h7_uh=float(last7.sum()),
                umax7=float(np.nanmax(Um[i - 7:i])) if not np.isnan(Um[i - 7:i]).all() else 0.0)


def _fc_uh(fD, t, i, unit_cfs):
    """USACE forecast release for day t as unit-hours (cfs * 24 / one unit's cfs). NaN if none."""
    v = fD.get(t, np.nan) if len(fD) else np.nan
    return float(v) * 24 / unit_cfs if pd.notna(v) else np.nan


def shape_day(prof, uh, gh, units, pk=None):
    """Turn a daily unit-hours / gen-hours forecast into 24 hourly unit counts."""
    prof = np.asarray(prof, float)
    gh = int(round(min(max(gh, 0), 24)))
    uh = max(uh, 0.0)
    if gh == 0 or uh < 0.5:
        return np.zeros(24), np.zeros(24, int)
    # keep the gh hours the profile favours most (ties -> earlier hours)
    order = np.argsort(-prof, kind="stable")
    on = np.zeros(24, bool)
    on[order[:gh]] = True
    w = np.where(on, np.maximum(prof, 1e-3), 0)
    cap = units if pk is None else int(min(units, max(1, round(pk))))
    uh = min(uh, cap * gh)
    exp = np.minimum(w / w.sum() * uh, cap)
    # integer units: at least 1 on "on" hours, distribute the rest by largest remainder
    likely = np.where(on, np.maximum(np.floor(exp), 1), 0).astype(int)
    target = int(round(uh))
    rem = exp - np.floor(exp)
    for h in np.argsort(-rem, kind="stable"):
        if likely.sum() >= target:
            break
        if on[h] and likely[h] < cap:
            likely[h] += 1
    return exp, likely


def _apply_units(m, X, L, base):
    return tuple(m["w_" + t][L] * max(0, float(m[t].predict(X)[0])) + (1 - m["w_" + t][L]) * base["hy_" + t]
                 for t in TARGETS)


def predict_units(m, fr, Um, today, fD, unit_cfs):
    D = fr["D"]
    i = D.index.get_indexer([today])[0]
    if i < 1 or np.isnan(Um[i - 1]).all():
        return [None] * len(LEADS)
    Um = Um.copy()
    Um[i - 1] = np.nan_to_num(Um[i - 1])  # after `bridge`, only the hour that does not exist when the clocks go forward
    base = dict(_base(fr, i), **_ustats(Um, i))
    prof = _profile(Um, i)
    out = []
    for L in LEADS:
        t = today + pd.Timedelta(days=L - 1)
        X = pd.DataFrame([dict(base, **_calendar(t), lead=L, fc_uh=_fc_uh(fD, t, i, unit_cfs))])[UF]
        uh, gh, pk = _apply_units(m, X, L, base)
        exp, likely = shape_day(prof, uh, gh, m["units"], pk)
        levels = [{"units": k, "hours": int((likely == k).sum())} for k in range(1, m["units"] + 1) if (likely == k).any()]
        on = np.flatnonzero(likely > 0)
        win = None
        if len(on):
            win = {"start_hour": int(on[0]), "end_hour": int(on[-1]) + 1, "max_units": int(likely.max()),
                   "contiguous": bool(on[-1] - on[0] + 1 == len(on))}
        out.append({"likely_units": [int(v) for v in likely], "expected_units": [round(float(v), 2) for v in exp],
                    "unit_hours": int(likely.sum()), "gen_hours": int((likely > 0).sum()), "unit_hours_by_level": levels,
                    "gen_window": win})
    return out


def forecast(m, fr, today, dam):
    """All of it: the days, with their units when the saved model has them."""
    out = predict(m, fr, today)
    if "units_model" in m:
        days = fr["D"].index if today in fr["D"].index else pd.date_range(fr["D"].index[0], today, freq="D", tz=TZ)
        fr = dict(fr, **{k: fr[k].reindex(days) for k in ("D", "eD", "pD", "iD")})
        Um = model.unit_matrix(fr["H"], dam["unit_mw"], dam["units"], days).values
        for day, u in zip(out, predict_units(m["units_model"], fr, Um, today, model.usace_forecast(None), dam["unit_cfs"])):
            day.update(u or {})
    return [dict({"gen_hours": None}, **d) for d in out]
