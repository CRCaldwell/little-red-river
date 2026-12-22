"""The regulation watch must notice changed wording, and must not treat a failed download as a clean check."""
import json
from pathlib import Path
import sys

import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import watch  # noqa: E402

T0 = pd.Timestamp("2026-12-22T12:00Z")
PAGE, OTHER = "https://www.agfc.com/rules/", "https://www.agfc.com/other/"
DRIVE = "https://drive.google.com/file/d/abc123/view"
FILLER = " ".join(["Anglers must follow every rule posted for this water."] * 8)


def html(rule="Daily limit of 2 trout.", news="Old headline"):
    return f"""<html><head><script>var t={hash(news)}</script></head><body><header><nav>Menu</nav></header><main>
    <p>{rule}</p><p>{FILLER}</p><a href="https://drive.google.com/file/d/same/view">Guidebook</a>
    <h2>Recent News</h2><h3>{news}</h3></main><footer>f</footer></body></html>""".encode()


@pytest.fixture
def data(tmp_path):
    (tmp_path / "regulations").mkdir()
    (tmp_path / "research").mkdir()

    def use(*urls):
        (tmp_path / "regulations" / "x.json").write_text(json.dumps({"watch": list(urls)}))
        return tmp_path
    return use


def state(d):
    return json.loads((d / "watch.json").read_text())["urls"]


def test_changed_limit_with_unchanged_links_is_reported(data):
    d = data(PAGE)
    assert watch.check(d, T0, lambda u: html()) == []
    assert not (d / "watch-changed.txt").exists()
    assert watch.check(d, T0 + pd.Timedelta(days=7), lambda u: html("Daily limit of 1 trout.")) == [PAGE]
    issue = (d / "watch-changed.txt").read_text()
    assert "-Daily limit of 2 trout." in issue and "+Daily limit of 1 trout." in issue


def test_rotating_news_is_not_a_change(data):
    d = data(PAGE)
    watch.check(d, T0, lambda u: html())
    assert watch.check(d, T0 + pd.Timedelta(days=7), lambda u: html(news="New headline")) == []


def test_one_failed_source_is_retried_and_does_not_hide_behind_the_others(data):
    d, calls = data(PAGE, OTHER), []

    def get(u, broken=True, rule="Daily limit of 2 trout."):
        calls.append(u)
        if u == OTHER and broken:
            raise OSError("timed out")
        return html(rule)
    watch.check(d, T0, lambda u: get(u, broken=False))
    week = T0 + pd.Timedelta(days=7)
    watch.check(d, week, get)
    assert state(d)[OTHER]["error"] == "timed out" and "error" not in state(d)[PAGE]
    calls.clear()
    # Six hours later only the failed one is due, and the change it was hiding is found.
    assert watch.check(d, week + pd.Timedelta(hours=6), lambda u: get(u, False, "Daily limit of 1 trout.")) == [OTHER]
    assert calls == [OTHER]
    assert "error" not in state(d)[OTHER]


def test_source_that_stays_down_is_reported_once(data):
    d = data(PAGE)
    watch.check(d, T0, lambda u: html())

    def down(u):
        raise OSError("HTTP Error 404")
    reports = [watch.check(d, T0 + pd.Timedelta(days=n), down) for n in range(7, 22)]
    assert [r for r in reports if r] == [[PAGE]]
    assert "Could not be checked" in (d / "watch-changed.txt").read_text()


def test_replaced_pdf_under_the_same_drive_link_is_reported(data):
    d, asked = data(DRIVE), []

    def get(body):
        return lambda u: asked.append(u) or body
    watch.check(d, T0, get(b"%PDF-1.7 two trout"))
    assert watch.check(d, T0 + pd.Timedelta(days=7), get(b"%PDF-1.7 one trout")) == [DRIVE]
    assert set(asked) == {"https://drive.google.com/uc?export=download&id=abc123"}


@pytest.mark.parametrize("url,body", [(DRIVE, html()), (PAGE, b"<html><body><main>Loading</main></body></html>")])
def test_wrong_document_is_a_failure_not_a_clean_check(data, url, body):
    d = data(url)
    watch.check(d, T0, lambda u: body)
    assert "checked_at" not in state(d)[url] and state(d)[url]["error"]


def test_old_style_state_is_rebaselined_without_a_false_alarm(data):
    d = data(PAGE)
    (d / "watch.json").write_text(json.dumps({"checked_at": T0.isoformat(), "urls": {PAGE: {"fp": "links-only"}}}))
    assert watch.check(d, T0, lambda u: html()) == []
    assert state(d)[PAGE]["checked_at"]


def test_real_agfc_page_keeps_the_rules_and_drops_menus_and_news():
    page = (Path(__file__).parent / "fixtures" / "agfc_321.html").read_text()
    text = "\n".join(watch.page_lines(page))
    assert "14 inches" in text
    assert "Pick Up Christmas Gifts" not in text and "Getting Started With the Outdoors" not in text
