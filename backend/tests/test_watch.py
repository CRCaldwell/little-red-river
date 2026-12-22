"""The regulation watch: a source is fine only if it is exactly what a person reviewed. Everything else is reported,
every run, until someone deals with it."""
import json
import os
import re
import subprocess
import sys
from datetime import date
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
import watch  # noqa: E402

FIXTURES = Path(__file__).parent / "fixtures"
PAGE, OTHER = "https://www.agfc.com/rules/", "https://www.agfc.com/other/"
DRIVE = "https://drive.google.com/file/d/abc123/view"
FILLER = " ".join(["Anglers must follow every rule posted for this water."] * 8)


def html(rule="Daily limit of 2 trout.", news="Old headline", url=PAGE, after=""):
    return f"""<html><head><link rel="canonical" href="{url}"><script>var t={len(news)}</script></head><body>
    <header><nav>Menu</nav></header><main><p>{rule}</p><p>{FILLER}</p>
    <a href="https://drive.google.com/file/d/same/view">Guidebook</a>
    <h2>Recent News</h2><div><a href="https://www.agfc.com/news/x/"><img></a>
    <a href="https://www.agfc.com/news/x/"><h3>{news}</h3></a><p>Dec. {len(news)}, 2026</p></div>{after}</main>
    <footer>f</footer></body></html>""".encode()


def pdf(text="two trout"):
    return f"%PDF-1.7\n{text}\nstartxref\n9\n%%EOF\n".encode()


def approve(url, body):
    fp, lines = watch.fingerprint(url, body)
    return {url: {"reviewed": "2026-12-22", "fp": fp, "text": lines}}


def run(url, body, approved=None):
    def get(_):
        if isinstance(body, Exception):
            raise body
        return body
    problems, proposed = watch.check([url], approved or {}, get, wait=0)
    return [p["kind"] for p in problems], "\n".join(line for p in problems for line in p["text"]), proposed


def test_same_as_reviewed_is_the_only_clean_result():
    assert run(PAGE, html(), approve(PAGE, html()))[0] == []


def test_changed_limit_is_reported_with_the_old_and_new_words():
    kinds, text, _ = run(PAGE, html("Daily limit of 1 trout."), approve(PAGE, html()))
    assert kinds == ["changed"]
    assert "-Daily limit of 2 trout." in text and "+Daily limit of 1 trout." in text


# F06-A: AGFC's online Code, which only a person can open
def test_code_check_by_hand_comes_due_and_stays_due():
    def due(last, today):
        approved = {u: {"reviewed": last} for u in watch.BY_HAND}
        return len(watch.due_by_hand(approved, date.fromisoformat(today)))
    assert due("2026-12-22", "2027-01-20") == 0
    assert due("2026-12-22", "2027-01-21") == due("2026-12-22", "2027-06-01") == len(watch.BY_HAND) == 3
    assert len(watch.due_by_hand({}, date(2026, 12, 22))) == 3  # never reviewed


# F06-B: invalid, cut-off and unrelated downloads
DENIED = ("<html><body><h1>Access Denied</h1><p>" + "You do not have permission to view this page. " * 10 + "</p></body></html>").encode()


@pytest.mark.parametrize("url,good,bad", [
    (PAGE, html(), DENIED),
    (PAGE, html(), html(url=OTHER)),
    (PAGE, html(), html()[:-30]),
    (PAGE, html(), b""),
    (DRIVE, pdf(), b"%PDF-"),
    (DRIVE, pdf(), pdf()[:-20]),
    (DRIVE, pdf(), html()),
    (PAGE, html(), OSError("timed out")),
], ids=["denied", "other page", "cut-off page", "empty", "5-byte pdf", "cut-off pdf", "page for pdf", "network"])
def test_bad_download_is_reported_and_never_offered_for_approval(url, good, bad):
    approved = approve(url, good)
    kinds, text, proposed = run(url, bad, approved)
    assert kinds == ["unreadable"] and "Could not be checked" in text
    assert proposed == approved
    assert run(url, bad)[2] == {}  # nor on a first check


# F06-C: the first baseline
def test_first_check_of_a_source_asks_for_review():
    kinds, _, proposed = run(PAGE, html())
    assert kinds == ["unreviewed"]
    assert not re.match(r"\d{4}-", proposed[PAGE]["reviewed"])  # a person has to put the date in


