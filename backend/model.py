"""Generation forecast for the next 7 days: the chance of generation per day and per hour, and how many units.

What it knows is only what is known when the forecast is made: the lake level and its trend, recent generation, recent basin rain and
inflow, the season, the weekday, holidays, and the forecast temperatures of the region that uses the power (demand.py). Days for which
SWPA has already posted its schedule don't need a guess: plan.py puts the schedule first.

How it learns: every week it is fitted again on all days since 2006, the newest included. Before that, `replay` goes back to 2022 and
forecasts each year with a model that had only seen the days before it. Those honest errors decide how much each part counts: gradient
boosting, a plain logistic regression and a simpler one of recent habits for the day's chance; the model against "like yesterday" for the amounts. They are also
the accuracy the apps show.

Why not a calibration on the last two years, as before: 2020 and 2021 were so wet that Norfork ran nearly every day. Calibrated on them,
every forecast came out high, and days given 70 to 90% had generation 48% of the time.
"""
from __future__ import annotations

import numpy as np
import pandas as pd
from pandas.tseries.holiday import USFederalHolidayCalendar
from sklearn.ensemble import HistGradientBoostingClassifier as HGC
from sklearn.ensemble import HistGradientBoostingRegressor as HGR
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import brier_score_loss, roc_auc_score
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

import demand

TZ = "America/Chicago"
VERSION = 3
# An hour counts as "generating" at >= 10 MWh, and a day when at least one of its hours does. Not by the day's total: Bull Shoals
# always lets a little water through a turbine (about 8 MWh an hour), which made every day a "generating" day, 98% sure, on days when
# no hour was likely.
ON_MWH = 10
LEADS = range(1, 8)
CALENDAR = ["lead", "sdoy", "cdoy", "dow", "hol"]
DAY = CALENDAR + ["elev", "delev7", "delev2", "g1", "g3", "g7", "gdays7", "on14", "on30", "idle", "uh1", "gh1", "um7", "on_wk", "uh_wk", "gh_wk", "uh7", "uh30",
                  "p3", "p14", "inf3", "inf1", "high", "low"]
LINE = ["lead", "sdoy", "cdoy", "weekend", "hol", "elev", "elev_s", "elev_c", "delev7", "delev2", "g3", "gdays7", "on14", "on30", "lidle", "on1", "on1_lead", "on_wk",
        "heat", "cold"]
HABIT = ["lead", "on1", "on1_lead", "gdays7", "on14", "on30", "lidle", "on_wk", "weekend", "hol", "elev", "delev7", "delev2"]
HOUR = CALENDAR + ["elev", "delev7", "delev2", "g1", "g3", "g7", "gdays7", "on30", "idle", "uh_wk", "inf3", "high", "low", "hour", "hf", "hc", "h1", "hw"]
AMOUNTS = {"uh": "uh1", "gh": "gh1", "pk": "pk1", "dmwh": "g1"}  # what is forecast: the same figure for yesterday
SHARES = (0.0, 0.25, 0.5, 0.75, 1.0)
MIXES = [(a, b, round(1 - a - b, 2)) for a in SHARES for b in SHARES if a + b <= 1]  # shares of trees, line and habit
TREES = dict(max_iter=150, learning_rate=0.05, max_leaf_nodes=12, min_samples_leaf=80, l2_regularization=5.0, random_state=0)


# ---------- the Corps' series as days and hours ----------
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
    return dict(H=H, D=D, on=day_on(H, D), onmat=onmat, eD=eD, pD=pD, iD=iD)


def day_on(H: pd.Series, D: pd.Series) -> pd.Series:
    """1 for each day with an hour of generation, 0 for one without, NaN where the day isn't known."""
    return (H.resample("D").max().reindex(D.index) >= ON_MWH).astype(float).where(D.notna())


