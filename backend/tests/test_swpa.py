from pathlib import Path

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import swpa  # noqa: E402


def test_parse_thursday_fixture():
    page = (Path(__file__).parent / "fixture_thu.htm").read_text(errors="replace")
    s = swpa.parse(page)
    assert s["date"] == "2026-12-10"
    assert s["weekday"] == "THURSDAY"
    assert len(s["projects"]) == 18
    gfd = s["projects"]["GFD"]
    assert len(gfd) == 24 and sum(gfd) == 0 and s["totals"]["GFD"] == 0
    nfd = s["projects"]["NFD"]
    assert nfd[6] == 40 and s["totals"]["NFD"] == sum(nfd) == 200
    assert s["totals"]["BSD"] == sum(s["projects"]["BSD"]) == 217
