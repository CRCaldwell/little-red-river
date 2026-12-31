"""Compare AGFC's official sources with the versions a person has reviewed. Run daily by regulation-watch.yml.

    python backend/watch.py report.md     # check everything; writes report.md, report.count, report.key

The rule is: a source is fine only if it is identical to what data/watch-approved.json says was reviewed.
Anything else (changed, never reviewed, unreadable, or due for a check by hand) goes in the report, every run, until a person deals
with it. This script never writes the approved file, so it can't lose a change by recording it. It writes
a proposed copy next to the report (report.approved.json); approving means a person compares the sources with
data/regulations and data/research, corrects those by hand, and merges the proposed copy.

Nothing here edits a fishing rule, and nothing here runs inside the job that publishes dam data.
"""
from __future__ import annotations

import difflib
import hashlib
import json
import re
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import date, timedelta
from html.parser import HTMLParser
from pathlib import Path
from typing import Callable
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
NOT_YET = "FILL IN THE DATE YOU COMPARED IT"
MIN_WORDS = 40  # fewer than this means the page did not really load

# AGFC's online Code of Regulations sits behind a CAPTCHA, so AGFC wants a person there, not a script. These are
# checked by hand: the report asks for it when the last review is older than BY_HAND_DAYS.
BY_HAND_DAYS = 30
BROWSE = "https://www.agfc.com/resources/code-of-regulations/browse/collections/e097609a-4ef1-459f-98e2-5532730099f6"
BY_HAND = {
    f"{BROWSE}/policies/386747bd-03f4-40fb-a55e-fe8e7725b1e9": "Code N1.03, Specific Trout Water Regulations",
    f"{BROWSE}/policies/595e3777-ff15-46df-af09-7d47bbefa5ad": "Code N1.01, Game Fish Daily Creel and Length Limits",
    f"{BROWSE}/policies/6d998a09-094d-45e7-a390-c88b3a05b6e6": "Code 26.17, Snagging Game Fish Prohibited",
    f"{BROWSE}/sections/18615b36-c5a7-4ad9-8b2a-6f08cb47ce29": "Code chapter 38, Temporary and Emergency Orders",
}
# Official pages behind rules in the app, besides the "watch" list in each regulations and research file.
ALSO = ["https://www.agfc.com/education/alternative-fishing-methods/",
        "https://www.agfc.com/education/statewide-lengths-and-daily-limits/"]

DRIVE = re.compile(r"https://drive\.google\.com/file/d/([\w-]+)")
DOC_LINK = re.compile(r"https://drive\.google\.com/file/d/[\w-]+|\S+\.pdf\b", re.I)
DATE = re.compile(r"^[A-Z][a-z]{2,8}\.? \d{1,2}, \d{4}$")
SKIP = {"script", "style", "noscript", "svg", "nav", "header", "footer", "template"}
HEADINGS = {"h1", "h2", "h3", "h4", "h5", "h6"}
BLOCK = HEADINGS | {"p", "li", "ul", "ol", "div", "section", "article", "main", "br", "tr", "td", "th", "table"}
NEWS = re.compile(r"^(Recent|Related) News\b", re.I)
REFUSED = re.compile(r"access denied|captcha|(verify|confirm) (that )?you are (a )?human|checking your browser"
                     r"|403 forbidden|enable javascript and cookies", re.I)
HEADLINE, NEWS_END = "\0headline\0", "\0end\0"  # line marks, see _Page
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}


def _is_news(href: str) -> bool:
    u = urlparse(href)
    return u.hostname in ("agfc.com", "www.agfc.com") and u.path.startswith("/news/")