def bridge(H: pd.Series, today: pd.Timestamp, most: int = 4, single: int = 3) -> pd.Series:
    """Hourly generation with no gaps in the seven days before `today`. Just after midnight the last hours of yesterday aren't posted
    yet, and counted as nothing they would make the dam look idle: up to `most` hours before midnight take the average of that hour on
    the six days before. The Corps also skips a single hour now and then (Norfork, December 30, 2026, 1 PM): up to `single` of those, each
    between two known hours, take the average of the two. Any other gap is not a normal delay, so there is no forecast."""
    week = H.reindex(pd.date_range(today - pd.DateOffset(days=7), today, freq="h", inclusive="left"))
    between = (week.shift(1) + week.shift(-1)) / 2  # NaN beside another gap
    if (week.isna() & between.notna()).sum() <= single:
        week = week.fillna(between)
    gaps = week.index[week.isna()]
    if len(gaps) and gaps[0] < today - pd.Timedelta(hours=most):
        raise ValueError(f"generation is not known for {len(gaps)} hours from {gaps[0]:%Y-%m-%d %H:%M}")
    return week.fillna(week.groupby(week.index.hour).transform("mean")).combine_first(H).asfreq("h")


def unit_matrix(H: pd.Series, unit_mw: float, units: int, days: pd.DatetimeIndex) -> pd.DataFrame:
    """Units per hour = hourly MWh / one unit's full-load MW, rounded and clipped to the plant: two units at half load read as one."""
    U = np.clip(np.floor(H / unit_mw + 0.5), 0, units)
    return U.groupby([U.index.normalize(), U.index.hour]).first().unstack().reindex(days).reindex(columns=range(24))


def usace_forecast(fcout: pd.Series | None) -> pd.Series:
    """USACE daily release forecast (cfs), indexed by local day. Shown and archived, not used by the model: CWMS keeps only the last
    figure per day, so its history can't show how good a 3-day-ahead one is."""
    if fcout is None or len(fcout) == 0:
        return pd.Series(dtype=float, index=pd.DatetimeIndex([], tz=TZ))
    f = fcout.copy()
    # daily values are stamped at the END of the day (local midnight that follows it)
    f.index = f.index.tz_convert(TZ).normalize() - pd.Timedelta(days=1)
    f = f[~f.index.duplicated(keep="last")]
    return f.where(np.isfinite(f) & (f >= 0) & (f < 5e5))


