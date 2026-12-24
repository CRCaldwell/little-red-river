"""Every published file says how many parts it has, so the apps can refuse one that lost something."""
import json
import sys
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).parents[1]))
import collect  # noqa: E402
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


def test_a_damaged_kept_file_is_only_left_out(tmp_path, monkeypatch):
    """One typo in a file kept by hand must not stop every river's readings from being published."""
    monkeypatch.setattr(collect, "ROOT", tmp_path)
    monkeypatch.setattr(collect, "REPORTS", tmp_path / "data" / "reports")
    now = pd.Timestamp("2026-12-22T23:00:00Z")
    for kind in ("regulations", "flies", "reports"):
        (tmp_path / "data" / kind).mkdir(parents=True)
        for bad in ('{"a": [', "[]", ""):
            (tmp_path / "data" / kind / "norfork.json").write_text(bad)
            assert collect.kept(tmp_path / "data" / kind / "norfork.json") is None
    assert collect.curated("regulations", "norfork") is None
    assert collect.fly_report("norfork", now) is None
    monkeypatch.setattr(collect, "get", lambda *a, **k: (_ for _ in ()).throw(OSError("offline")))
    collect.river_report("norfork", now, {})  # looked for again instead of stopping the run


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
