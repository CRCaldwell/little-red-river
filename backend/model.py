"""Generation forecast: probability of generation per hour for the next 7 days.

Features use only what is known at the time of the forecast (lake level, recent
generation, recent rain and inflow, season, weekday, hour). Future rain is NOT a
feature because archived rain forecasts don't exist to train on; the app shows
the NWS rain forecast beside the model instead.

Training: base models on everything up to two years ago, then an isotonic
calibration fitted on the last two years, so a "70%" means about 70%.
Backtest: train through 2021, test 2022 onward (see backtest()).
"""
from __future__ import annotations

import numpy as np
import pandas as pd
from sklearn.ensemble import HistGradientBoostingClassifier as HGC
from sklearn.ensemble import HistGradientBoostingRegressor as HGR
from sklearn.isotonic import IsotonicRegression
from sklearn.metrics import brier_score_loss, roc_auc_score

TZ = "America/Chicago"
ON_MWH = 10        # an hour counts as "generating" at >= 10 MWh
DAY_ON_MWH = 20    # a day counts as "generating" at >= 20 MWh
LEADS = range(1, 8)
F = ["elev", "delev7", "g7", "g3", "gdays7", "p3", "p14", "inf3", "lead", "sdoy", "cdoy", "dow"]
FH = F + ["hour", "hf"]


def frames(gen: pd.Series, elev: pd.Series, precip: pd.Series, inflow: pd.Series, today: pd.Timestamp | None = None):
    """Local-time hourly/daily frames from raw series (tz-aware, UTC or local). A day without a figure is NaN: a dry day, or the day
    before's reading, would be a guess. With `today` (for a forecast) the week before it must be known, see `bridge`."""
    gen = gen.tz_convert(TZ).sort_index()
    gen = gen[~gen.index.duplicated()]
    # CWMS stamps hourly totals at the END of the hour; shift so the stamp is the hour's start.
    H = gen.copy()
    H.index = H.index - pd.Timedelta(hours=1)
    H = H.resample("h").sum(min_count=1)
    if today is not None:
        H = bridge(H, today)
    D = H.resample("D").sum(min_count=12)
    on = (H >= ON_MWH).astype(float).where(H.notna())
    onmat = on.groupby([on.index.normalize(), on.index.hour]).first().unstack().reindex(D.index)
    eD = elev.tz_convert(TZ).sort_index().resample("D").last().reindex(D.index)
    pD = precip.tz_convert(TZ).sort_index().resample("D").sum(min_count=1).reindex(D.index)
    iD = inflow.tz_convert(TZ).sort_index().resample("D").mean().reindex(D.index)
    return dict(H=H, D=D, onmat=onmat, eD=eD, pD=pD, iD=iD)


def bridge(H: pd.Series, today: pd.Timestamp, most: int = 4) -> pd.Series:
    """Hourly generation with no gaps in the seven days before `today`. Just after midnight the last hours of yesterday aren't posted
    yet, and counted as nothing they would make the dam look idle: up to `most` hours before midnight take the average of that hour on
    the six days before. A gap anywhere else is not a normal delay, so there is no forecast."""
    week = H.reindex(pd.date_range(today - pd.DateOffset(days=7), today, freq="h", inclusive="left"))
    gaps = week.index[week.isna()]
    if len(gaps) and gaps[0] < today - pd.Timedelta(hours=most):
        raise ValueError(f"generation is not known for {len(gaps)} hours from {gaps[0]:%Y-%m-%d %H:%M}")
    return week.fillna(week.groupby(week.index.hour).transform("mean")).combine_first(H).asfreq("h")


def _base(fr, i):
    D, eD, pD, iD = fr["D"], fr["eD"], fr["pD"], fr["iD"]
    el = eD.iloc[i - 1]
    return dict(elev=el, delev7=el - eD.iloc[i - 8], g7=D.iloc[i - 7:i].sum(), g3=D.iloc[i - 3:i].sum(),
                gdays7=(D.iloc[i - 7:i] >= DAY_ON_MWH).sum(), p3=pD.iloc[i - 3:i].sum(skipna=False),
                p14=pD.iloc[i - 14:i].sum(skipna=False), inf3=iD.iloc[i - 3:i].mean(skipna=False))