# ---------- what the model sees ----------
def table(fr, units: int, unit_mw: float, last_only=False, folder=demand.FOLDER):
    """(rows, hourly patterns). One row per day a forecast is made on ("origin") and day ahead ("lead"): what was known before the
    origin day began, and what the target day then did (NaN if not known). `last_only`: just the last day, for a forecast."""
    D, days = fr["D"], fr["D"].index
    Um = unit_matrix(fr["H"], unit_mw, units, days).values
    on_h = fr["onmat"].reindex(days).reindex(columns=range(24)).values
    whole = pd.Series(np.isnan(Um).sum(axis=1) <= 1, index=days)  # one hour doesn't exist when the clocks go forward
    U = pd.DataFrame(np.nan_to_num(Um), index=days).where(whole)
    uh, gh, pk = U.sum(axis=1, min_count=1), (U > 0).sum(axis=1).where(whole).astype(float), U.max(axis=1)
    on = fr["on"]
    e, p, q = fr["eD"], fr["pD"], fr["iD"]
    off = (on == 0).astype(int)
    known = pd.DataFrame({
        "elev": e, "delev7": e - e.shift(7), "delev2": e - e.shift(2), "g1": D, "g3": D.rolling(3).sum(), "g7": D.rolling(7).sum(), "gdays7": on.rolling(7).sum(),
        "on14": on.rolling(14, 7).mean(), "on30": on.rolling(30, 14).mean(), "idle": off.groupby((off == 0).cumsum()).cumsum().clip(upper=30),
        "on1": on, "uh1": uh, "gh1": gh, "pk1": pk, "um7": pk.rolling(7, 1).max(), "uh7": uh.rolling(7, 4).mean(), "uh30": uh.rolling(30, 14).mean(),
        "p3": p.rolling(3).sum(), "p14": p.rolling(14).sum(), "inf3": q.rolling(3).mean(), "inf1": q}).shift(1)
    high, low = demand.temperatures(days, folder)
    holidays = USFederalHolidayCalendar().holidays(days[0].tz_localize(None), days[-1].tz_localize(None) + pd.Timedelta(days=8))
    rows = []
    for L in LEADS:
        r = known.copy()
        t = days.tz_localize(None) + pd.Timedelta(days=L - 1)
        r["i"], r["lead"], r["target_day"], r["dow"], r["hol"] = np.arange(len(days)), L, t.tz_localize(TZ), t.dayofweek, t.isin(holidays).astype(int)
        r["sdoy"], r["cdoy"] = np.sin(2 * np.pi * t.dayofyear / 365.25), np.cos(2 * np.pi * t.dayofyear / 365.25)
        r["high"], r["low"] = high[:, L - 1], low[:, L - 1]
        r["on_wk"], r["uh_wk"], r["gh_wk"] = (x.shift(8 - L) for x in (on, uh, gh))  # the same weekday a week before the target
        for k, x in (("on", on), ("dmwh", D), ("uh", uh), ("gh", gh), ("pk", pk)):
            r[k] = x.shift(1 - L)
        rows.append(r.iloc[-1:] if last_only else r)
    X = pd.concat(rows, ignore_index=True)
    X["weekend"], X["on1"], X["lidle"] = (X.dow >= 5).astype(int), (X.on1 == 1).astype(int), np.log1p(X.idle)
    X["on1_lead"], X["elev_s"], X["elev_c"] = X.on1 / X.lead, X.elev * X.sdoy, X.elev * X.cdoy
    X["heat"], X["cold"] = np.maximum(X.high - 82, 0), np.maximum(45 - X.low, 0)
    if not last_only:
        X = X[X[["elev", "delev7", "g7", "uh1", "on", "uh", "dmwh"]].notna().all(axis=1) & (X.i >= 14)].reset_index(drop=True)
    return X, dict(on=on_h, units=np.nan_to_num(Um), last7=_mean_before(on_h, 7), lit=_lit(on_h), lit_units=_lit(np.nan_to_num(Um)))


def _mean_before(a, n):
    """For each day the average of the `n` days before it, hour by hour."""
    s = pd.DataFrame(a).rolling(n, 1).mean().shift(1)
    return s.values


def _lit(a, n=10):
    """For each day the average of the last `n` days that had generation: the hours this dam runs when it runs."""
    out, keep = np.zeros_like(a), []
    for i in range(len(a)):
        if keep:
            out[i] = np.nan_to_num(np.mean(keep[-n:], axis=0))
        if np.nansum(a[i]) > 0:
            keep.append(np.nan_to_num(a[i]))
    return out


def late_inputs(X, share=0.25):
    """The Corps can post the basin rain and the daily inflow days late (no rain from December 24 to 28, 2026). So the model also
    learns from days on which one or both are blank, picked by chance, and gives a forecast without them: read as zero, or as an
    earlier day's, they would mislead."""
    out, chance = X.copy(), np.random.default_rng(0)
    n = int(X.i.max()) + 1
    for late in (["p3", "p14"], ["inf3", "inf1"]):
        out.loc[(chance.random(n) < share)[X.i.values.astype(int)], late] = np.nan
    return out


def hourly(X, pat):
    """24 rows for each row: the hour, and what that hour did recently."""
    i, wk = X.i.values.astype(int), X.i.values.astype(int) + X.lead.values.astype(int) - 8
    out = X.loc[X.index.repeat(24)].reset_index(drop=True)
    out["hour"] = np.tile(np.arange(24), len(X))
    for k, v in (("hf", pat["last7"][i]), ("hc", pat["lit"][i]), ("h1", pat["on"][i - 1]), ("hw", pat["on"][wk])):
        out[k] = v.ravel()
    return out


