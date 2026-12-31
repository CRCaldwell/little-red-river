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
import net  # noqa: E402
import train  # noqa: E402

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
def frames(rain_until="2026-12-28T13:00Z", drop=(), inflow_until="2026-12-28T06:00Z", lake_until="2026-12-28T12:00Z"):
    def hourly(v, end):
        return pd.Series(float(v), index=pd.date_range(end=end, periods=24 * 40, freq="h", tz="UTC"))
    gen = hourly(40, "2026-12-28T12:00Z")
    return model.frames(gen.drop(pd.DatetimeIndex(drop)), hourly(455, lake_until), pd.Series(0.1, index=pd.date_range(end=rain_until, periods=38, freq="D", tz="UTC")),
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
    """What the trained parts are asked for tomorrow's forecast, first row."""
    m = Model()
    assert len(model.predict({**dict.fromkeys(("trees", "line", "habit", "hour", *model.AMOUNTS), m), "weights": model.START, "units": 2, "unit_mw": 48}, fr, TODAY)) == 7
    return m.asked[0].iloc[0]


def test_missing_rain_is_never_no_rain():
    known, late = ask(frames()), ask(frames(rain_until="2026-12-23T13:00Z"))
    assert (round(known.p3, 2), round(known.p14, 2)) == (0.3, 1.4)
    assert np.isnan(late.p3) and np.isnan(late.p14) and late.g7 == known.g7


def test_the_model_learns_to_do_without_rain_and_inflow():
    days = pd.date_range("2025-01-01", periods=400, freq="D", tz=model.TZ)
    df = pd.DataFrame([{"i": i, "lead": k, "p3": 1.0, "p14": 2.0, "inf3": 3.0, "inf1": 3.0} for i in range(len(days)) for k in model.LEADS])
    got = model.late_inputs(df)
    assert 0.15 < got.p3.isna().mean() < 0.35 and 0.15 < got.inf3.isna().mean() < 0.35
    assert (got.p3.isna() == got.p14.isna()).all() and (got.p3.isna() & got.inf3.isna()).any() and df.notna().all(axis=None)
    assert got[["p3", "inf3"]].isna().groupby(got.i).nunique().max().max() == 1  # a forecast has them for all of its days, or for none


def test_hours_not_posted_yet_are_not_idle_hours():
    end = pd.date_range("2026-12-28T04:00Z", periods=3, freq="h")  # the last three of yesterday, Central
    fr = frames(drop=end)
    assert fr["D"].loc[TODAY - pd.DateOffset(days=1)] == 24 * 40


def ends(day, first, hours):
    """The Corps' stamps (each hour's end) of some hours of a Central day."""
    return pd.date_range(pd.Timestamp(day, tz=model.TZ) + pd.Timedelta(hours=first + 1), periods=hours, freq="h").tz_convert("UTC")


@pytest.mark.parametrize("drop", [
    [h for k in range(21, 28) for h in ends(f"2026-12-{k}", 8, 4)],  # four hours of each day: 28 in all
    ends("2026-12-24", 20, 4),  # the end of an earlier day
    ends("2026-12-22", 10, 2),  # two hours running
    [h for k in range(21, 25) for h in ends(f"2026-12-{k}", 8, 1)],  # one hour too often
    ends("2026-12-27", 19, 5),  # more than the normal delay
])
def test_no_forecast_with_a_gap_that_is_not_the_normal_delay(drop):
    with pytest.raises(ValueError, match=f"generation is not known for {len(drop)} hours"):
        frames(drop=drop)


def test_a_single_hour_the_corps_skipped_is_filled_from_the_hours_beside_it():
    drop = [*ends("2026-12-22", 10, 1), *ends("2026-12-25", 10, 1), *ends("2026-12-27", 13, 1), *ends("2026-12-27", 22, 2)]
    fr = frames(drop=drop)  # with the normal delay at the end of yesterday as well
    assert (fr["D"].loc["2026-12-21":"2026-12-27"] == 24 * 40).all()
    H = pd.Series([0.0, 0, np.nan, 40, 40] + [0.0] * 200, index=pd.date_range(TODAY - pd.DateOffset(days=7), periods=205, freq="h"))
    assert model.bridge(H[H.index < TODAY], TODAY).iloc[2] == 20


def test_a_figure_that_cannot_be_one_is_no_reading(monkeypatch):
    values = [[1766900000000, 200.0, 0], [1766903600000, -2.40339153254914e+40, 0], [1766907200000, None, 5], [1766910800000, 201.0, 0]]
    monkeypatch.setattr(cwms.net, "fetch", lambda *a: json.dumps({"name": NAME, "office-id": "SWL", "units": "cfs", "values": values}).encode())
    assert list(cwms.fetch(NAME, NOW - pd.Timedelta(days=1), NOW)) == [200, 201]


def test_an_earlier_inflow_or_lake_level_is_not_carried_forward():
    assert ask(frames()).inf3 == 500
    assert np.isnan(ask(frames(inflow_until="2026-12-26T06:00Z")).inf3)  # yesterday's is missing
    with pytest.raises(ValueError, match="lake level"):
        ask(frames(lake_until="2026-12-27T05:00Z"))  # nothing yesterday


def test_the_night_the_clocks_change():
    for today in ("2026-03-09", "2026-11-02"):
        t = pd.Timestamp(today, tz=model.TZ)
        H = pd.Series(40.0, index=pd.date_range(t - pd.DateOffset(days=20), t, freq="h"))
        assert model.bridge(H.iloc[:-3], t).notna().all()


# ---------- training ----------
def test_a_history_with_a_hole_is_refused_and_finished_later(monkeypatch, tmp_path):
    asked, down = [], ["2020"]

    def fetch(name, begin, end, **k):
        asked.append(begin.year)
        if str(begin.year) in down:
            raise OSError("HTTP Error 500")
        return pd.Series(1.0, index=pd.date_range(begin, end, freq="D"))
    monkeypatch.setattr(cwms, "fetch", fetch)

    def get():
        return cwms.history("GreersFerry_Dam", ("gen", "elev"), pd.Timestamp("2018-01-01", tz="UTC"), pd.Timestamp("2023-01-01", tz="UTC"), tmp_path, net.Deadline("test", 60))
    with pytest.raises(ValueError, match=r"4 of 6 pieces.*gen from 2020"):
        get()
    asked.clear(), down.clear()
    got = get()
    assert asked == [2020, 2020]  # only what was missing
    assert all(len(s) == 5 * 365 + 2 and s.index.is_unique for s in got.values())


def test_one_dam_that_fails_keeps_its_model_and_the_others_are_trained(monkeypatch, tmp_path, capsys):
    for name in ("OUT", "MODELS"):
        monkeypatch.setattr(train, name, tmp_path / name)
    done = []

    def one(dam, within):
        if dam["id"] == "bull_shoals":
            raise ValueError("history not complete")
        done.append(dam["id"])
    monkeypatch.setattr(train, "train", one)
    with pytest.raises(SystemExit, match="not trained: bull_shoals"):
        train.main([])
    assert done == ["greers_ferry", "norfork", "beaver"] and "keeps the model it has" in capsys.readouterr().out
