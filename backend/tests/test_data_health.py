"""S-04: a published feed is not proof that a river has readings. Simulated TEST data, on the R1 directive's clock."""
import json
import os
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import collect  # noqa: E402
import cwms  # noqa: E402
import data_health  # noqa: E402
import feed_health  # noqa: E402

NOW = datetime(2026, 12, 22, 23, 0, tzinfo=timezone.utc)  # 5:00 PM Central
IDS = ["greers_ferry", "bull_shoals", "norfork", "beaver"]
FRESH, STALE = "2026-12-22T15:00:00-06:00", "2026-12-22T11:00:00-06:00"  # hours ending 4 PM and noon


def doc(i, start=FRESH, gen=0.0, release=20.0, rows=None):
    return {"generated_at": "2026-12-22T22:50:00+00:00", "dam": {"id": i},
            "current": {"hour_start": start, "gen_mwh": gen, "release_cfs": release}, "hourly": {"rows": rows or []}}


def run(tmp_path, **bad):
    for i in IDS:
        d = bad.get(i, doc(i))
        if d is not None:
            (tmp_path / f"{i}.json").write_text(d if isinstance(d, str) else json.dumps(d))
    return data_health.check(tmp_path, IDS, NOW)


def failing(res):
    return [i for i, p in res.items() if p]


def test_all_current(tmp_path):
    assert failing(run(tmp_path)) == []


def test_directive_missing_readings_fail_data_health_while_publisher_passes(tmp_path):
    assert feed_health.summary({"generated_at": "2026-12-22T22:50:00+00:00"}, None, NOW)[0]
    res = run(tmp_path, greers_ferry=doc("greers_ferry", None, None, None))
    assert failing(res) == ["greers_ferry"]
    assert res["greers_ferry"] == ["generation reading missing", "total release missing"]


def test_directive_stale_readings_fail_too(tmp_path):
    res = run(tmp_path, greers_ferry=doc("greers_ferry", STALE))
    assert failing(res) == ["greers_ferry"]
    assert res["greers_ferry"][0] == "generation reading delayed (5 h 0 min old)"


@pytest.mark.parametrize("bad", [None, "", '{"dam":', "null", "[]", '{"dam":{"id":"norfork"},"current":{}}'])
def test_unusable_files_fail(tmp_path, bad):
    assert failing(run(tmp_path, greers_ferry=bad)) == ["greers_ferry"]


def test_a_total_that_is_only_an_hour_behind_is_not_a_fault(tmp_path):
    rows = [["2026-12-22T14:00:00-06:00", 0, 20, 0, 20, 455, 266], [FRESH, 0, 20, None, None, 455, 266]]
    assert failing(run(tmp_path, greers_ferry=doc("greers_ferry", release=None, rows=rows))) == []
    old = [["2026-12-22T11:00:00-06:00", 0, 20, 0, 20, 455, 266]]
    assert run(tmp_path, greers_ferry=doc("greers_ferry", release=None, rows=old))["greers_ferry"] == ["total release delayed (5 h 0 min old)"]


def test_limit_is_three_hours_across_the_clock_change():
    # 1:00 AM standard time on Nov 1 (the repeated hour) ends at 2:00 AM CST = 08:00 UTC.
    d = doc("x", "2026-11-01T01:00:00-06:00")
    at = lambda h, m: datetime(2026, 11, 1, h, m, tzinfo=timezone.utc)  # noqa: E731
    assert data_health.problems(d, "x", at(11, 0)) == []
    assert data_health.problems(d, "x", at(11, 1))


def test_release_is_never_the_turbines_alone():
    """S-05: turbine 20; spillway null, 0 and 2,000."""
    r = lambda out, spill: collect._release("h", {"h": out}, {"h": 20.0}, {"h": spill})  # noqa: E731
    assert r(None, None) == (None, None)
    assert r(None, 0.0) == (20, "calculated")
    assert r(None, 2000.0) == (2020, "calculated")
    assert r(479.0, None) == (479.0, "reported")
    assert r(0.0, None) == (0.0, "reported")
    assert collect._release(None, {}, {}, {}) == (None, None)
    # Real Norfork reading, 2026-12-18 6 AM: the posted total was below the turbine flow.
    assert collect._release("h", {"h": 823.0}, {"h": 2903.0}, {"h": 0.0}) == (2903, "calculated")
    assert collect._release("h", {"h": 823.0}, {"h": 2903.0}, {"h": None}) == (None, None)


def test_a_river_with_no_corps_data_still_builds(monkeypatch):
    """One river's readings being down must leave a valid file of nulls, not stop the run for the other rivers."""
    empty = pd.Series(dtype=float, index=pd.DatetimeIndex([], tz="UTC"))
    monkeypatch.setattr(cwms, "series", lambda *a, **k: empty)
    for name in ("nws_rain", "river_report", "fly_report", "archive_usace_forecast"):
        monkeypatch.setattr(collect, name, lambda *a, **k: None)
    monkeypatch.setattr(collect.reports, "recent_report", lambda *a: None)
    dam = json.load(open(collect.ROOT / "backend" / "dams.json"))["dams"][0]
    f = collect.build(dam, {}, pd.Timestamp(NOW))
    assert [f["current"][k] for k in ("hour_start", "gen_mwh", "turbine_cfs", "spill_cfs", "release_cfs", "release_source")] == [None] * 6
    assert f["hourly"]["rows"] == []
    assert data_health.problems(f, dam["id"], NOW)


