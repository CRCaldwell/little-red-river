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


def test_see_it_links_exact_products_only():
    shops = [{"id": "ff", "name": "Fin & Feather", "local": ["greers_ferry"],
              "products": [{"for": ["Woolly Bugger"], "url": "https://ff/p/bugger"}]},
             {"id": "fg", "name": "Flys & Guides", "local": ["norfork"],
              "products": [{"for": ["Woolly Bugger", "Zebra Midge"], "url": "https://fg/p/x"}]}]
    assert [x["shop"] for x in reports.see_it("Woolly Bugger", "greers_ferry", shops)] == ["Fin & Feather", "Flys & Guides"]
    assert reports.see_it("Sowbug", "greers_ferry", shops) == []                       # no exact product, no link
    assert reports.see_it("Rouse's J-Dub Sow Bug", "x", shops, "https://orvis/p") == [{"shop": "Orvis", "url": "https://orvis/p"}]
    assert reports.fly_query("Ruby or Root Beer Midge") == "ruby midge"


def test_report_flies_link_only_to_the_reporters_own_store():
    shops = [{"id": "flys_and_guides", "name": "Flys & Guides", "local": [],
              "products": [{"for": ["Zebra Midge"], "url": "https://fg/p/zebra"}]}]
    assert reports.see_it("Zebra Midge", "x", shops, allowed=reports.own_store("general"))           # our own list
    assert reports.see_it("Zebra Midge", "x", shops, allowed=reports.own_store("fg_dec"))            # F&G's own report
    assert reports.see_it("Zebra Midge", "x", shops, allowed=reports.own_store("orvis")) == []       # Rouse/Orvis report
    assert reports.see_it("Zebra Midge", "x", shops, allowed=reports.own_store("AGFC weekly fishing report")) == []
    assert reports.see_it("Zebra Midge", "x", shops, "https://orvis/z", reports.own_store("Orvis fishing report")) == \
        [{"shop": "Orvis", "url": "https://orvis/z"}]


def test_hot_fly_never_a_bare_word():
    """A dock saying "worms have been hot" must not make "Worm" the hot fly on a trophy river."""
    from datetime import date
    agfc = {"source": "AGFC weekly fishing report", "url": "u", "entries": [
        {"reporter": "Dock", "date": "2026-12-17", "flies_and_lures": ["worm", "powerbait"], "working": ["worm"]}]}
    orvis = {"source": "Orvis fishing report", "url": "o", "date": "2026-12-10", "reporter": "Shop",
             "flies": [{"name": "Zebra Midge", "size": "18-22"}, {"name": "Worm", "size": "12"}]}
    h = reports.hot_fly(reports.report_signals({"items": [agfc, orvis]}, "bull_shoals", date(2026, 12, 18)))
    assert h["name"] == "Zebra Midge" and h["size"] == "18-22" and "Worm" not in h["also"]
    assert reports.hot_fly(reports.report_signals({"items": [agfc]}, "bull_shoals", date(2026, 12, 18))) is None


def test_hot_fly_keeps_pattern_and_size():
    from datetime import date
    body = "San Juan worms in size 12-14 have been hot below the dam."
    e = {"reporter": "Guide", "date": "2026-12-17", "flies_and_lures": reports.mentions(body),
         "working": reports.working(body), "sizes": reports.sizes(body)}
    h = reports.hot_fly(reports.report_signals({"items": [{"source": "AGFC weekly fishing report", "url": "u", "entries": [e]}]},
                                               "bull_shoals", date(2026, 12, 18)))
    assert (h["name"], h["size"], h["label"]) == ("San Juan Worm", "12-14", "Hot fly")


def test_rouse_newest_little_red_post():
    r = reports.parse_rouse((F / "rouse_fishing_report.html").read_text(), "greers_ferry")
    assert r["date"] == "2026-12-17" and r["author"] == "Kati Rouse"
    assert r["url"].endswith("/2026/12/17/little-red-river-fishing-report-mid-december-midges")
    assert r["title"] == "Little Red River Fishing Report: Mid December Midges!"
    assert r["conditions"] == [
        {"label": "Conditions", "value": "Good"}, {"label": "Flow", "value": "Low"},
        {"label": "Visibility", "value": "60 inches"}, {"label": "Water", "value": "Clear"},
        {"label": "Water temp", "value": "55 degrees F"}, {"label": "Hatches", "value": "Midges! Midges! Midges!"}]
    # his tip, outlook and technique prose are not copied
    assert "spooky" not in str(r) and "Fingers crossed" not in str(r)
    assert r["entries"][0]["working"] == ["midge"]
    assert reports.parse_rouse((F / "rouse_fishing_report.html").read_text(), "norfork") is None