class _Page(HTMLParser):
    """Splits a page into lines of wording. A heading linked to a news story is marked HEADLINE, but only inside a
    news section: from a "Recent News" or "Related News" heading until the box holding that heading closes, or a
    heading of the same rank follows. If the heading sits in no box of its own, there is no news section."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.skip, self.canonical, self.ended, self.parts = 0, None, False, []
        self.open: list[str] = []         # tags open at this point
        self.link = False                 # inside a link to a news story
        self.heading: list[str] | None = None  # words of the heading being read
        self.news: tuple[int, str] | None = None  # (how many tags are open in the news box, rank of its heading)

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "link" and a.get("rel") == "canonical":
            self.canonical = a.get("href")
        if tag in SKIP:
            self.skip += 1
        elif not self.skip:
            if tag in BLOCK:
                self.parts.append("\n")
            if tag == "a":
                href = a.get("href") or ""
                self.link = _is_news(href)
                if m := DOC_LINK.match(href):
                    self.parts.append(f" [{m.group(0)}] ")
            elif tag in HEADINGS:
                if self.link and self.news:
                    self.parts.append(HEADLINE)
                elif not self.link:
                    self.heading = []
        if tag not in VOID:
            self.open.append(tag)

    def handle_endtag(self, tag):
        if tag == "html":
            self.ended = True
        if tag in self.open:  # also closes anything left open inside it
            while self.open.pop() != tag:
                pass
            if self.news and len(self.open) < self.news[0]:
                self._end_news()
        if tag in SKIP:
            self.skip = max(0, self.skip - 1)
        elif not self.skip:
            if tag == "a":
                self.link = False
            if tag in HEADINGS and self.heading is not None:
                if NEWS.match(" ".join("".join(self.heading).split())):
                    boxed = self.open and self.open[-1] in ("div", "section", "aside")
                    self.news = (len(self.open), tag) if boxed else None
                elif self.news and tag <= self.news[1]:
                    self._end_news()
                self.heading = None
            if tag in BLOCK:
                self.parts.append("\n")

    def _end_news(self):
        self.news = None
        self.parts.append(f"\n{NEWS_END}\n")

    def handle_data(self, data):
        if not self.skip:
            self.parts.append(data)
            if self.heading is not None:
                self.heading.append(data)


def page_lines(html: str) -> list[str]:
    """The page's own wording, one line per block, without menus, footers or rotating news cards. A news card is
    only a HEADLINE (see _Page) with a date right after it, in the same news section. In doubt, the words stay."""
    p = _Page()
    p.feed(html)
    p.close()
    rows = [row for raw in "".join(p.parts).split("\n") if (row := " ".join(raw.split())) and row != HEADLINE]
    out, i = [], 0
    while i < len(rows):
        if rows[i].startswith(HEADLINE) and i + 1 < len(rows) and DATE.match(rows[i + 1]):
            i += 2
            continue
        if rows[i] != NEWS_END:
            out.append(rows[i].replace(HEADLINE, "").strip())
        i += 1
    return out


def _check_page(url: str, body: bytes) -> list[str]:
    html = body.decode("utf-8", "replace")
    p = _Page()
    p.feed(html)
    p.close()
    if not p.ended:
        raise ValueError("the page was cut off")
    if (p.canonical or "").rstrip("/") != url.rstrip("/"):
        raise ValueError(f"got a different page (it says it is {p.canonical or 'nothing'})")
    lines = page_lines(html)
    if m := REFUSED.search(" ".join(lines)):
        raise ValueError(f"this looks like a refusal, not the page (it says {m.group(0)!r})")
    if len(" ".join(lines).split()) < MIN_WORDS:
        raise ValueError("the page has almost no readable text")
    return lines


def _check_pdf(body: bytes) -> None:
    if not body.startswith(b"%PDF-"):
        raise ValueError("expected a PDF but got something else")
    if b"startxref" not in body[-2048:] or b"%%EOF" not in body[-2048:]:
        raise ValueError("the PDF was cut off")


def download_url(url: str) -> str:
    """Where the document itself is, for pages that are only a viewer around it."""
    m = DRIVE.match(url)
    return f"https://drive.google.com/uc?export=download&id={m.group(1)}" if m else url


def fingerprint(url: str, body: bytes) -> tuple[str, list[str] | None]:
    """(fingerprint, wording or None for a PDF). Raises if this isn't the complete document we asked for."""
    if DRIVE.match(url) or url.lower().endswith(".pdf") or "/application/pdf/" in url:
        _check_pdf(body)
        return hashlib.sha256(body).hexdigest(), None
    lines = _check_page(url, body)
    return hashlib.sha256("\n".join(lines).encode()).hexdigest(), lines


def _get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "arkansas-tailwaters-regulation-watch", "Accept": "*/*"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.read()
    except urllib.error.HTTPError as e:  # say why the site refused, for whoever reads the report
        why = e.headers.get("x-amzn-waf-action") or " ".join(re.sub(r"<[^>]+>", " ", e.read(2000).decode("utf-8", "replace")).split())
        raise OSError(f"HTTP {e.code} from {e.headers.get('server')}: {why}"[:200]) from None


def read(url: str, get: Callable[[str], bytes], tries: int = 3, wait: float = 20) -> dict:
    """{"fp", "text"} or {"error"}."""
    for n in range(tries):
        try:
            body = get(download_url(url))
            fp, lines = fingerprint(url, body)
            return {"fp": fp, "text": lines, "bytes": len(body)}
        except Exception as e:  # any surprise means "not checked", which is reported
            error = f"{type(e).__name__}: {e}"[:200]
        if n + 1 < tries:
            time.sleep(wait)
    return {"error": error}


def sources(data: Path) -> list[str]:
    listed = {u for kind in ("regulations", "research") for f in (data / kind).glob("*.json")
              for u in json.loads(f.read_text()).get("watch", [])}
    return sorted(listed | set(ALSO))


def _diff(old: list[str] | None, new: list[str] | None) -> list[str]:
    if old is None or new is None:
        return ["  The PDF file itself is different. Compare it with the rules in the app."]
    rows = [d for d in difflib.unified_diff(old, new, lineterm="", n=0) if not d.startswith(("---", "+++", "@@"))]
    cut = [r if len(r) <= 400 else r[:400] + "…" for r in rows[:40]]
    more = [f"… and {len(rows) - 40} more lines"] if len(rows) > 40 else []
    return ["  ```diff", *("  " + r.replace("```", "'''") for r in cut + more), "  ```"]


