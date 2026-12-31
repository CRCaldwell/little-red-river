"""Every published file says when it was published, and a map never goes out without its closed and special-regulation water."""
import json
import sys
from pathlib import Path

import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).parents[1]))
import collect  # noqa: E402

NOW = pd.Timestamp("2026-12-22T22:50:00Z")
ROOT = Path(__file__).parents[2]
DAMS = {"greers_ferry", "bull_shoals", "norfork", "beaver"}


def test_supporting_files_carry_the_publication_time(tmp_path, monkeypatch):
    monkeypatch.setattr(collect, "OUT", tmp_path)
    collect.publish("local", "norfork.json", {"river": "norfork", "generated_at": "old", "tip": "Río"}, NOW)
    assert json.loads((tmp_path / "local" / "norfork.json").read_text()) == {"river": "norfork", "generated_at": "2026-12-22T22:50:00+00:00", "tip": "Río"}


def test_maps_always_have_areas_and_closures():
    for f in (ROOT / "data" / "rivermaps").glob("*.json"):
        m = collect.river_map(json.loads(f.read_text()), f.stem, DAMS)
        assert isinstance(m["areas"], list) and isinstance(m["closures"], list)
        assert (f.stem not in DAMS) or (m["areas"] and m["closures"])


@pytest.mark.parametrize("change", [{"closures": None}, {"areas": []}, {"id": "beaver"}, {"riverLine": []}, {"points": []}])
def test_a_map_that_lost_a_part_is_not_published(change):
    good = json.loads((ROOT / "data" / "rivermaps" / "bull_shoals.json").read_text())
    with pytest.raises(ValueError):
        collect.river_map({**good, **change}, "bull_shoals", DAMS)


def test_metered_hours_line_up_with_the_clock_on_the_days_it_changes():
    def day(date):  # every real hour of the day, with the clock hour it starts at as its reading
        return {t: float(t.hour) for t in pd.date_range(date, pd.Timestamp(date) + pd.Timedelta(days=1), freq="h", tz=collect.TZ, inclusive="left")}
    assert collect.metered(day("2026-12-22"), "2026-12-22") == [float(h) for h in range(24)]
    spring = collect.metered(day("2027-03-14"), "2027-03-14")  # 2 AM never happens
    assert spring == [None if h == 2 else float(h) for h in range(24)]
    fall = day("2027-11-07")  # 1 AM happens twice
    second = [t for t in fall if t.hour == 1][1]
    assert collect.metered({**fall, second: 38.0}, "2027-11-07") == [38.0 if h == 1 else float(h) for h in range(24)]
    assert collect.metered({}, "2026-12-22") == [None] * 24