def _calendar(t):
    doy = t.dayofyear
    return dict(sdoy=np.sin(2 * np.pi * doy / 365.25), cdoy=np.cos(2 * np.pi * doy / 365.25), dow=t.dayofweek)


def training_rows(fr):
    D, onmat = fr["D"], fr["onmat"]
    days = D.index
    rows = []
    for i in range(14, len(days) - 7):
        if np.isnan(fr["eD"].iloc[i - 1]):
            continue
        base = _base(fr, i)
        hfrac = onmat.iloc[i - 7:i].mean().values
        for L in LEADS:
            j = i + L - 1
            if np.isnan(D.iloc[j]):
                continue
            t = days[j]
            rows.append(dict(base, **_calendar(t), lead=L, target_day=t, dmwh=D.iloc[j],
                             hrs=onmat.iloc[j].values, hfrac=hfrac))
    return pd.DataFrame(rows)


def late_inputs(df, share=0.25):
    """The Corps can post the basin rain and the daily inflow days late (no rain from December 24 to 28, 2026). So the model also
    learns from days on which one or both are blank, picked by chance, and gives a forecast without them: read as zero, or as an
    earlier day's, they would mislead. Tested on 2022 onward, the forecasts are about as good without them."""
    made = df.target_day.dt.tz_localize(None) - pd.to_timedelta(df.lead - 1, unit="D")
    days = made.unique()
    out, chance = df.copy(), np.random.default_rng(0)
    for late in (["p3", "p14"], ["inf3"]):
        out.loc[made.isin(days[chance.random(len(days)) < share]), late] = np.nan
    return out


def hourly_rows(df):
    hrs = np.stack(df.hrs.values)
    hf = np.stack(df.hfrac.values)
    out = df.loc[df.index.repeat(24), F + ["target_day"]].reset_index(drop=True)
    out["hour"] = np.tile(np.arange(24), len(df))
    out["on"] = hrs.reshape(-1)
    out["hf"] = hf.reshape(-1)
    return out.dropna(subset=["on", "hf"])


def _fit(df, hd, cal_from):
    tr, ca = df.target_day < cal_from, df.target_day >= cal_from
    htr, hca = hd.target_day < cal_from, hd.target_day >= cal_from
    yd = (df.dmwh >= DAY_ON_MWH).astype(int)
    day = HGC(max_iter=300, learning_rate=0.05).fit(df.loc[tr, F], yd[tr])
    hour = HGC(max_iter=300, learning_rate=0.05).fit(hd.loc[htr, FH], hd.loc[htr, "on"])
    mwh = HGR(max_iter=300, learning_rate=0.05, loss="absolute_error").fit(df.loc[tr, F], df.loc[tr, "dmwh"])
    day_cal = IsotonicRegression(out_of_bounds="clip").fit(day.predict_proba(df.loc[ca, F])[:, 1], yd[ca])
    hour_cal = IsotonicRegression(out_of_bounds="clip").fit(hour.predict_proba(hd.loc[hca, FH])[:, 1], hd.loc[hca, "on"])
    return dict(day=day, hour=hour, mwh=mwh, day_cal=day_cal, hour_cal=hour_cal)


def train(fr, cal_years=2):
    df = late_inputs(training_rows(fr))
    hd = hourly_rows(df)
    cal_from = df.target_day.max() - pd.DateOffset(years=cal_years)
    m = _fit(df, hd, cal_from)
    m["trained_through"] = str(df.target_day.max().date())
    m["knows_late_inputs"] = True
    return m