# ---------- fitting ----------
def fit(X, pat):
    X = late_inputs(X)
    both = X.on.nunique() > 1
    m = {"trees": HGC(**TREES).fit(X[DAY], X.on) if both else None}
    for k, columns in (("line", LINE), ("habit", HABIT)):
        m[k] = make_pipeline(StandardScaler(), LogisticRegression(alpha=20.0, max_iter=500)).fit(_filled(X)[columns], X.on) if both else None
    some = X[(X.i + X.lead) % 5 == 0]  # a fifth of the days teaches the hours as well as all of them, in a fifth of the time
    h = hourly(some, pat)
    h["y"] = pat["on"][(some.i + some.lead - 1).values.astype(int)].ravel()
    h = h.dropna(subset=["y"])
    m["hour"] = HGC(**{**TREES, "max_iter": 200}).fit(h[HOUR], h.y)
    for t in AMOUNTS:
        m[t] = HGR(loss="absolute_error", **TREES).fit(X[DAY], X[t])
    return m


def _filled(X):
    return X.fillna({"on_wk": X.on1, "on14": X.gdays7 / 7, "on30": X.gdays7 / 7, "delev2": 0})


def parts(m, X, pat) -> pd.DataFrame:
    """What each part of the model says for these rows, before they are put together."""
    always = np.ones(len(X))
    out = pd.DataFrame({k: always if m[k] is None else m[k].predict_proba(x)[:, 1] for k, x in (("trees", X[DAY]), ("line", _filled(X)[LINE]), ("habit", _filled(X)[HABIT]))}, index=X.index)
    for t in AMOUNTS:
        out["m_" + t] = np.maximum(m[t].predict(X[DAY]), 0)
    out["hours"] = list(m["hour"].predict_proba(hourly(X, pat)[HOUR])[:, 1].reshape(-1, 24))
    return out


START = {"day": (0.25, 0.25, 0.5), **{t: dict.fromkeys(LEADS, 0.5) for t in AMOUNTS}, "hours": 0.5}


def _mix(shares, P):
    return shares[0] * P.trees + shares[1] * P.line + shares[2] * P.habit


def lift(hours, p, gh, share: float):
    """The hours' chances, raised on a day that is likelier to run than they say. They come from a model of their own, which at Bull
    Shoals gave the best hour of a likely day 38% where it ran 74% of the time. Raised all the way (`share` 1) they add up to the hours
    the day should bring, its chance times its hours of generation. No hour is likelier than its day."""
    h, p = np.clip(hours, 0.001, 0.999), np.asarray(p, float)[:, None]
    L, want = np.log(h / (1 - h)), p[:, 0] * np.clip(np.round(gh), 1, 24)

    def raised(by):
        return np.minimum(1 / (1 + np.exp(-L - by[:, None])), p)
    low, high = np.zeros(len(h)), np.full(len(h), 8.0)
    short = raised(low).sum(axis=1) < want
    for _ in range(25):
        mid = (low + high) / 2
        up = raised(mid).sum(axis=1) < want
        low, high = np.where(up, mid, low), np.where(up, high, mid)
    return np.clip(raised(np.where(short, high * share, 0.0)), 0.01, 0.98)


def weigh(X, P, pat) -> dict:
    """How much each part counts, from forecasts already made and what then happened."""
    w = {"day": min(MIXES, key=lambda s: ((_mix(s, P) - X.on) ** 2).mean())}
    for t, y in AMOUNTS.items():
        w[t] = {L: min(SHARES, key=lambda s: (s * P.loc[k, "m_" + t] + (1 - s) * X.loc[k, y] - X.loc[k, t]).abs().mean()) for L in LEADS for k in [X.lead == L]}
    ran, f = pat["on"][(X.i + X.lead - 1).values.astype(int)], _amounts(w, X, P)
    w["hours"] = min((0.0, 0.5, 1.0), key=lambda s: np.nanmean((lift(np.stack(P.hours), f.p, f.gh, s) - ran) ** 2))
    return w


def _amounts(w, X, P) -> pd.DataFrame:
    """The day's chance and its amounts."""
    out = pd.DataFrame({"p": np.clip(_mix(w["day"], P), 0.02, 0.98)}, index=X.index)
    for t, y in AMOUNTS.items():
        s = X.lead.map(w[t]).values
        out[t] = s * P["m_" + t] + (1 - s) * X[y]
    return out


