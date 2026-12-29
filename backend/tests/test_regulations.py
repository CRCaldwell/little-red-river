"""Checks on the hand-written regulation files that every app shows as AGFC's wording."""
import json
import re
from pathlib import Path

import pytest

REGS = Path(__file__).resolve().parents[2] / "data" / "regulations"
FILES = sorted(REGS.glob("*.json"))


def load(river):
    return json.loads((REGS / f"{river}.json").read_text())


def section(d, start):
    return next(s for s in d["sections"] if s["name"].startswith(start))


@pytest.mark.parametrize("f", FILES, ids=lambda f: f.stem)
def test_no_rule_is_a_fragment_or_a_repeat(f):
    """'From Nov.' / '1 to Jan.' / '31, the area is closed' once showed as three separate bullets."""
    for s in json.loads(f.read_text())["sections"]:
        assert len(set(s["rules"])) == len(s["rules"])  # the iPhone app needs each rule in a card to be unique
        for r in s["rules"]:
            assert not re.search(r"\b(Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sept?|Oct|Nov|Dec)\.$", r), r
            assert not re.match(r"\d", r), r


@pytest.mark.parametrize("river", ["greers_ferry", "bull_shoals", "norfork", "beaver"])
def test_dam_zone_covers_boating_and_wading(river):
    d = load(river)
    assert any(r.startswith("No fishing, boating, or wading within 100 yards") for s in d["sections"] for r in s["rules"])
    assert "no fishing, boating or wading" in d["summary"]


def test_bull_shoals_winter_closure_covers_wading_and_comes_first():
    s = load("bull_shoals")["sections"][0]
    assert "closed to fishing or wading November 1 - January 31" in s["rules"][0]


def test_unsettled_rules_say_so():
    assert "October 1 – December 31" in section(load("greers_ferry"), "Cow Shoals")["notes"]
    snag = section(load("beaver"), "Snagging")
    assert "conflict" in snag["name"] and "26.17" in " ".join(snag["rules"])
    sections = load("beaver")["sections"]
    before = sections[sections.index(snag) - 1]
    assert before["name"].startswith(ADVICE) and "asked AGFC" in before["rules"][0]  # the advice comes before the conflicting rules, not under them


ADVICE = "Our advice, not an AGFC rule"


@pytest.mark.parametrize("f", FILES, ids=lambda f: f.stem)
def test_our_advice_is_never_among_the_quoted_rules(f):
    for s in json.loads(f.read_text())["sections"]:
        assert s["name"].startswith(ADVICE) or not re.search(r"our advice|not AGFC's wording", " ".join(s["rules"]), re.I), s["name"]


def test_the_advice_on_smallmouth_stands_beside_the_rule():
    names = [s["name"] for s in load("beaver")["sections"]]
    assert names[names.index("Bass and crappie") - 1] == f"{ADVICE}: smallmouth below the dam"


@pytest.mark.parametrize("f", FILES, ids=lambda f: f.stem)
def test_banner_separates_the_full_review_from_the_later_code_check(f):
    """The apps show "Verified <updated> against the <verified_against>"."""
    d = json.loads(f.read_text())
    assert ("AGFC Code" in json.dumps(d["sections"])) == ("checked December 23, 2026" in d["verified_against"])


def test_ouachita_has_minimum_lengths():
    text = " ".join(section(load("ouachita"), "Statewide")["rules"])
    assert "Brown Trout, daily limit of 2, 16 inch minimum" in text and "Brook Trout, daily limit of 2, 14 inch" in text


# Each of these was left out of the app until the December 23, 2026 check, which started from AGFC's text.
@pytest.mark.parametrize("river, name, words", [
    ("bull_shoals", "Big Spring", "All fish caught must be released"),
    ("greers_ferry", "Collins Creek", "anglers with a fishing license and a trout permit who are accompanying a youth"),
    ("greers_ferry", "Smallmouth", "2 fish, 12-inch minimum"),
    ("norfork", "Smallmouth", "2 fish, 12-inch minimum"),
    ("beaver", "Paddlefish", "All other sportfish snagged must be immediately released"),
    ("beaver", "Bass and crappie", "Smallmouth or largemouth bass must be 15 inches"),
    ("ouachita", "Within 100 yards below Blakely", "No vessel may enter within 100 yards"),
    ("ouachita", "Downstream from Remmel", "Hogging and noodling are not allowed"),
    ("greers_ferry", "JFK", "All hooking points must be barbless"),
    ("greers_ferry", "Mossy", "All hooking points must be barbless"),
    ("beaver", "Snagging", "34-inch (Eye to Fork Length) minimum"),
    ("beaver", "Our advice, not an AGFC rule: smallmouth", "keep no more than 2 smallmouth, each 15 inches"),
    ("ouachita", "Smallmouth bass below Blakely", "Lake Catherine – Smallmouth Bass must be immediately returned"),
    ("spring_river", "Bait and snagging", "tributaries are closed to crayfish fishing"),
    ("ouachita", "Eating your catch", "should not be eaten because of mercury"),
    ("spring_river", "Handling trout", "baitfish may not be taken within 100 yards below a dam"),
])
def test_rule_is_not_left_out(river, name, words):
    assert words in " ".join(section(load(river), name)["rules"])


@pytest.mark.parametrize("f", FILES, ids=lambda f: f.stem)
def test_every_water_has_the_statewide_trout_handling_rules(f):
    text = " ".join(section(json.loads(f.read_text()), "Handling trout")["rules"])
    assert "Cull any species of trout" in text and "filleted" in text and "San Juan Shuffle" in text


def test_summary_gives_the_white_river_minimum_lengths():
    assert "24 inches or longer to keep, a brook 14" in load("bull_shoals")["summary"]


def test_unsettled_minimums_and_dates_say_so():
    assert "release cutthroats under 16 inches and brooks under 14" in section(load("spring_river"), "Spring River trout")["notes"]
    assert "names only brown trout" in section(load("bull_shoals"), "Seasonal Brown")["notes"]


@pytest.mark.parametrize("river,name", [("bull_shoals", "Dam to Norfork Access"), ("norfork", "Norfork Tailwater")])
def test_only_rainbows_may_be_kept_where_the_code_says_so(river, name):
    d = load(river)
    assert any(r.startswith("All other trout species must be immediately released") for r in section(d, name)["rules"])
    assert "all other trout species" in d["summary"]


@pytest.mark.parametrize("f", FILES, ids=lambda f: f.stem)
def test_every_water_has_the_bait_and_snagging_rules(f):
    text = " ".join(section(json.loads(f.read_text()), "Bait and snagging")["rules"])
    assert "Use game fish and their parts" in text and "Use any live baitfish" in text and "unlawful to snag game fish" in text


@pytest.mark.parametrize("river", ["greers_ferry", "bull_shoals", "norfork"])
def test_summary_names_the_catch_and_release_areas_and_their_hooks(river):
    """Many anglers read only the summary, and its daily limit is wrong inside these areas."""
    s = load(river)["summary"]
    assert "Release every trout in" in s and "barbless hooks, and no bait" in s and "only from sunrise to sunset" in s


@pytest.mark.parametrize("river", ["greers_ferry", "bull_shoals", "beaver", "spring_river"])
def test_summary_gives_the_night_rule(river):
    assert "At night (30 minutes after sunset to 30 minutes before sunrise)" in load(river)["summary"]