def backtest(fr, test_from="2022-01-01", cal_from="2020-01-01"):
    """Fit on data before test_from (calibrated on cal_from..test_from) and score on test_from onward."""
    df = training_rows(fr)
    hd = hourly_rows(df)
    tf, cf = pd.Timestamp(test_from, tz=TZ), pd.Timestamp(cal_from, tz=TZ)
    learn = late_inputs(df[df.target_day < tf - pd.Timedelta(days=7)])
    m = _fit(learn, hourly_rows(learn), cf)
    te, hte = df[df.target_day >= tf], hd[hd.target_day >= tf]
    yd = (te.dmwh >= DAY_ON_MWH).astype(int).values
    pd_ = m["day_cal"].predict(m["day"].predict_proba(te[F])[:, 1])
    ph = m["hour_cal"].predict(m["hour"].predict_proba(hte[FH])[:, 1])
    clim = df[df.target_day < tf].assign(y=(df.dmwh >= DAY_ON_MWH).astype(int)) \
        .groupby(df.target_day.dt.month).y.mean()
    pc = te.target_day.dt.month.map(clim).values
    res = {
        "test_period": f"{test_from} to {str(df.target_day.max().date())}",
        "days_scored": int(len(te) / len(LEADS)),
        "day_base_rate": round(float(yd.mean()), 3),
        "day_accuracy": round(float(((pd_ > .5) == yd).mean()), 3),
        "day_accuracy_always_yes": round(float(yd.mean()), 3),
        "day_auc": round(float(roc_auc_score(yd, pd_)), 3),
        "day_auc_climatology": round(float(roc_auc_score(yd, pc)), 3),
        "day_brier": round(float(brier_score_loss(yd, pd_)), 3),
        "day_brier_climatology": round(float(brier_score_loss(yd, pc)), 3),
        "hour_auc": round(float(roc_auc_score(hte.on, ph)), 3),
        "hour_auc_last7": round(float(roc_auc_score(hte.on, hte.hf)), 3),
        "hour_brier": round(float(brier_score_loss(hte.on, ph)), 3),
        "mwh_mae": round(float(np.abs(m["mwh"].predict(te[F]) - te.dmwh).mean()), 0),
        "mwh_mean": round(float(te.dmwh.mean()), 0),
        "by_lead": {},
        "calibration": [],
    }
    for L in LEADS:
        k = (te.lead == L).values
        kh = (hte.lead == L).values
        res["by_lead"][L] = {"day_accuracy": round(float(((pd_[k] > .5) == yd[k]).mean()), 3),
                             "hour_auc": round(float(roc_auc_score(hte.on[kh], ph[kh])), 3)}
    bins = [0, .1, .3, .5, .7, .9, 1.0001]
    cut = pd.cut(pd_, bins, right=False)
    for b, g in pd.DataFrame({"p": pd_, "y": yd}).groupby(cut, observed=True):
        res["calibration"].append({"bin": f"{b.left:.0%}-{min(b.right,1):.0%}", "n": int(len(g)),
                                   "predicted": round(float(g.p.mean()), 2), "observed": round(float(g.y.mean()), 2)})
    return res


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


def usace_forecast(fcout: pd.Series | None) -> pd.Series:
    """USACE daily release forecast (cfs), indexed by local day."""
    if fcout is None or len(fcout) == 0:
        return pd.Series(dtype=float, index=pd.DatetimeIndex([], tz=TZ))
    f = fcout.copy()
    # daily values are stamped at the END of the day (local midnight that follows it)
    f.index = f.index.tz_convert(TZ).normalize() - pd.Timedelta(days=1)
    f = f[~f.index.duplicated(keep="last")]
    return f.where(np.isfinite(f) & (f >= 0) & (f < 5e5))


def unit_matrix(H: pd.Series, unit_mw: float, units: int, days: pd.DatetimeIndex) -> pd.DataFrame:
    U = np.clip(np.floor(H / unit_mw + 0.5), 0, units)
    return U.groupby([U.index.normalize(), U.index.hour]).first().unstack().reindex(days).reindex(columns=range(24))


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


def unit_rows(fr, Um, fD, unit_cfs):
    D = fr["D"]
    days = D.index
    rows = []
    for i in range(14, len(days) - 7):
        if np.isnan(fr["eD"].iloc[i - 1]) or np.isnan(Um[i - 1]).any():
            continue
        base = dict(_base(fr, i), **_ustats(Um, i))
        prof = _profile(Um, i)
        last7 = np.nan_to_num(np.nanmean(Um[i - 7:i], axis=0))
        for L in LEADS:
            j = i + L - 1
            if np.isnan(Um[j]).any():
                continue
            rows.append(dict(base, **_calendar(days[j]), lead=L, target_day=days[j], fc_uh=_fc_uh(fD, days[j], i, unit_cfs), y=Um[j].copy(),
                             uh=float(Um[j].sum()), gh=float((Um[j] > 0).sum()), pk=float(Um[j].max()),
                             prof=prof, last7=last7, yest=np.nan_to_num(Um[i - 1]).copy()))
    return pd.DataFrame(rows)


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