def test_a_total_its_own_flows_contradict_is_no_total(tmp_path):
    """B2-R03 and B2-R04: spillway water counts too, and the operator check uses the same rule as the apps."""
    r = lambda out, turbine, spill: collect._release("h", {"h": out}, {"h": turbine}, {"h": spill})  # noqa: E731
    assert r(20.0, 20.0, 10000.0) == (10020, "calculated")
    assert r(20.0, None, 10000.0) == (None, None)
    assert r(2613.0, 2903.0, 0.0) == (2613.0, "reported") and r(2612.0, 2903.0, 0.0) == (2903, "calculated")  # the 10% limit
    bad = [["2026-12-22T14:00:00-06:00", 36, 2903, None, 823, 455, 266]]
    d = doc("norfork", release=823.0, rows=bad)
    d["current"].update(turbine_cfs=2903.0, spill_cfs=None)
    assert run(tmp_path, norfork=d)["norfork"] == ["total release missing"]
    bad[0][3] = 0
    assert data_health.problems(doc("norfork", release=None, rows=bad), "norfork", NOW) == []


def test_readings_from_the_future_fail(tmp_path):
    ahead = "2026-12-22T17:00:00-06:00"  # an hour ending 6 PM, at 5 PM
    rows = [[ahead, 0, 20, 0, 20, 455, 266]]
    assert run(tmp_path, beaver=doc("beaver", ahead, rows=rows))["beaver"] == ["generation reading is stamped in the future", "total release missing"]


FAKE_GH = """#!/usr/bin/env python3
import json, os, sys
db = os.environ["DB"]; s = json.load(open(db)); a = sys.argv[2:]; path = next(x for x in a if x.startswith("repos/"))
f = dict(x.split("=", 1) for x in a if "=" in x and not x.startswith("repos/"))
call = ("list" if "state=open" in path else "label" if path.endswith("/labels") else "open" if path.endswith("/issues")
        else "comment" if path.endswith("/comments") else "close" if f.get("state") == "closed" else "edit" if "PATCH" in a else "read")
if call == os.environ.get("FAIL"): sys.exit("HTTP 502")
if call == "list": print("7" if s["open"] else "")
elif call == "open": s.update(open=True, body=f["body"]); s["log"].append("opened")
elif call == "comment": s["log"].append("comment")
elif call == "close": s["open"] = False; s["log"].append("closed")
elif call == "edit": s["body"] = f["body"]
elif call == "read": print(s["body"])
json.dump(s, open(db, "w"))
"""


@pytest.fixture
def alert(tmp_path):
    """Runs the real alert script against a stand-in for GitHub: alert(fail=<GitHub call that fails>, <river>=<hours old>)."""
    (tmp_path / "bin").mkdir()
    gh = tmp_path / "bin" / "gh"
    gh.write_text(FAKE_GH)
    gh.chmod(0o755)
    db = tmp_path / "db.json"
    db.write_text(json.dumps({"open": False, "body": "", "log": []}))
    now = datetime.now(timezone.utc)
    feed = tmp_path / "feed"
    feed.mkdir()

    def run_alert(fail="", **hours):
        for i in IDS:
            (feed / f"{i}.json").write_text(json.dumps(doc(i, (now - timedelta(hours=hours.get(i, 2))).isoformat())))
        p = subprocess.run(["bash", str(collect.ROOT / "backend" / "data_alert.sh"), str(feed)], capture_output=True, text=True,
                           env={**os.environ, "PATH": f"{tmp_path / 'bin'}:{os.environ['PATH']}", "DB": str(db), "REPO": "o/r", "FAIL": fail})
        s = json.loads(db.read_text())
        assert (p.returncode != 0) == bool(fail and fail != "label"), p.stdout + p.stderr
        assert ("::warning::" in p.stdout) == bool(p.returncode)
        return s
    return run_alert


def test_the_operator_alert_opens_once_updates_and_closes(alert):
    assert alert()["log"] == []
    s = alert(greers_ferry=6)
    assert s["log"] == ["opened"] and "Greers Ferry Dam: generation reading delayed" in s["body"] and "Norfork" not in s["body"]
    assert alert(greers_ferry=7)["log"] == ["opened"]  # older, same problem: no second email
    assert alert(greers_ferry=7, norfork=6)["log"] == ["opened", "comment"]
    s = alert()
    assert s["log"] == ["opened", "comment", "closed", "comment"] and not s["open"]


def test_a_failed_github_call_is_reported_and_tried_again(alert):
    """B2-R05: nothing is marked as sent until GitHub accepted it, so the next run repeats what failed."""
    assert alert("list", greers_ferry=6)["log"] == []
    assert alert("open", greers_ferry=6)["log"] == []
    assert alert("label", greers_ferry=6)["log"] == ["opened"]  # the label usually exists already; that is no failure
    two = {"greers_ferry": 7, "norfork": 6}
    assert alert("read", **two)["log"] == ["opened"]
    s = alert("comment", **two)
    assert s["log"] == ["opened"] and "Norfork" not in s["body"]  # not recorded, because the email was not sent
    assert alert(**two)["log"] == ["opened", "comment"]
    assert alert(**two)["log"] == ["opened", "comment"]
    s = alert("close")
    assert s["open"] and s["log"] == ["opened", "comment"]
    assert not alert()["open"]