def test_every_approved_version_has_a_real_review_date():
    for u, a in json.loads((ROOT / "data" / "watch-approved.json").read_text()).items():
        assert re.fullmatch(r"\d{4}-\d\d-\d\d", a["reviewed"]), u


# F06-D: wording after a news heading
def test_rule_after_a_news_heading_is_reported():
    a, b = html(after="<p>Limit 2 below the dam.</p>"), html(after="<p>Limit 1 below the dam.</p>")
    assert run(PAGE, b, approve(PAGE, a))[0] == ["changed"]


def test_rule_linked_to_a_news_story_is_reported():
    a, b = (html(f'<a href="https://www.agfc.com/news/new-limit/">Limit {n}</a>') for n in (2, 1))
    assert run(PAGE, b, approve(PAGE, a))[0] == ["changed"]


def test_rotating_news_is_not_a_change():
    assert run(PAGE, html(news="A new headline"), approve(PAGE, html()))[0] == []


def test_real_agfc_page_keeps_the_rules_and_drops_news_cards():
    text = "\n".join(watch.page_lines((FIXTURES / "agfc_321.html").read_text()))
    assert "14 inches" in text and "Recent News" in text
    assert "Clark and Perry counties see first cases of CWD" not in text and "\nDec. 9, 2026\n" not in text


# F06-E: an alert can't be lost
def test_change_is_reported_again_until_it_is_approved():
    approved = approve(PAGE, html())
    first = run(PAGE, html("Daily limit of 1 trout."), approved)
    assert first == run(PAGE, html("Daily limit of 1 trout."), approved)


@pytest.fixture
def issue(tmp_path):
    """Run the issue script against a stand-in for GitHub that remembers one issue and can be told to fail."""
    (tmp_path / "gh").write_text("""#!/usr/bin/env python3
import json, os, sys
db, a = "db.json", sys.argv[2:]
s = json.load(open(db)) if os.path.exists(db) else {"open": False, "body": "", "mail": 0}
if os.environ.get("FAIL"): sys.exit("HTTP 502")
body = open("report.md").read() if "body=@report.md" in a else None
if "PATCH" in a:
    if "state=closed" in a: s["open"] = False
    else: s["body"] = body
elif body is not None:
    s["mail"] += 1
    if not any(x.endswith("/comments") for x in a): s.update(open=True, body=body)
elif "?state=open" in a[0]: print("7" if s["open"] else "")
else: print(s["body"])
json.dump(s, open(db, "w"))
""")
    (tmp_path / "gh").chmod(0o755)

    def go(problems, key, fail=""):
        (tmp_path / "report.count").write_text(str(problems))
        (tmp_path / "report.key").write_text(key)
        (tmp_path / "report.md").write_text(f"text\n<!-- problems {key} -->\n")
        env = {**os.environ, "PATH": f"{tmp_path}:{os.environ['PATH']}", "REPO": "o/r", "FAIL": fail}
        code = subprocess.run(["bash", str(ROOT / "tools" / "regulation_watch_issue.sh")], cwd=tmp_path, env=env).returncode
        db = tmp_path / "db.json"
        return code, json.loads(db.read_text()) if db.exists() else None
    return go


def test_failed_notification_fails_the_job_and_is_sent_next_time(issue):
    code, state = issue(1, "a", fail="1")
    assert code != 0 and state is None
    code, state = issue(1, "a")
    assert code == 0 and state["open"] and state["mail"] == 1


def test_issue_stays_quiet_until_the_list_changes_and_closes_when_clear(issue):
    issue(1, "a")
    assert issue(1, "a")[1]["mail"] == 1
    assert issue(2, "b")[1]["mail"] == 2
    assert issue(2, "b")[1]["mail"] == 2
    assert issue(0, "c")[1]["open"] is False


# F06-F: the watch can't hold up dam data
def test_publishing_dam_data_does_not_involve_the_watch():
    for f in ("backend/collect.py", ".github/workflows/collect.yml"):
        assert not re.search(r"import watch|watch\.(py|check|json)|regulation.watch", (ROOT / f).read_text()), f
    w = (ROOT / ".github/workflows/regulation-watch.yml").read_text()
    assert "group: regulation-watch" in w and "timeout-minutes: 15" in w and "HEAD:main" not in w