def _fit_units(df, cal_from):
    tr, ca = df.target_day < cal_from, df.target_day >= cal_from
    m = {}
    for tgt in TARGETS:
        r = HGR(max_iter=300, learning_rate=0.05, loss="absolute_error").fit(df.loc[tr, UF], df.loc[tr, tgt])
        p = r.predict(df.loc[ca, UF])
        base = df.loc[ca, "hy_" + tgt].values
        w = {}
        for L in LEADS:
            k = (df.loc[ca, "lead"] == L).values
            errs = [np.abs(a * p[k] + (1 - a) * base[k] - df.loc[ca, tgt].values[k]).mean() for a in WEIGHTS]
            w[L] = WEIGHTS[int(np.argmin(errs))]
        m[tgt] = r
        m["w_" + tgt] = w
    return m


def _apply_units(m, X, L, base):
    return tuple(m["w_" + t][L] * max(0, float(m[t].predict(X)[0])) + (1 - m["w_" + t][L]) * base["hy_" + t]
                 for t in TARGETS)


def train_units(fr, Um, units, fD, unit_cfs, cal_years=2):
    df = late_inputs(unit_rows(fr, Um, fD, unit_cfs))
    cal_from = df.target_day.max() - pd.DateOffset(years=cal_years)
    m = _fit_units(df, cal_from)
    # refit the regressors on everything, keep the weights chosen on the held-out years
    for tgt in TARGETS:
        m[tgt] = HGR(max_iter=300, learning_rate=0.05, loss="absolute_error").fit(df[UF], df[tgt])
    m["units"] = units
    return m


def backtest_units(fr, Um, units, fD, unit_cfs, test_from="2022-01-01", cal_from="2020-01-01"):
    df = unit_rows(fr, Um, fD, unit_cfs)
    tf, cf = pd.Timestamp(test_from, tz=TZ), pd.Timestamp(cal_from, tz=TZ)
    m = _fit_units(late_inputs(df[df.target_day < tf - pd.Timedelta(days=7)]), cf)
    te = df[df.target_day >= tf].reset_index(drop=True)
    P = {t: np.maximum(m[t].predict(te[UF]), 0) for t in TARGETS}
    res = {"method": "blend of model and yesterday's pattern, weight per lead day",
           "weights": {t: m["w_" + t] for t in TARGETS},
           "mean_unit_hours": round(float(te.uh.mean()), 1), "mean_gen_hours": round(float(te.gh.mean()), 1),
           "by_lead": {}}
    for L in LEADS:
        k = (te.lead == L).values
        x = te[k]
        f = {t: m["w_" + t][L] * P[t][k] + (1 - m["w_" + t][L]) * x["hy_" + t].values for t in TARGETS}
        likely = np.stack([shape_day(p, a, b, units, c)[1] for p, a, b, c in zip(x.prof, f["uh"], f["gh"], f["pk"])])
        Y = np.stack(x.y.values)
        Yy = np.stack(x.yest.values)
        l7 = np.round(np.stack(x.last7.values))
        def day_err(P):
            return dict(unit_hours_mae=round(float(np.abs(P.sum(1) - Y.sum(1)).mean()), 2),
                        gen_hours_mae=round(float(np.abs((P > 0).sum(1) - (Y > 0).sum(1)).mean()), 2),
                        peak_units_exact=round(float((P.max(1) == Y.max(1)).mean()), 3),
                        hour_units_exact=round(float((P == Y).mean()), 3),
                        hour_units_within1=round(float((np.abs(P - Y) <= 1).mean()), 3))
        res["by_lead"][L] = {"forecast": day_err(likely), "yesterday": day_err(Yy), "last7": day_err(l7)}
    return res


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