def together(w, X, P, pat, units) -> pd.DataFrame:
    """The forecast: the day's chance, each hour's, and the units."""
    out = _amounts(w, X, P)
    out["hourly"] = list(lift(np.stack(P.hours), out.p, out.gh, w.get("hours", START["hours"])))  # a model saved before December 31, 2026 has none
    out["units"] = [shape_day(h, pat["lit_units"][int(i)], p, uh, gh, pk, units) for h, i, p, uh, gh, pk in zip(P.hours, X.i, out.p, out.uh, out.gh, out.pk)]
    return out


def shape_day(hours, level, p, uh, gh, pk, units):
    """24 whole unit counts out of a day's unit-hours, hours and peak: in the hours the model finds likeliest, with more units in the
    hours that usually have more. It never contradicts the day's chance: none on a day more likely dark than not, at least one hour on
    any other."""
    likely = np.zeros(24, int)
    if p < 0.5:
        return likely
    gh = int(np.clip(round(gh), 1, 24))
    cap = int(np.clip(round(pk), 1, units))
    on = np.sort(np.argsort(-np.asarray(hours), kind="stable")[:gh])
    likely[on] = 1
    target = int(round(min(uh, cap * gh)))
    w = np.maximum(np.asarray(level, float)[on], 1e-3)
    want = np.minimum(w / w.sum() * target, cap)
    while likely.sum() < target:
        room = np.where(likely[on] < cap, want - likely[on], -np.inf)
        likely[on[int(np.argmax(room))]] += 1
    return likely


def replay(X, pat, units, start=2019, score=2022):
    """Forecasts of every year since `start`, each by a model fitted only on the days before that year, put together with what the years
    before it had taught: (rows, parts) of all of them, for `weigh`, and (rows, forecasts) from `score` on."""
    old, made = [], []
    for year in range(start, X.target_day.dt.year.max() + 1):
        a, b = pd.Timestamp(f"{year}-01-01", tz=TZ), pd.Timestamp(f"{year + 1}-01-01", tz=TZ)
        origin = X.target_day.dt.tz_localize(None) - pd.to_timedelta(X.lead - 1, unit="D")
        learn, test = X[X.target_day < a], X[(origin >= a.tz_localize(None)) & (origin < b.tz_localize(None))]
        if len(test) == 0:
            continue
        P = parts(fit(learn, pat), test, pat)
        w = weigh(*(pd.concat(v) for v in zip(*old)), pat) if old else START
        old.append((test, P))
        if year >= score:
            made.append((test, together(w, test, P, pat, units)))
    return *(pd.concat(v) for v in zip(*old)), *(pd.concat(v) for v in zip(*made))


def train(fr, units: int, unit_mw: float, folder=demand.FOLDER):
    """(model, accuracy)"""
    X, pat = table(fr, units, unit_mw, folder=folder)
    seen, P, tested, made = replay(X, pat, units)
    m = fit(X, pat)
    m |= {"version": VERSION, "units": units, "unit_mw": unit_mw, "weights": weigh(seen, P, pat), "trained_through": str(X.target_day.max().date())}
    return m, accuracy(tested, made, pat)