def test_rouse_fly_links_only_to_his_orvis_list():
    report = {"items": [
        {"source": reports.ROUSE_SOURCE, "url": "r", "date": "2026-12-17",
         "entries": [{"reporter": "Rouse Fly Fishing", "date": "2026-12-17",
                      "flies_and_lures": ["zebra midge", "scud"], "working": ["zebra midge"]}]},
        {"source": "Orvis fishing report", "url": "o", "date": "2026-12-12", "ranked": True,
         "flies": [{"name": "TH Zebra Midge", "orvis_url": "https://orvis/zebra"}]}]}
    from datetime import date
    sig = reports.report_signals(report, "greers_ferry", date(2026, 12, 18))
    zebra = [s for s in sig if s["source"] == reports.ROUSE_SOURCE and s["key"] == "zebra midge"][0]
    assert zebra["basis"] == "working" and zebra["orvis_url"] == "https://orvis/zebra"
    h = reports.hot_fly(sig)
    assert h["source"] == reports.ROUSE_SOURCE and h["name"] == "Zebra Midge"
    assert reports.see_it(h["name"], "greers_ferry", [], h.get("orvis_url"), reports.own_store(h["source"])) == \
        [{"shop": "Orvis", "url": "https://orvis/zebra"}]


def test_rouse_relative_links_as_served():
    page = (F / "rouse_fishing_report.html").read_text().replace('href="https://www.rouseflyfishing.com/', 'href="/')
    r = reports.parse_rouse(page, "greers_ferry")
    assert r["url"] == "https://www.rouseflyfishing.com/fishing-report/2026/12/17/little-red-river-fishing-report-mid-december-midges"
    assert r["author"] == "Kati Rouse" and len(r["conditions"]) == 6


def test_rouse_title_without_a_river_is_the_little_red_unless_the_post_names_another():
    def post(title, text):  # as posted 12/30/2026
        return (f'<article><h1><a href="/fishing-report/2026/12/30/wkhdwo">{title}</a></h1><time>December 30, 2026</time>'
                f'<div class="body"><p>Fishing Conditions: Good</p><p>{text}</p><p>Trip Info & Rates</p><p>White River trips</p></div></article>')
    old = (F / "rouse_fishing_report.html").read_text()
    title = "Late December Fishing Report: Rainbows & Browns Before the Streamer Bite Takes Off"
    page = post(title, "Midges have still been working great.") + old
    r = reports.parse_rouse(page, "greers_ferry")
    assert (r["title"], r["date"]) == (title, "2026-12-30") and r["entries"][0]["working"] == ["midge"]
    assert not reports.parse_rouse(post(title, "Midges."), "bull_shoals") and not reports.parse_rouse(post(title, "Midges."), "norfork")
    for other in (post(title, "We fished below Bull Shoals."), post("White River Fishing Report", "Midges."), post("Spring break dates", "Midges.")):
        assert reports.parse_rouse(other, "greers_ferry") is None


def test_recent_report_newest_first_and_60_day_cutoff():
    from datetime import date
    rep = {"checked_at": "x", "items": [
        {"source": "Orvis fishing report", "date": "2024-11-21", "flies": []},
        {"source": "AGFC weekly fishing report", "entries": [
            {"reporter": "Old Dock", "date": "2026-09-01"}, {"reporter": "A", "date": "2026-12-11"},
            {"reporter": "B", "date": "2026-12-18"}]},
        {"source": "Flys & Guides quick reports", "posts": [
            {"title": "Oct", "url": "o", "date": "2026-10-30"}, {"title": "Undated", "url": "u"},
            {"title": "Dec", "url": "d", "date": "2026-12-19"}], "post": {"date": "2026-12-19"}},
        {"source": "Rouse Fly Fishing report", "date": "2026-12-17", "entries": [{"date": "2026-12-17"}]},
    ]}
    r = reports.recent_report(rep, date(2026, 12, 20))
    assert [i["source"] for i in r["items"]] == ["Flys & Guides quick reports", "AGFC weekly fishing report",
                                                 "Rouse Fly Fishing report"]          # 2024 Orvis gone, newest first
    assert [e["reporter"] for e in r["items"][1]["entries"]] == ["B", "A"]           # September entry dropped
    assert [p["title"] for p in r["items"][0]["posts"]] == ["Dec", "Oct"]
    assert r["max_age_days"] == 60 and rep["items"][0]["source"] == "Orvis fishing report"  # input untouched
    assert reports.recent_report(rep, date(2027, 6, 1))["items"] == []               # nothing recent: empty list
    assert reports.recent_report(None, date(2026, 12, 20)) is None


def test_saved_pages_hold_no_scripts_or_keys():
    """Other sites' pages carry their own trackers and keys, which don't belong in a public repository."""
    import re
    for f in F.glob("*.html"):
        assert not re.search(r"(?i:<script|<iframe)|AIza[\w-]{20}", f.read_text()), f.name
