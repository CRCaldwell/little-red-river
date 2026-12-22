"""Compare AGFC's official sources with the versions a person has reviewed. Run daily by regulation-watch.yml.

    python backend/watch.py report.md     # check everything; writes report.md, report.count, report.key

The rule is: a source is fine only if it is identical to what data/watch-approved.json says was reviewed.
Anything else (changed, never reviewed, or unreadable) goes in the report, every run, until a person deals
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
from html.parser import HTMLParser
from pathlib import Path
from typing import Callable

ROOT = Path(__file__).resolve().parents[1]
MIN_WORDS = 40  # fewer than this means the page did not really load

# AGFC's online Code of Regulations. The page itself loads by script, but it reads these public records, which
# list each rule's versions, dates and document checksums.
BROWSE = "https://www.agfc.com/resources/code-of-regulations/browse/collections/e097609a-4ef1-459f-98e2-5532730099f6"
RECORD = "https://agfc.app.public.esper.com/api/policy-library-public/collections/"
CODE = {
    f"{BROWSE}/policies/386747bd-03f4-40fb-a55e-fe8e7725b1e9": "N1.03",       # Specific Trout Water Regulations
    f"{BROWSE}/policies/6d998a09-094d-45e7-a390-c88b3a05b6e6": "26.17",       # Snagging
    f"{BROWSE}/sections/ba4929a4-e0b2-4e4d-94be-b80d6e5ceb5c": "27.00",       # all Trout Fishing Regulations
    f"{BROWSE}/sections/18615b36-c5a7-4ad9-8b2a-6f08cb47ce29": "38.00",       # Temporary and Emergency Orders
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
CARD = "\0news card\0"


class _Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.skip, self.news, self.card, self.canonical, self.ended, self.parts = 0, False, False, None, False, []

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
                self.news = "agfc.com/news/" in href
                if m := DOC_LINK.match(href):
                    self.parts.append(f" [{m.group(0)}] ")
            elif tag in HEADINGS and self.news:  # a headline inside a link to a news story: a rotating news card
                self.card = True
                self.parts.append(CARD)

    def handle_endtag(self, tag):
        if tag == "html":
            self.ended = True
        if tag in SKIP:
            self.skip = max(0, self.skip - 1)
        elif not self.skip:
            if tag == "a":
                self.news = False
            if tag in HEADINGS:
                self.card = False
            if tag in BLOCK:
                self.parts.append("\n")

    def handle_data(self, data):
        if not self.skip and not self.card:
            self.parts.append(data)


def page_lines(html: str) -> list[str]:
    """The page's own wording, one line per block, without menus, footers or news cards (headline and date)."""
    p = _Page()
    p.feed(html)
    p.close()
    out, after_card = [], False
    for raw in "".join(p.parts).split("\n"):
        line = " ".join(raw.split())
        if CARD in raw:
            after_card = True
        elif line:
            if not (after_card and DATE.match(line)):
                out.append(line)
            after_card = False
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
    if len(" ".join(lines).split()) < MIN_WORDS:
        raise ValueError("the page has almost no readable text")
    return lines


def _check_pdf(body: bytes) -> None:
    if not body.startswith(b"%PDF-"):
        raise ValueError("expected a PDF but got something else")
    if b"startxref" not in body[-2048:] or b"%%EOF" not in body[-2048:]:
        raise ValueError("the PDF was cut off")


def _check_code(number: str, body: bytes) -> list[str]:
    """One line per version of a rule (or per rule in a section): number, name, status, dates, checksum."""
    d = json.loads(body)
    if "policy" in d:
        p = d["policy"]
        if p["citationId"] != number or not p["policyVersions"]:
            raise ValueError(f"expected Code {number}, got {p['citationId']}")
        return [f"{number} {p['name']}: {p['effectiveStatus']}"] + [
            f"{number} version from {v.get('effectiveStartDate')} to {v.get('effectiveEndDate') or 'further notice'}: "
            f"{'active' if v['isActive'] else 'not active'}, document {v['originalDocument']['contentHashSha256']}"
            for v in p["policyVersions"]]
    if d["sectionId"] != number or not d["childPolicies"]:
        raise ValueError(f"expected Code section {number}, got {d['sectionId']}")
    out = [f"Section {number} {d['name']}"]
    for c in d["childPolicies"]:
        dates = {f["key"]: f.get("value") for f in c["policyFields"]}
        out.append(f"{c['sectionId']} {c['name']}: {c['effectiveStatus']} from {dates['effective_start_date']} "
                   f"to {dates.get('effective_end_date') or 'further notice'}")
    return out + [f"Subsection {s.get('sectionId')} {s['name']}: {s.get('effectiveStatus')}" for s in d["childSections"]]


