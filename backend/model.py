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


def frames(gen: pd.Series, elev: pd.Series, precip: pd.Series, inflow: pd.Series):
    """Local-time hourly/daily frames from raw series (tz-aware, UTC or local)."""
    gen = gen.tz_convert(TZ).sort_index()
    gen = gen[~gen.index.duplicated()]
    # CWMS stamps hourly totals at the END of the hour; shift so the stamp is the hour's start.
    H = gen.copy()
    H.index = H.index - pd.Timedelta(hours=1)
    H = H.resample("h").sum(min_count=1)
    D = H.resample("D").sum(min_count=12)
    on = (H >= ON_MWH).astype(float).where(H.notna())
    onmat = on.groupby([on.index.normalize(), on.index.hour]).first().unstack().reindex(D.index)
    eD = elev.tz_convert(TZ).sort_index().resample("D").last().reindex(D.index).ffill()
    pD = precip.tz_convert(TZ).sort_index().resample("D").sum(min_count=1).reindex(D.index).fillna(0)
    iD = inflow.tz_convert(TZ).sort_index().resample("D").mean().reindex(D.index).ffill()
    return dict(H=H, D=D, onmat=onmat, eD=eD, pD=pD, iD=iD)


def _base(fr, i):
    D, eD, pD, iD = fr["D"], fr["eD"], fr["pD"], fr["iD"]
    el = eD.iloc[i - 1]
    return dict(elev=el, delev7=el - eD.iloc[i - 8], g7=D.iloc[i - 7:i].sum(), g3=D.iloc[i - 3:i].sum(),
                gdays7=(D.iloc[i - 7:i] >= DAY_ON_MWH).sum(), p3=pD.iloc[i - 3:i].sum(),
                p14=pD.iloc[i - 14:i].sum(), inf3=iD.iloc[i - 3:i].mean())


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
    df = training_rows(fr)
    hd = hourly_rows(df)
    cal_from = df.target_day.max() - pd.DateOffset(years=cal_years)
    m = _fit(df, hd, cal_from)
    m["trained_through"] = str(df.target_day.max().date())
    return m


def backtest(fr, test_from="2022-01-01", cal_from="2020-01-01"):
    """Fit on data before test_from (calibrated on cal_from..test_from) and score on test_from onward."""
    df = training_rows(fr)
    hd = hourly_rows(df)
    tf, cf = pd.Timestamp(test_from, tz=TZ), pd.Timestamp(cal_from, tz=TZ)
    m = _fit(df[df.target_day < tf - pd.Timedelta(days=7)], hd[hd.target_day < tf - pd.Timedelta(days=7)], cf)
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
    """Forecast for the 7 days starting today (local)."""
    today = (today or pd.Timestamp.now(tz=TZ)).normalize()
    if today not in fr["D"].index:  # no data yet today: extend the daily frames to today
        idx = pd.date_range(fr["D"].index[0], today, freq="D", tz=TZ)
        fr = dict(fr, D=fr["D"].reindex(idx), eD=fr["eD"].reindex(idx).ffill(), pD=fr["pD"].reindex(idx).fillna(0),
                  iD=fr["iD"].reindex(idx).ffill(), onmat=fr["onmat"].reindex(idx))
    D = fr["D"]
    i = D.index.get_indexer([today])[0]
    if i < 0:
        raise ValueError(f"no data frame row for {today.date()}")
    base = _base(fr, i)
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