def accuracy(X, made, pat) -> dict:
    """The figures the apps show, from `replay`."""
    y, p = X.on.values, made.p.values
    j, i = (X.i + X.lead - 1).values.astype(int), X.i.values.astype(int)
    real, ph = pat["on"][j], np.stack(made.hourly.values)
    ok = ~np.isnan(real)
    yesterday = X.on1.values
    U, units_real, units_yest = np.stack(made.units.values), pat["units"][j], pat["units"][i - 1]
    last7 = np.round(pd.DataFrame(pat["units"]).rolling(7, 1).mean().shift(1).values[i])

    def share(v, d=3):
        return round(float(np.mean(v)), d)

    def auc(a, b):
        return round(float(roc_auc_score(a, b)), 3) if len(np.unique(a)) > 1 else None

    def day_err(A, k):
        A, Y = A[k], units_real[k]
        return dict(unit_hours_mae=share(np.abs(A.sum(1) - Y.sum(1)), 2), gen_hours_mae=share(np.abs((A > 0).sum(1) - (Y > 0).sum(1)), 2),
                    peak_units_exact=share(A.max(1) == Y.max(1)), hour_units_exact=share(A == Y), hour_units_within1=share(np.abs(A - Y) <= 1))
    leads = {L: (X.lead == L).values for L in LEADS}
    res = {"test_period": f"{X.target_day.min().date()} to {X.target_day.max().date()}", "days_scored": int(leads[1].sum()),
           "day_base_rate": share(y), "day_accuracy": share((p >= .5) == y), "day_accuracy_always_yes": share(y), "day_accuracy_yesterday": share(yesterday == y),
           "day_auc": auc(y, p) or 0.5, "day_brier": share((p - y) ** 2), "hour_auc": auc(real[ok], ph[ok]) or 0.5, "hour_brier": share((ph[ok] - real[ok]) ** 2),
           "mwh_mae": share(np.abs(made.dmwh - X.dmwh), 0), "mwh_mean": share(X.dmwh, 0),
           "by_lead": {L: {"day_accuracy": share((p[k] >= .5) == y[k]), "day_accuracy_yesterday": share(yesterday[k] == y[k]), "day_brier": share((p[k] - y[k]) ** 2),
                           "hour_auc": auc(real[k][ok[k]], ph[k][ok[k]])} for L, k in leads.items()},
           "calibration": [],
           "units": {"mean_unit_hours": share(X.uh, 1), "mean_gen_hours": share(X.gh, 1),
                     "by_lead": {L: {"forecast": day_err(U, k), "yesterday": day_err(units_yest, k), "last7": day_err(last7, k)} for L, k in leads.items()}}}
    edges = [0, .1, .3, .5, .7, .9, 1.0001]
    for a, b in zip(edges, edges[1:]):
        k = (p >= a) & (p < b)
        if k.any():
            res["calibration"].append({"bin": f"{a:.0%}-{min(b, 1):.0%}", "n": int(k.sum()), "predicted": share(p[k], 2), "observed": share(y[k], 2)})
    return res


# ---------- the forecast ----------
def predict(m, fr, today: pd.Timestamp, folder=demand.FOLDER) -> list[dict]:
    """The 7 days from today (local). The rain, the inflow and the temperatures may be unknown, nothing else."""
    today = today.normalize()
    days = pd.date_range(fr["D"].index[0], today, freq="D", tz=TZ)
    fr = dict(fr, **{k: fr[k].reindex(days) for k in ("D", "on", "eD", "pD", "iD", "onmat")})
    for name, x in (("generation", fr["D"].iloc[-8:-1]), ("lake level", fr["eD"].iloc[[-9, -2]] if len(days) > 14 else fr["eD"])):
        if len(days) < 15 or x.isna().any():
            raise ValueError(f"the {name} of the days before {today.date()} is not known")
    X, pat = table(fr, m["units"], m["unit_mw"], last_only=True, folder=folder)
    f = together(m["weights"], X, parts(m, X, pat), pat, m["units"])
    return [day_entry(str(t.date()), int(L), float(r.p), float(r.dmwh), r.hourly, r.units) for t, L, r in zip(X.target_day, X.lead, f.itertuples())]


def day_entry(date: str, lead: int, p: float, mwh: float, hourly_p, likely) -> dict:
    """One day as the apps read it."""
    likely = [int(u) for u in likely]
    on = [h for h, u in enumerate(likely) if u > 0]
    return {"date": date, "lead": lead, "p_generate": round(p, 3), "expected_mwh": round(max(mwh, 0)), "hourly_p": [round(float(x), 3) for x in hourly_p],
            "likely_units": likely, "unit_hours": sum(likely), "gen_hours": len(on),
            "unit_hours_by_level": [{"units": k, "hours": likely.count(k)} for k in range(1, max(likely) + 1) if k in likely],
            "gen_window": {"start_hour": on[0], "end_hour": on[-1] + 1, "max_units": max(likely), "contiguous": on[-1] - on[0] + 1 == len(on)} if on else None}
