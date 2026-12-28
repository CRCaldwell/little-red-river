"""What the agencies leave out must never turn into a zero, and what they answer must be what was asked (R2-01, R2-02, R2-04)."""
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).parents[1]))
import collect  # noqa: E402
import cwms  # noqa: E402
import model  # noqa: E402

NOW = pd.Timestamp("2026-12-28T12:40:00Z")  # 6:40 AM Central
TODAY = pd.Timestamp("2026-12-28", tz=model.TZ)


# ---------- rain forecast ----------
def rain(monkeypatch, qpf, pop):
    grid = {"properties": {"quantitativePrecipitation": {"values": qpf}, "probabilityOfPrecipitation": {"values": pop}}}
    monkeypatch.setattr(collect, "get", lambda url, *a: json.dumps({"properties": {"forecastGridData": "grid"}} if "points" in url else grid).encode())
    return {d["date"]: (d["rain_in"], d["pop"]) for d in collect.nws_rain(35.5, -92, None, NOW)}


def period(start, hours, value):
    return {"validTime": f"{start}:00:00+00:00/P{hours // 24}DT{hours % 24}H" if hours > 23 else f"{start}:00:00+00:00/PT{hours}H", "value": value}


def test_whole_days_are_added_up(monkeypatch):
    got = rain(monkeypatch, [period("2026-12-28T12", 18, 0), period("2026-12-29T06", 24, 25.4)], [period("2026-12-28T12", 42, 30)])
    assert got == {"2026-12-28": (0.0, 30), "2026-12-29": (1.0, 30)}  # today from this hour on; the day after isn't covered


@pytest.mark.parametrize("hole", ["null", "absent"])
@pytest.mark.parametrize("which", ["rain", "chance"])
def test_a_missing_hour_leaves_the_day_out(monkeypatch, hole, which):
    full = [period("2026-12-28T12", 42, 5)]
    holed = [period("2026-12-28T12", 24, 5), *([period("2026-12-29T12", 6, None)] if hole == "null" else []), period("2026-12-29T18", 12, 5)]
    assert list(rain(monkeypatch, holed if which == "rain" else full, holed if which == "chance" else full)) == ["2026-12-28"]
    assert rain(monkeypatch, None, None) == {}


# ---------- the Corps' answer ----------
NAME = "GreersFerry_Dam.Flow-Res Out.Ave.1Hour.1Hour.Regi-Comp"


@pytest.mark.parametrize("change", [{"name": "Norfork_Dam.Flow-Res Out.Ave.1Hour.1Hour.Regi-Comp"}, {"name": None}, {"office-id": "SWT"}, {"units": "cms"}])
def test_an_answer_about_something_else_is_refused(monkeypatch, change):
    good = {"name": NAME, "office-id": "SWL", "units": "cfs", "values": [[1766900000000, 3100.0, 0]]}
    monkeypatch.setattr(cwms.time, "sleep", lambda s: None)
    monkeypatch.setattr(cwms.net, "fetch", lambda *a: json.dumps(good).encode())
    assert list(cwms.fetch(NAME, NOW - pd.Timedelta(days=1), NOW)) == [3100.0]
    monkeypatch.setattr(cwms.net, "fetch", lambda *a: json.dumps({**good, **change}).encode())
    with pytest.raises(ValueError):
        cwms.fetch(NAME, NOW - pd.Timedelta(days=1), NOW)


def test_every_series_has_a_known_unit():
    assert {k: cwms.UNITS[s.split(".")[1].split("-")[0]] for k, s in cwms.SERIES.items()} == {
        "gen": "MWh", "plant": "cfs", "spill": "cfs", "out": "cfs", "elev": "ft", "tw": "ft", "inflow": "cfs", "precip": "in", "fcout": "cfs"}


# ---------- forecast ----------
def frames(rain_until="2026-12-28T13:00Z", drop=(), inflow_until="2026-12-28T06:00Z"):
    def hourly(v, end):
        return pd.Series(float(v), index=pd.date_range(end=end, periods=24 * 40, freq="h", tz="UTC"))
    gen = hourly(40, "2026-12-28T12:00Z")
    return model.frames(gen.drop(pd.DatetimeIndex(drop)), hourly(455, "2026-12-28T12:00Z"), pd.Series(0.1, index=pd.date_range(end=rain_until, periods=38, freq="D", tz="UTC")),
                        pd.Series(500.0, index=pd.date_range(end=inflow_until, periods=38, freq="D", tz="UTC")), today=TODAY)


class Model:
    """Stands in for each trained part and keeps what it was asked."""
    def __init__(self):
        self.asked = []

    def predict_proba(self, X):
        self.asked.append(X)
        return np.full((len(X), 2), 0.5)

    def predict(self, X):
        return np.full(len(X), 0.5)


def ask(fr):
    m = Model()
    assert len(model.predict(dict.fromkeys(("day", "hour", "mwh", "day_cal", "hour_cal"), m), fr, TODAY)) == 7
    return m.asked[0].iloc[0]


def test_missing_rain_is_never_no_rain():
    known, late = ask(frames()), ask(frames(rain_until="2026-12-23T13:00Z"))
    assert (round(known.p3, 2), round(known.p14, 2)) == (0.3, 1.4)
    assert np.isnan(late.p3) and np.isnan(late.p14) and late.g7 == known.g7


def test_the_model_learns_to_do_without_rain():
    days = pd.date_range("2025-01-01", periods=400, freq="D", tz=model.TZ)
    df = pd.DataFrame([{"target_day": d + pd.DateOffset(days=k - 1), "lead": k, "p3": 1.0, "p14": 2.0} for d in days for k in model.LEADS])
    got = model.no_rain(df)
    share = got.p3.isna().mean()
    assert 0.15 < share < 0.35 and (got.p3.isna() == got.p14.isna()).all() and df.p3.notna().all()
    made = got.target_day.dt.tz_localize(None) - pd.to_timedelta(got.lead - 1, unit="D")
    assert got.p3.isna().groupby(made).nunique().max() == 1  # one forecast has rain for all of its days, or for none


def test_hours_not_posted_yet_are_not_idle_hours():
    end = pd.date_range("2026-12-28T04:00Z", periods=3, freq="h")  # the last three of yesterday, Central
    fr = frames(drop=end)
    assert fr["D"].loc[TODAY - pd.DateOffset(days=1)] == 24 * 40


def test_no_forecast_when_much_is_missing():
    with pytest.raises(ValueError, match="generation is not known for 6 hours"):
        frames(drop=pd.date_range("2026-12-26T12:00Z", periods=6, freq="h"))
    with pytest.raises(ValueError, match="inflow"):
        ask(frames(inflow_until="2026-12-20T06:00Z"))


def test_the_night_the_clocks_change():
    for today in ("2026-03-09", "2026-11-02"):
        t = pd.Timestamp(today, tz=model.TZ)
        H = pd.Series(40.0, index=pd.date_range(t - pd.DateOffset(days=20), t, freq="h"))
        assert model.bridge(H.iloc[:-3], t).notna().all()
