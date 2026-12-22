"""Watch AGFC's regulation and research sources, and ask for a human review when one changes.

Nothing here edits a rule. Each source in a file's "watch" list is tracked on its own:
  - web page: the words in the page's main content, plus the documents it links to
  - PDF (including a Google Drive "view" link): the bytes of the PDF itself
A source is due a week after its own last good check. One that fails is retried every few hours, and is
reported if it has gone two weeks without a good check, so a dead source can't pass for "no change".
"""
from __future__ import annotations

import difflib
import hashlib
import json
import re
from html.parser import HTMLParser
from pathlib import Path
from typing import Callable

import pandas as pd

METHOD = 2  # bump when fingerprints are computed differently: old ones are then replaced, not compared
EVERY = pd.Timedelta(days=7)
RETRY = pd.Timedelta(hours=6)
OVERDUE = pd.Timedelta(days=14)
MIN_WORDS = 40  # fewer than this means the page did not really load

DRIVE = re.compile(r"https://drive\.google\.com/file/d/([\w-]+)")
DOC_LINK = re.compile(r"https://drive\.google\.com/file/d/[\w-]+|\S+\.pdf\b", re.I)
# Headings where AGFC's rotating news and "more like this" boxes start; the rest of the page is not rules.
TAIL = re.compile(r"^(Recent News|Related News.*|Search Education|Subscribe to Our .*)$", re.I)
SKIP = {"script", "style", "noscript", "svg", "nav", "header", "footer", "template"}
BLOCK = {"p", "li", "ul", "ol", "div", "section", "article", "main", "br", "tr", "td", "th", "table",
         "h1", "h2", "h3", "h4", "h5", "h6"}


class _Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.skip, self.parts = 0, []

    def handle_starttag(self, tag, attrs):
        if tag in SKIP:
            self.skip += 1
        elif not self.skip:
            if tag in BLOCK:
                self.parts.append("\n")
            href = dict(attrs).get("href") if tag == "a" else None
            m = DOC_LINK.match(href or "")
            if m:
                self.parts.append(f" [{m.group(0)}] ")

    def handle_endtag(self, tag):
        if tag in SKIP:
            self.skip = max(0, self.skip - 1)
        elif not self.skip and tag in BLOCK:
            self.parts.append("\n")

    def handle_data(self, data):
        if not self.skip:
            self.parts.append(data)


def page_lines(html: str) -> list[str]:
    """The page's own wording, one line per block, without menus, footers or the rotating news boxes."""
    p = _Page()
    p.feed(html)
    p.close()
    out = []
    for raw in "".join(p.parts).split("\n"):
        line = " ".join(raw.split())
        if TAIL.match(line):
            break
        if line:
            out.append(line)
    return out


def download_url(url: str) -> str:
    """A Drive "view" link opens a viewer page that stays the same when AGFC replaces the PDF. Get the PDF."""
    m = DRIVE.match(url)
    return f"https://drive.google.com/uc?export=download&id={m.group(1)}" if m else url


def fingerprint(url: str, body: bytes) -> tuple[str, list[str] | None]:
    """(fingerprint, page wording or None for a PDF). Raises if this isn't the document we asked for."""
    if body[:5] == b"%PDF-":
        return hashlib.sha256(body).hexdigest(), None
    if DRIVE.match(url) or url.lower().endswith(".pdf") or "/application/pdf/" in url:
        raise ValueError("expected a PDF but got a web page")
    lines = page_lines(body.decode("utf-8", "replace"))
    if len(" ".join(lines).split()) < MIN_WORDS:
        raise ValueError("page has almost no readable text")
    return hashlib.sha256("\n".join(lines).encode()).hexdigest(), lines


def _diff(old: list[str] | None, new: list[str] | None) -> list[str]:
    if old is None or new is None:
        return ["  The PDF file itself is different. Compare it with the rules in the app."]
    rows = [d for d in difflib.unified_diff(old, new, lineterm="", n=0) if not d.startswith(("---", "+++", "@@"))]
    cut = [r if len(r) <= 400 else r[:400] + "…" for r in rows[:40]]
    more = [f"… and {len(rows) - 40} more lines"] if len(rows) > 40 else []
    return ["  ```diff", *("  " + r.replace("```", "'''") for r in cut + more), "  ```"]


def sources(data: Path) -> list[str]:
    return sorted({u for kind in ("regulations", "research") for f in (data / kind).glob("*.json")
                   for u in json.loads(f.read_text()).get("watch", [])})


def check(data: Path, now: pd.Timestamp, get: Callable[[str], bytes]) -> list[str]:
    """Check every source that is due. Returns the ones needing review, and writes the issue text for them
    to watch-changed.txt; the workflow opens the issue."""
    f = data / "watch.json"
    state = json.loads(f.read_text()) if f.exists() else {}
    known, stamp = state.get("urls", {}), now.isoformat(timespec="seconds")
    urls, review, report = {}, [], []
    for u in sources(data):
        s = urls[u] = dict(known.get(u, {}))
        if s.get("method") != METHOD:
            s = urls[u] = {"method": METHOD, "since": stamp}  # new source or new method: first check sets the baseline
        tried = s.get("failed_at") or s.get("checked_at")
        if tried and now - pd.Timestamp(tried) < (RETRY if s.get("failed_at") else EVERY):
            continue
        try:
            fp, lines = fingerprint(u, get(download_url(u)))
        except Exception as e:
            print(f"warn: watch {u}: {e}")
            s.update(failed_at=stamp, error=str(e)[:200])
            if now - pd.Timestamp(s.get("checked_at") or s["since"]) >= OVERDUE and not s.get("overdue_reported"):
                s["overdue_reported"] = True
                review.append(u)
                report += [f"- **Could not be checked for two weeks:** {u}", f"  Last error: {s['error']}"]
            continue
        if s.get("fp") and s["fp"] != fp:
            review.append(u)
            report += [f"- **Changed:** {u}", *_diff(s.get("text"), lines)]
        if s.get("fp") != fp:
            s.update(fp=fp, changed_at=stamp)
            s.pop("text", None)
            if lines is not None:
                s["text"] = lines
        for k in ("failed_at", "error", "overdue_reported"):
            s.pop(k, None)
        s["checked_at"] = stamp
    if {"urls": urls} != state:
        f.write_text(json.dumps({"urls": urls}, indent=1, ensure_ascii=False) + "\n")
    if report:
        (data / "watch-changed.txt").write_text(
            "The regulation and research watch needs a person to look at these sources. Nothing in the app was "
            "changed.\n\nCompare each one with data/regulations or data/research, correct those files by hand, "
            "then bump `updated` and `next_review`.\n\n" + "\n".join(report) + "\n")
    return review
