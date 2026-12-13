from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import reports  # noqa: E402

F = Path(__file__).parent / "fixtures"


def test_orvis():
    o = reports.parse_orvis((F / "orvis_little_red.html").read_text(), "u")
    assert o["reporter"] == "Rouse Fly Fishing" and o["date"] == "2026-12-03"
    assert {k: o["flies"][0][k] for k in ("name", "color", "size")} == {"name": "Rouse's J-Dub Sow Bug", "color": "tan", "size": "14-16"}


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


def test_working_flies_named_with_praise_only():
    assert reports.working("The hot flies lately have been San Juan Worms and egg patterns. We saw a scud.") == \
        ["san juan worm", "egg pattern"]
    assert reports.working("Midges hatched in the afternoon.") == []


def test_agfc_working():
    lr = reports.parse_agfc((F / "agfc_321.html").read_text(), "u", "greers_ferry")
    assert lr["entries"][0]["working"][:2] == ["san juan worm", "egg pattern"]


def test_flys_and_guides_post_split_by_river():
    p = reports.parse_flys_and_guides_post((F / "flysandguides_post_dec.html").read_text(), "u")
    assert p["date"] == "2026-12-07" and p["reporter"] == "Jeremy Hunt"
    assert "sunday special" in p["rivers"]["bull_shoals"]["working"]
    assert "root beer midge" in p["rivers"]["norfork"]["working"]
    assert "root beer midge" not in p["rivers"]["bull_shoals"]["flies"]


def test_hot_fly_prefers_specific_working_fly_and_expires():
    from datetime import date
    rep = {"items": [{"source": "Flys & Guides quick reports",
                      "post": reports.parse_flys_and_guides_post((F / "flysandguides_post_dec.html").read_text(), "u")}]}
    h = reports.hot_fly(reports.report_signals(rep, "norfork", date(2026, 12, 13)))
    assert h["name"] == "Root Beer Midge" and h["label"] == "Hot fly" and h["reporter"] == "Jeremy Hunt"
    assert reports.hot_fly(reports.report_signals(rep, "norfork", date(2026, 12, 22))) is None   # 15 days old


def test_hot_fly_orvis_top_pick():
    from datetime import date
    o = reports.parse_orvis((F / "orvis_little_red.html").read_text(), "u")
    assert o["flies"][0]["orvis_url"].startswith("https://www.orvis.com/product/")
    h = reports.hot_fly(reports.report_signals({"items": [o]}, "greers_ferry", date(2026, 12, 5)))
    assert h["label"] == "Top pick" and h["name"] == "Rouse's J-Dub Sow Bug"
    assert h["also"][0] == "Tunghead Pheasant Tail Jig"


def test_hot_lure_never_called_a_fly():
    from datetime import date
    b = reports.parse_agfc((F / "agfc_321.html").read_text(), "u", "beaver")
    h = reports.hot_fly(reports.report_signals({"items": [b]}, "beaver", date(2026, 11, 14)))
    assert h["kind"] == "lure" and h["label"] == "What's working"


def test_see_it_links():
    shops = [{"id": "fin_feather", "name": "Fin & Feather", "search": "https://ff/search?q={q}", "local": ["greers_ferry"],
              "covers": ["streamer", "woolly bugger", "leech"]},
             {"id": "flys_and_guides", "name": "Flys & Guides", "search": "https://fg/?s={q}", "local": ["norfork"], "covers": "*"}]
    assert reports.fly_query("Ruby or Root Beer Midge") == "ruby midge"
    assert reports.fly_query("Elk Hair Caddis (dry)") == "elk hair caddis"
    assert reports.fly_query("Marabou jig") is None
    s = reports.see_it("Streamers: Slump Buster, Peanut Envy", "greers_ferry", shops)
    assert [x["shop"] for x in s] == ["Fin & Feather", "Flys & Guides"] and s[0]["url"] == "https://ff/search?q=streamer"
    assert [x["shop"] for x in reports.see_it("Zebra Midge", "greers_ferry", shops)] == ["Flys & Guides"]
    assert reports.see_it("Sowbug", "x", shops, "https://orvis/p")[-1] == {"shop": "Orvis", "url": "https://orvis/p"}
