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
    assert "asked AGFC" in snag["rules"][0]  # the advice comes before the conflicting rules, not under them


@pytest.mark.parametrize("f", FILES, ids=lambda f: f.stem)
def test_banner_separates_the_full_review_from_the_later_code_check(f):
    """The apps show "Verified <updated> against the <verified_against>"."""
    d = json.loads(f.read_text())
    assert ("AGFC Code" in json.dumps(d["sections"])) == ("checked December 22, 2026" in d["verified_against"])


def test_ouachita_has_minimum_lengths():
    text = " ".join(section(load("ouachita"), "Statewide")["rules"])
    assert "Brown Trout, daily limit of 2, 16 inch minimum" in text and "Brook Trout, daily limit of 2, 14 inch" in text


@pytest.mark.parametrize("river,name", [("bull_shoals", "Dam to Norfork Access"), ("norfork", "Norfork Tailwater")])
def test_only_rainbows_may_be_kept_where_the_code_says_so(river, name):
    d = load(river)
    assert any(r.startswith("All other trout species must be immediately released") for r in section(d, name)["rules"])
    assert "all other trout species" in d["summary"]
