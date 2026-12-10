from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import reports  # noqa: E402

F = Path(__file__).parent / "fixtures"


def test_orvis():
    o = reports.parse_orvis((F / "orvis_little_red.html").read_text(), "u")
    assert o["reporter"] == "Rouse Fly Fishing" and o["date"] == "2026-12-03"
    assert o["flies"][0] == {"name": "Rouse's J-Dub Sow Bug", "color": "tan", "size": "14-16"}


def test_agfc_sections():
    page = (F / "agfc_321.html").read_text()
    lr = reports.parse_agfc(page, "u", "greers_ferry")
    assert lr["entries"][0]["reporter"] == "Mike Winkler of Little Red River Fly Fishing Trips"
    assert lr["entries"][0]["flies_and_lures"] == ["midge", "san juan worm", "egg pattern"]
    assert "14 inches" in lr["regulation_note"]
    assert reports.parse_agfc(page, "u", "norfork")["entries"] == []          # nothing bleeds in from Beaver Lake
    assert reports.parse_agfc(page, "u", "beaver")["entries"][0]["reporter"] == "Guide Austin Kennedy"


def test_mentions_prefers_longest():
    assert reports.mentions("Zebra midges and eggs, plus an egg pattern") == ["zebra midge", "egg pattern"]


def test_flys_and_guides():
    posts = reports.parse_flys_and_guides((F / "flysandguides_reports.html").read_text())
    assert posts and all(p["url"].startswith("https://flysandguides.com/") for p in posts)
