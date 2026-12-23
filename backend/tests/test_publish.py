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
        assert m["counts"] == {"areas": len(m["areas"]), "closures": len(m["closures"])}


@pytest.mark.parametrize("change", [{"closures": None}, {"areas": []}, {"id": "beaver"}, {"riverLine": []}, {"points": []}])
def test_a_map_that_lost_a_part_is_not_published(change):
    good = json.loads((ROOT / "data" / "rivermaps" / "bull_shoals.json").read_text())
    with pytest.raises(ValueError):
        collect.river_map({**good, **change}, "bull_shoals", DAMS)