def download_url(url: str) -> str:
    """Where the document itself is, for pages that are only a viewer around it."""
    if url in CODE:
        return RECORD + url.split("/collections/")[1]
    m = DRIVE.match(url)
    return f"https://drive.google.com/uc?export=download&id={m.group(1)}" if m else url


def fingerprint(url: str, body: bytes) -> tuple[str, list[str] | None]:
    """(fingerprint, wording or None for a PDF). Raises if this isn't the complete document we asked for."""
    if url in CODE:
        lines = _check_code(CODE[url], body)
    elif DRIVE.match(url) or url.lower().endswith(".pdf") or "/application/pdf/" in url:
        _check_pdf(body)
        return hashlib.sha256(body).hexdigest(), None
    else:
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
            fp, lines = fingerprint(url, get(download_url(url)))
            return {"fp": fp, "text": lines}
        except Exception as e:  # any surprise means "not checked", which is reported
            error = f"{type(e).__name__}: {e}"[:200]
        if n + 1 < tries:
            time.sleep(wait)
    return {"error": error}


def sources(data: Path) -> list[str]:
    listed = {u for kind in ("regulations", "research") for f in (data / kind).glob("*.json")
              for u in json.loads(f.read_text()).get("watch", [])}
    return sorted(listed | set(CODE) | set(ALSO))


def _diff(old: list[str] | None, new: list[str] | None) -> list[str]:
    if old is None or new is None:
        return ["  The PDF file itself is different. Compare it with the rules in the app."]
    rows = [d for d in difflib.unified_diff(old, new, lineterm="", n=0) if not d.startswith(("---", "+++", "@@"))]
    cut = [r if len(r) <= 400 else r[:400] + "…" for r in rows[:40]]
    more = [f"… and {len(rows) - 40} more lines"] if len(rows) > 40 else []
    return ["  ```diff", *("  " + r.replace("```", "'''") for r in cut + more), "  ```"]


def check(urls: list[str], approved: dict, get: Callable[[str], bytes], wait: float = 20) -> tuple[list[dict], dict]:
    """(problems, proposed approved file). No problems means every source is exactly what was reviewed."""
    with ThreadPoolExecutor(8) as ex:
        seen = dict(zip(urls, ex.map(lambda u: read(u, get, wait=wait), urls)))
    problems, proposed = [], {u: approved[u] for u in urls if u in approved}
    for u, s in seen.items():
        ok = approved.get(u)
        name = f"AGFC Code {CODE[u]}: {u}" if u in CODE else u
        if "error" in s:
            problems.append({"url": u, "kind": "unreadable", "key": f"{u} unreadable",
                             "text": [f"- **Could not be checked:** {name}", f"  {s['error']}"]})
        elif not ok or ok["fp"] != s["fp"]:
            kind = "changed" if ok else "unreviewed"
            text = [f"- **Changed since it was reviewed on {ok['reviewed']}:** {name}", *_diff(ok.get("text"), s["text"])] \
                if ok else [f"- **Never reviewed:** {name}"]
            problems.append({"url": u, "kind": kind, "key": f"{u} {s['fp']}", "text": text})
            proposed[u] = {"reviewed": "FILL IN THE DATE YOU COMPARED IT", **s}
    return problems, proposed


def report(problems: list[dict], checked: int) -> str:
    if not problems:
        return f"All {checked} official sources match the versions that were reviewed.\n"
    return ("These official sources need a person to look at them. Nothing in the app was changed.\n\n"
            + "\n".join(line for p in problems for line in p["text"])
            + "\n\n**To clear this:** compare each source with `data/regulations` and `data/research`, correct those files "
            "by hand, then fill in the review date and merge `data/watch-approved.json` from the "
            "`regulation-watch/proposed` branch. Closing this issue does not clear it: the next check reports it again.\n")


def main(out: str) -> None:
    f = ROOT / "data" / "watch-approved.json"
    approved = json.loads(f.read_text())
    urls = sources(ROOT / "data")
    problems, proposed = check(urls, approved, _get)
    key = hashlib.sha256("\n".join(sorted(p["key"] for p in problems)).encode()).hexdigest()[:16]
    text = report(problems, len(urls))
    base = Path(out).with_suffix("")
    Path(out).write_text(f"{text}\n<!-- problems {key} -->\n")
    Path(f"{base}.approved.json").write_text(json.dumps(proposed, indent=1, ensure_ascii=False) + "\n")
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
