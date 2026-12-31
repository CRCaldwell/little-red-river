"""The generation forecast: what it may know, that it never contradicts itself, the posted schedule first, and its own record."""
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).parents[1]))
import demand  # noqa: E402
import model  # noqa: E402
import plan  # noqa: E402
import scorecard  # noqa: E402

TZ = model.TZ
DAM = {"swpa_code": "NFD", "unit_mw": 41, "units": 2}
NOW = pd.Timestamp("2026-12-30T18:00Z")


def history(days=900, end="2026-12-30"):
    """A made-up dam that runs from 3 to 9 PM on weekdays, and not at all every third fortnight."""
    last = pd.Timestamp(end, tz=TZ)
    t = pd.date_range(last - pd.DateOffset(days=days), last, freq="h")
    fortnight = (t.dayofyear // 14) % 3
    gen = pd.Series(np.where((t.dayofweek < 5) & (t.hour >= 15) & (t.hour < 21) & (fortnight > 0), 60.0, 0.0), index=t + pd.Timedelta(hours=1))
    daily = pd.date_range(t[0], t[-1], freq="D", normalize=True)
    return gen, pd.Series(552 + np.sin(np.arange(len(t)) / 900), index=t), pd.Series(0.1, index=daily), pd.Series(900.0, index=daily)


# ---------- what the model may know ----------
def test_no_row_knows_anything_of_its_own_day_or_later():
    """Whatever the dam did from the origin day on may only change what is to be forecast, never what the forecast is made from."""
    gen, *rest = history(200)
    cut = pd.Timestamp("2026-11-20", tz=TZ)
    other = gen.where(gen.index <= cut, 82.0)  # stamped at each hour's end: the day before `cut` stays whole
    a, b = (model.table(model.frames(g, *rest), 2, 41)[0] for g in (gen, other))
    origin = a.target_day.dt.tz_localize(None) - pd.to_timedelta(a.lead - 1, unit="D")
    k = (origin <= cut.tz_localize(None)).values
    asked = sorted(set(model.DAY + model.LINE + model.HABIT))
    pd.testing.assert_frame_equal(a.loc[k, asked], b.loc[k, asked])
    assert not a.loc[k, "uh"].equals(b.loc[k, "uh"])


def test_a_forecast_is_asked_the_same_as_in_training():
    """The last row of the training table and the row of a live forecast made that day must be the same."""
    h = history(200)
    whole, live = (model.frames(*x) for x in (h, [s[s.index > s.index[-1] - pd.Timedelta(days=40)] for s in h]))
    X, _ = model.table(whole, 2, 41)
    day = whole["D"].index[-8]
    fr = {k: v[v.index < day + pd.Timedelta(days=1)] for k, v in live.items()}
    Z, _ = model.table(fr, 2, 41, last_only=True)
    trained = X[X.i == len(whole["D"]) - 8].set_index("lead")
    asked = [c for c in dict.fromkeys(model.DAY + model.LINE + model.HABIT) if c != "lead"]
    pd.testing.assert_frame_equal(trained[asked], Z.set_index("lead")[asked], check_dtype=False)


# ---------- the whole model on a dam with a plain habit ----------
@pytest.fixture(scope="module")
def trained():
    gen, *rest = history()
    replay = model.replay
    model.replay = lambda X, pat, units: replay(X, pat, units, start=2025, score=2026)  # three years of history, not twenty
    try:
        return (*model.train(model.frames(gen, *rest), 2, 41), (gen, *rest))
    finally:
        model.replay = replay


def test_it_learns_a_plain_habit(trained):
    m, tested, _ = trained
    assert tested["day_accuracy"] > 0.85 > tested["day_accuracy_yesterday"] and tested["days_scored"] > 300
    assert sum(m["weights"]["day"]) == 1 and set(m["weights"]["uh"]) == set(model.LEADS)
    json.dumps(tested, allow_nan=False)


def test_a_day_never_contradicts_itself(trained):
    m, _, h = trained
    today = pd.Timestamp("2026-12-28", tz=TZ)
    got = model.predict(m, model.frames(*[s[(s.index > today - pd.Timedelta(days=40)) & (s.index <= today)] for s in h], today=today), today)
    assert [d["lead"] for d in got] == list(range(1, 8)) and got[0]["date"] == "2026-12-28"
    for d in got:
        assert (d["gen_hours"] > 0) == (d["p_generate"] >= 0.5)
        assert max(d["hourly_p"]) <= d["p_generate"] + 1e-9 and max(d["likely_units"]) <= 2


@pytest.mark.parametrize("p,uh,gh,pk", [(0.9, 0, 0, 0), (0.9, 90, 30, 9), (0.51, 7.4, 3.2, 2), (0.9, 5, 3, 1)])
def test_units_of_a_day_likely_to_run(p, uh, gh, pk):
    got = model.shape_day(np.linspace(0, 1, 24), np.ones(24), p, uh, gh, pk, 2)
    assert (got > 0).sum() == np.clip(round(gh), 1, 24) and got.max() <= max(1, min(2, pk)) and got[-1] > 0


def test_units_of_a_day_likely_dark():
    assert model.shape_day(np.ones(24), np.ones(24), 0.49, 30, 12, 2, 2).sum() == 0


def test_a_trickle_all_day_is_not_generation(tmp_path):
    """Bull Shoals' smallest flow makes 8 MWh an hour, 200 a day."""
    trickle, one_hour = [8.0] * 24, [8.0] * 23 + [46.0]
    H = pd.Series(trickle + one_hour, index=pd.date_range("2026-12-26", periods=48, freq="h", tz=TZ))
    D = H.resample("D").sum()
    assert list(model.day_on(H, D)) == [0, 1] and np.isnan(model.day_on(H, D.where(D > 200)).iloc[0])
    assert [plan._day(x) for x in (trickle, one_hour)] == ["off", "on"]
    for k in ("26", "27"):
        (tmp_path / f"{k}.json").write_text(json.dumps({"date": f"2026-12-{k}", "versions": [{"fetched_at": "2026-12-25T12:00Z", "projects": {"BSD": one_hour}}]}))
    assert plan.learn(tmp_path, "BSD", H)["day"]["on"] == [1, 2]


def test_the_hours_of_a_likely_day_are_raised_towards_it():
    hours = np.array([[0.02] * 20 + [0.1, 0.12, 0.08, 0.04]] * 2 + [[0.9] * 24])
    p, gh = np.array([0.9, 0.05, 0.6]), np.array([3, 0, 5])
    none, some, full = (model.lift(hours, p, gh, s) for s in (0.0, 0.5, 1.0))
    assert np.allclose(none[0], hours[0]) and full[0].sum() == pytest.approx(2.7, abs=0.01) and none[0].max() < some[0].max() < full[0].max() <= 0.9
    assert (np.argsort(full[0], kind="stable") == np.argsort(hours[0], kind="stable")).all()
    assert full[1].max() <= 0.05 and np.allclose(full[2], 0.6)  # never above the day, and never lowered for anything else


# ---------- temperatures ----------
def bulletin(day="12/30/2026", high=50, low=30):
    head = "        THU 31| FRI 01\n UTC    00  12| 00  12| 00  12| 00  12| 00  12| 00  12| 00  12| 00       \n FHR    24  36| 48  60| 72  84| 96 108|120 132|144 156|168 180|192       \n"
    temps = " TXN" + "|".join(f"   {high:3d} {low:3d}" if k == 0 else f"{high:3d} {low:3d}" for k in range(7)) + f"|{high:3d} -99-99\n"
    return "".join(f" {c}    NBM  NBE GUIDANCE    {day}  0000 UTC\n{head}{temps} TMP    1\n\n" for c in ("086092", *demand.CITIES, "KZZZ"))


def test_the_bulletin_is_read_and_kept_once_a_day(tmp_path):
    asked = []

    def get(req, *a):
        asked.append(req.full_url)
        return bulletin().encode()
    assert demand.archive(NOW, tmp_path, get) and not demand.archive(NOW, tmp_path, get)
    assert len(asked) == 1 and "blend.20261230/00/text" in asked[0]
    assert json.loads((tmp_path / "2026.json").read_text()) == {"2026-12-30": {"high": [50.0] * 7, "next_low": [30.0] * 7}}


@pytest.mark.parametrize("text", [bulletin(day="12/29/2026"), bulletin(high=199), "", bulletin().replace("KLIT", "KXXX")])
def test_a_bulletin_that_is_wrong_is_not_kept(tmp_path, text):
    with pytest.raises((ValueError, KeyError)):
        demand.archive(NOW, tmp_path, lambda *a: text.encode())
    assert not list(tmp_path.glob("*.json"))


def test_a_missing_day_uses_the_forecast_before_it_then_the_normal(tmp_path):
    (tmp_path / "measured.json").write_text(json.dumps({"from": "2019-01-01", "high": [70.0] * 730, "low": [40.0] * 730}))
    (tmp_path / "2026.json").write_text(json.dumps({"2026-07-01": {"high": [91, 92, 93, 94, 95, 96, 97], "next_low": [72, 73, 74, 75, 76, 77, 78]}}))
    high, low = demand.temperatures(pd.date_range("2026-07-01", "2026-07-05", tz=TZ), tmp_path)
    assert list(high[0]) == [91, 92, 93, 94, 95, 96, 97] and list(low[0]) == [40, 72, 73, 74, 75, 76, 77]  # this morning's low isn't in it
    assert list(high[1]) == [92, 93, 94, 95, 96, 97, 70] and list(low[1]) == [72, 73, 74, 75, 76, 77, 78]
    assert list(high[4]) == [70] * 7


# ---------- the posted schedule ----------
def posted(mw, checked=NOW):
    return {"versions": [{"fetched_at": "2026-12-29T22:00:00+00:00", "projects": {"NFD": mw}}], "checked_at": checked.isoformat()}


AFTERNOON = [0] * 15 + [82] * 4 + [0] * 5


def test_a_posted_day_comes_from_the_schedule_and_the_others_do_not():
    days = [model.day_entry(d, i + 1, 0.98, 500, [0.9] * 24, [1] * 24) for i, d in enumerate(("2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"))]
    got = plan.apply(days, {"2026-12-30": posted(AFTERNOON), "2026-12-31": posted([0] * 24), "2027-01-01": posted([0] * 24, NOW - pd.Timedelta(hours=25))}, DAM, None, NOW)
    assert [d["basis"] for d in got] == ["schedule", "schedule", "model", "model"]
    assert got[0]["likely_units"] == [m // 41 for m in AFTERNOON] and got[0]["expected_mwh"] == 328 and got[0]["p_generate"] > 0.9
    assert got[1]["p_generate"] < 0.1 and got[1]["gen_hours"] == 0 and max(got[1]["hourly_p"]) <= got[1]["p_generate"]
    assert got[2] == {**days[2], "basis": "model"}


def test_chances_follow_what_the_dam_did_after_earlier_schedules(tmp_path):
    t = pd.date_range("2026-06-01", periods=24 * 100, freq="h", tz=TZ)
    H = pd.Series(np.where((t.hour >= 15) & (t.hour < 19) & (t.dayofyear % 2 == 0), 80.0, 0.0), index=t)  # follows its schedule every other day
    for d in t[::24]:
        late = {"fetched_at": (d + pd.Timedelta(hours=30)).isoformat(), "projects": {"NFD": [0] * 24}}  # put up afterwards: must not count
        (tmp_path / f"{d.date()}.json").write_text(json.dumps({"date": str(d.date()), "versions": [{"fetched_at": (d - pd.Timedelta(hours=8)).isoformat(), "projects": {"NFD": AFTERNOON}}, late]}))
    (tmp_path / "2026-10-01.json").write_text("{damaged")
    got = plan.learn(tmp_path, "NFD", H)
    assert got["day"] == {"on": [50, 100], "off": [0, 0]} and got["hour"]["on"] == [200, 400]
    assert 0.5 < plan.chance(got, "day", "on") < 0.6 and plan.chance(got, "day", "off") == plan.START["day"]["off"]


# ---------- its own record ----------
def test_the_first_forecast_of_a_day_is_kept_and_scored_when_it_is_over(tmp_path):
    H = pd.Series(0.0, index=pd.date_range("2026-12-25", "2027-01-02", freq="h", tz=TZ, inclusive="left"))
    H[H.index.hour == 17] = 80.0
    H["2026-12-31"] = 0.0

    def day(d, p, basis="model"):
        return {**model.day_entry(d, 1, p, 80, [p] * 24, [int(p > .5)] * 24), "basis": basis}
    first, dates = [day("2026-12-30", 0.9, "schedule"), day("2026-12-31", 0.9)], ("2026-12-30", "2026-12-31")
    scorecard.keep(tmp_path, "norfork", NOW, first, [day(d, 0.2) for d in dates], H[:"2026-12-30 08:00"])
    scorecard.keep(tmp_path, "norfork", NOW + pd.Timedelta(hours=1), [day(d, 0.1) for d in dates], [day(d, 0.1) for d in dates], H[:"2026-12-30 09:00"])
    assert scorecard.summary(tmp_path, "norfork") is None  # nothing is over yet
    scorecard.keep(tmp_path, "norfork", pd.Timestamp("2027-01-01T18:00Z"), [], [], H)
    kept = json.loads((tmp_path / "norfork-2026-12.json").read_text())["2026-12-30"]
    assert [(d["p"], d["ran_mwh"], d["ran_hours"]) for d in kept["days"]] == [(0.9, 80, 1), (0.9, 0, 0)] and kept["yesterday_mwh"] == 80
    got = scorecard.summary(tmp_path, "norfork")
    assert (got["since"], got["calls"], got["right"], got["model_right"], got["yesterday_right"]) == ("2026-12-30", 2, 1, 1, 1)
    assert got["by_lead"]["2"]["right"] == 0 and got["by_month"]["2026-12"]["calls"] == 2


def test_a_day_with_a_missing_reading_is_not_scored(tmp_path):
    H = pd.Series(0.0, index=pd.date_range("2026-12-29", "2026-12-31", freq="h", tz=TZ, inclusive="left")).drop(pd.Timestamp("2026-12-30T10:00", tz=TZ))
    assert scorecard._done(H, "2026-12-29") == (0.0, 0) and scorecard._done(H, "2026-12-30") is None