def review_date(entry: dict | None, today: date) -> date | None:
    """When a person reviewed this, or None if the record doesn't hold a real date that has already come."""
    try:
        d = date.fromisoformat(entry["reviewed"])
    except (TypeError, KeyError, ValueError):
        return None
    return d if d <= today else None


def _looks_different(old: dict, new: dict) -> bool:
    """Far from what was reviewed, so perhaps not the same document at all. Only adds a warning."""
    if old.get("text") and new["text"]:
        kept = sum(len(line) for line in old["text"] if line in new["text"])
        return kept < sum(map(len, old["text"])) / 2
    return not 0.5 < new["bytes"] / (old.get("bytes") or new["bytes"]) < 2


def check(urls: list[str], approved: dict, get: Callable[[str], bytes], today: date, wait: float = 20) -> tuple[list[dict], dict]:
    """(problems, proposed approved file). No problems means every source is exactly what a person reviewed."""
    with ThreadPoolExecutor(8) as ex:
        seen = dict(zip(urls, ex.map(lambda u: read(u, get, wait=wait), urls)))
    problems, proposed = [], {u: approved[u] for u in urls if u in approved}
    for u, s in seen.items():
        ok = approved.get(u)
        reviewed = review_date(ok, today)
        if "error" in s:
            problems.append({"url": u, "kind": "unreadable", "key": f"{u} unreadable",
                             "text": [f"- **Could not be checked:** {u}", f"  {s['error']}"]})
        elif not reviewed or ok.get("fp") != s["fp"]:
            if reviewed:
                kind, text = "changed", [f"- **Changed since it was reviewed on {reviewed}:** {u}"]
                if _looks_different(ok, s):
                    text.append("  **Careful: this is very different from the reviewed version and may be the wrong "
                                "document. Open the source yourself before approving it.**")
                text += _diff(ok.get("text"), s["text"])
            else:
                kind, text = "unreviewed", [f"- **Never reviewed:** {u}" + (" (its record has no valid review date)" if ok else "")]
            problems.append({"url": u, "kind": kind, "key": f"{u} {s['fp']}", "text": text})
            proposed[u] = {"reviewed": NOT_YET, **s}
    return problems, proposed


def due_by_hand(approved: dict, today: date) -> list[dict]:
    out = []
    for u, name in BY_HAND.items():
        last = review_date(approved.get(u), today)
        if last and today - last < timedelta(days=BY_HAND_DAYS):
            continue
        out.append({"url": u, "kind": "check by hand", "key": f"{u} after {last}", "text": [
            f"- **Time to check by hand:** [{name}]({u})",
            f"  Last reviewed: {last or 'no valid date on record'}. "
            f"In effect then: {(approved.get(u) or {}).get('in_effect', 'not recorded')}."]})
    return out


def report(problems: list[dict], checked: int, branch: str) -> str:
    if not problems:
        return (f"All {checked} official sources match the versions that were reviewed, and the hand checks of AGFC's "
                "Code are up to date.\n")
    return ("These official sources need a person to look at them. Nothing in the app was changed.\n\n"
            + "\n".join(line for p in problems for line in p["text"])
            + "\n\n**To clear this:** compare each source with `data/regulations` and `data/research` and correct those "
            "files by hand."
            + (f" Then, on the `{branch}` branch, fill in the review dates in `data/watch-approved.json` and merge it. That "
               "branch is yours to edit: the watch never changes a branch it has already made." if branch else "")
            + " Closing this issue does not clear it: the next check reports it again.\n")


def main(out: str) -> None:
    f = ROOT / "data" / "watch-approved.json"
    approved = json.loads(f.read_text())
    urls, today = sources(ROOT / "data"), date.today()
    problems, proposed = check(urls, approved, _get, today)
    by_hand = due_by_hand(approved, today)
    problems += by_hand
    proposed.update({u: approved[u] for u in BY_HAND if u in approved})
    proposed.update({p["url"]: {**(approved.get(p["url"]) or {}), "reviewed": NOT_YET} for p in by_hand})
    key = hashlib.sha256("\n".join(sorted(p["key"] for p in problems)).encode()).hexdigest()[:16]
    # One branch per set of problems. No branch when there is no new version to approve (a source is just unreadable).
    branch = f"regulation-watch/{key}" if any(p["kind"] != "unreadable" for p in problems) else ""
    text = report(problems, len(urls), branch)
    base = Path(out).with_suffix("")
    Path(out).write_text(f"{text}\n<!-- problems {key} -->\n")
    Path(f"{base}.approved.json").write_text(json.dumps(proposed, indent=1, ensure_ascii=False) + "\n")
    Path(f"{base}.branch").write_text(branch)
    Path(f"{base}.key").write_text(key)
    Path(f"{base}.count").write_text(str(len(problems)))  # last: the workflow needs it, so a crash above can't look clean
    print(text)
    found = {p["url"]: p for p in problems}
    for u in urls:
        p = found.get(u)
        print(f"::notice::{p['kind'] + ': ' + p['key'] if p else 'matches: ' + u}"
              + (f" ({p['text'][1].strip()})" if p and p["kind"] == "unreadable" else ""))


if __name__ == "__main__":
    main(sys.argv[1])
