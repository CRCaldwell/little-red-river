"""Every published file says how many parts it has, so the apps can refuse one that lost something."""
import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).parents[1]))
import seal  # noqa: E402


def test_counts_every_part_at_every_depth():
    doc = {"a": [1, [2, None]], "b": {"c": {}}}  # the same example as in tests/web/whole.test.mjs
    assert seal.size(doc) == 7
    assert seal.seal(doc) == {**doc, "parts": 7}
    assert seal.seal(seal.seal(doc)) == seal.seal(doc)


def test_fishing_rules_carry_their_own_count():
    rules = {"summary": "Rules", "sections": [{"name": "Closure", "rules": ["Closed"]}]}
    out = seal.seal({"regulations": rules})
    assert out["regulations"]["parts"] == 6
    assert out["parts"] == 7
    assert seal.seal({"regulations": None}) == {"regulations": None, "parts": 1}


def test_a_damaged_file_stops_nothing(tmp_path):
    (tmp_path / "a_history.json").write_text('{"dam": "a", "rows": [')
    (tmp_path / "b_history.json").write_text("[]")
    (tmp_path / "index.json").write_text("{}")
    seal.seal_folder(tmp_path)
    assert json.loads((tmp_path / "index.json").read_text()) == {"parts": 0}
    assert (tmp_path / "a_history.json").read_text() == '{"dam": "a", "rows": ['


OFFLINE = """
import sys, urllib.request
sys.path.insert(0, "backend")
def offline(*a, **k): raise OSError("offline")
urllib.request.urlopen = offline
import pandas as pd, cwms, collect
def series(key, begin, end):
    at = pd.date_range(pd.Timestamp(begin).ceil("h"), pd.Timestamp(end).floor("h"), freq="D" if key in ("inflow", "precip", "fcout") else "h")
    return pd.Series({"elev": 455.2, "tw": 266.0}.get(key, 0.0), index=at, dtype=float)
cwms.live = lambda wanted, within: {k: series(*v[1:]) for k, v in wanted.items()}
collect.main()
"""


@pytest.mark.parametrize("broken", ['{"a": [', "[]", "{}", '{"id": 5, "waters": [{}], "shops": [{}], "seasons": [{}], "versions": [{}], "gauges": [5], "items": 5}'])
def test_damaged_files_never_stop_the_readings(tmp_path, broken):
    """Every kind of file kept by hand or by this project is damaged at once: the four dams' readings are published all the
    same (simulated, no network), and a damaged archive is left as it is."""
    root = Path(__file__).parents[2]
    shutil.copytree(root / "backend", tmp_path / "backend", ignore=shutil.ignore_patterns("tests", "__pycache__", "cache"))
    shutil.copytree(root / "data", tmp_path / "data")
    files = [f for f in (tmp_path / "data").rglob("*.json") if "swpa-archive" not in str(f)]
    files += sorted((tmp_path / "data" / "swpa-archive").glob("*.json"))[-3:]
    for f in files:
        f.write_text(broken)
    run = subprocess.run([sys.executable, "-c", OFFLINE], cwd=tmp_path, capture_output=True, text=True)
    assert run.returncode == 0, run.stderr[-2000:]
    for dam in ("greers_ferry", "bull_shoals", "norfork", "beaver"):
        doc = json.loads((tmp_path / "docs" / "data" / f"{dam}.json").read_text())
        assert doc["current"]["lake_ft"] == 455.2 and doc["parts"] == seal.size({k: v for k, v in doc.items() if k != "parts"})
        assert not (doc["river_report"] or {}).get("items")
    assert not (tmp_path / "docs" / "data" / "index.json").exists()  # the apps keep the whole list they have
    assert files[-1].read_text() == broken


def test_files_that_lost_a_field_are_noticed(tmp_path, monkeypatch, capsys):
    """Readable, but incomplete: left out with a warning, before it can stop a river or make the apps refuse its readings."""
    monkeypatch.syspath_prepend(str(Path(__file__).parents[1]))
    import collect
    day = tmp_path / "2026-12-23.json"
    good = {"date": "2026-12-23", "weekday": "WEDNESDAY", "versions": [{"fetched_at": "2026-12-23T01:41:00+00:00", "projects": {"NFD": [0] * 24}}]}
    day.write_text(json.dumps(good))
    assert collect.archived(day) == good
    version = good["versions"][0]
    for change in ({"weekday": None}, {"versions": {}}, {"date": "2026-12-22"}, *({"versions": [{**version, **v}]} for v in (
            {"projects": {}}, {"projects": {"NFD": 5}}, {"projects": {"NFD": [0] * 23}}, {"projects": {"NFD": [None] * 24}}, {"projects": {"NFD": [-10] * 24}}, {"projects": {"NFD": [1e308] * 24}}, {"fetched_at": "x"}, {"fetched_at": "2026-12-23 01:41:00+00:00"}))):
        day.write_text(json.dumps({**good, **change}))
        assert collect.archived(day) is None, change
    pump = {**good, "versions": [{**version, "projects": {"NFD": [0] * 24, "HST": [-10] * 24}}]}  # a pump-back dam uses power
    day.write_text(json.dumps(pump))
    assert collect.archived(day) == pump
    monkeypatch.setattr(collect, "ROOT", tmp_path)
    (tmp_path / "data" / "regulations").mkdir(parents=True)
    f = tmp_path / "data" / "regulations" / "norfork.json"
    rules = {"summary": "Rules", "sections": [{"name": "Closure", "rules": ["Closed"]}]}
    f.write_text(json.dumps(rules))
    assert collect.curated("regulations", "norfork") == rules
    deep = json.loads("[" * 300 + "]" * 300)
    for change in ({"updated": deep}, {"summary": ""}, {"sections": []}, {"sections": [{"name": "Closure"}]}, {"sections": [{"name": "Closure", "rules": [None]}]},
                   {"summary": "\ud83d"}, {"updated": float("nan")}, {"updated": 12345.5}):
        f.write_text(json.dumps({**rules, **change}).replace("12345.5", "1e999"))
        capsys.readouterr()
        assert collect.curated("regulations", "norfork") is None, change
        assert "warn" in capsys.readouterr().out


def test_every_file_in_the_folder_is_sealed_and_otherwise_unchanged(tmp_path):
    (tmp_path / "maps").mkdir()
    files = {"index.json": {"dams": []}, "maps/norfork.json": {"id": "norfork", "x": [1.5, "Río", None]}, "norfork_backtest.json": {"a": 1}}
    for name, doc in files.items():
        (tmp_path / name).write_text(json.dumps(doc))
    seal.seal_folder(tmp_path)
    got = {n: json.loads((tmp_path / n).read_text()) for n in files}
    assert got.pop("norfork_backtest.json") == {"a": 1}
    assert all(doc.pop("parts") == seal.size(files[n]) for n, doc in got.items())
    assert got == {n: files[n] for n in got}
