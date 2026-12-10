"""Weekly river report digest: who reported what, when, and which flies/lures they named.

We don't republish anyone's text. For each source we keep the reporter, the date,
the flies and lures they mention (matched against a pattern list), a short
regulation note when AGFC gives one, and a link to the full report.

Sources (all public web pages):
  - AGFC "Arkansas Wildlife Weekly Fishing Report" (government; quotes local guides and shops)
  - Orvis fishing report pages (the Little Red page is written by Rouse Fly Fishing)
  - Flys & Guides quick reports (White River / Norfork)
"""
from __future__ import annotations

import html as htmllib
import re
from datetime import datetime

AGFC_INDEX = "https://www.agfc.com/tag/arkansas-wildlife-fishing-report/"
ORVIS = {
    "greers_ferry": "https://fishingreports.orvis.com/southeast/arkansas/little-red-river",
    "bull_shoals": "https://fishingreports.orvis.com/southeast/arkansas/white-river",
    "norfork": "https://fishingreports.orvis.com/southeast/arkansas/norfork-north-fork-of-the-white-river",
}
FLYS_AND_GUIDES = "https://flysandguides.com/fishing-reports/"

# AGFC section headings per dam, and the heading that ends each section.
AGFC_SECTIONS = {
    "greers_ferry": ("Little Red River", ["Greers Ferry Lake"]),
    "bull_shoals": ("White River", ["Norfork Lake", "Norfork Tailwater", "Bull Shoals Lake", "Crooked Creek", "Buffalo National River"]),
    "norfork": ("Norfork Tailwater", ["Crooked Creek", "Buffalo National River", "Spring River", "White River"]),
    "beaver": ("Beaver Tailwater", ["Beaver Lake", "Table Rock", "Lake Fort Smith", "Northeast Arkansas", "Crooked Creek"]),
}

REGION_HEADINGS = ["Central Arkansas", "North Arkansas", "Northeast Arkansas", "Northwest Arkansas",
                   "West-Central Arkansas", "Southwest Arkansas", "Southeast Arkansas", "South Arkansas"]

# Flies and lures we look for (longest names first so "zebra midge" wins over "midge").
PATTERNS = sorted([
    "zebra midge", "midge", "sowbug", "sow bug", "scud", "pheasant tail", "soft hackle", "hare's ear", "hares ear",
    "prince nymph", "prince", "copper john", "san juan worm", "worm", "egg pattern", "egg", "woolly bugger",
    "wooly bugger", "slump buster", "peanut envy", "sculpin", "streamer", "caddis", "elk hair caddis",
    "blue-winged olive", "bwo", "sulphur", "beetle", "ant", "hopper", "terrestrial", "girdle bug", "mop fly",
    "y2k", "pink worm", "red ass", "ruby midge",
    "marabou jig", "jig", "trout magnet", "d2 jig", "spoon", "inline spinner", "rooster tail", "crankbait",
    "powerbait", "power bait", "nightcrawler", "corn", "minnow",
], key=len, reverse=True)


def text_of(page: str) -> str:
    page = re.sub(r"(?is)<(script|style)\b.*?</\1>", " ", page)
    page = re.sub(r"(?i)<br\s*/?>|</p>|</h\d>|</li>", "\n", page)
    page = re.sub(r"(?s)<[^>]+>", " ", page)
    page = htmllib.unescape(page).replace("\xa0", " ")
    return re.sub(r"[ \t]+", " ", page)


def mentions(text: str) -> list[str]:
    """Patterns named in text, in order of first mention, without overlaps."""
    low = text.lower()
    taken = [False] * len(low)
    hits = []
    for p in PATTERNS:
        for m in re.finditer(r"\b" + re.escape(p) + r"s?\b", low):
            if any(taken[m.start():m.end()]):
                continue
            for k in range(m.start(), m.end()):
                taken[k] = True
            hits.append((m.start(), p))
    seen, out = set(), []
    names = {p for _, p in hits}
    hits = [(i, p) for i, p in hits if not any(p != q and p in q for q in names)]  # "egg" when "egg pattern" is named
    for _, p in sorted(hits):
        name = {"sow bug": "sowbug", "hares ear": "hare's ear", "wooly bugger": "woolly bugger", "power bait": "powerbait"}.get(p, p)
        if name not in seen:
            seen.add(name)
            out.append(name)
    return out


# ---------- Orvis ----------
def parse_orvis(page: str, url: str) -> dict | None:
    who = re.search(r'class="reported-by".*?<a[^>]*href="([^"]*)"[^>]*>\s*([^<]+?)\s*</a>', page, re.S)
    when = re.search(r'class="last-updated">Last Updated:\s*<span>([^<]+)</span>', page)
    flies = []
    for row in re.finditer(r'<tr class="gear-row".*?</tr>', page, re.S):
        cells = [htmllib.unescape(re.sub(r"<[^>]+>", "", c)).strip() for c in re.findall(r"<td>(.*?)</td>", row.group(0), re.S)]
        if cells and cells[0]:
            flies.append({"name": cells[0].replace("’", "'"),
                          "color": None if len(cells) < 2 or cells[1] in ("", "N/A") else cells[1],
                          "size": None if len(cells) < 3 or cells[2] in ("", "N/A") else cells[2]})
    if not flies and not when:
        return None
    date = None
    if when:
        try:
            date = datetime.strptime(when.group(1).strip(), "%m/%d/%y").date().isoformat()
        except ValueError:
            date = when.group(1).strip()
    return {"source": "Orvis fishing report", "reporter": who.group(2).strip() if who else None,
            "reporter_url": who.group(1) if who else None, "date": date, "url": url, "flies": flies}


# ---------- AGFC ----------
def agfc_latest_url(index_page: str) -> str | None:
    nums = [int(n) for n in re.findall(r"arkansas-wildlife-weekly-fishing-report-(\d+)/", index_page)]
    return f"https://www.agfc.com/news/arkansas-wildlife-weekly-fishing-report-{max(nums)}/" if nums else None


def parse_agfc(page: str, url: str, dam_id: str) -> dict | None:
    if dam_id not in AGFC_SECTIONS:
        return None
    start_h, end_hs = AGFC_SECTIONS[dam_id]
    t = text_of(page)
    # the section starts where the heading is followed by Corps/NOTE text, not at the first passing mention
    starts = [m.start() for m in re.finditer(r"\n\s*" + re.escape(start_h) + r"\s*\n", t)]
    if not starts:
        return None
    s = starts[0]
    ends = [m.start() for h in end_hs + REGION_HEADINGS for m in re.finditer(r"\n\s*" + re.escape(h) + r"\b[^\n]{0,40}\n", t[s + 20:])]
    sec = t[s: s + 20 + min(ends)] if ends else t[s: s + 6000]
    if "No reports" in sec[:400] and "(updated" not in sec:
        return {"source": "AGFC weekly fishing report", "url": url, "entries": [], "note": "No reports this week."}
    entries = []
    for m in re.finditer(r"\(updated?\s+(\d{1,2}-\d{1,2}-\d{4})\)\s*([^\n]{0,400})", sec):
        body_start = m.end()
        nxt = re.search(r"\(updated?\s+\d{1,2}-\d{1,2}-\d{4}\)", sec[body_start:])
        body = sec[m.start(): body_start + (nxt.start() if nxt else len(sec) - body_start)]
        lead = m.group(2)
        rep = re.match(r"\s*(.{3,120}?)\s*(?:\(\d{3}[-) ]|said|says|reported|reports)", lead)
        try:
            date = datetime.strptime(m.group(1), "%m-%d-%Y").date().isoformat()
        except ValueError:
            date = m.group(1)
        entries.append({"reporter": rep.group(1).strip(" ,") if rep else None, "date": date,
                        "flies_and_lures": mentions(body),
                        "generation_mentioned": bool(re.search(r"\bunits?\b|generat", body, re.I))})
    note = re.search(r"(?i)NOTE:\s*([^\n]{20,600})", sec)
    return {"source": "AGFC weekly fishing report", "url": url, "entries": entries,
            "regulation_note": note.group(1).strip() if note else None}


# ---------- Flys & Guides ----------
def parse_flys_and_guides(page: str) -> list[dict]:
    out, seen = [], set()
    for m in re.finditer(r'<a[^>]+href="(https://flysandguides\.com/[a-z0-9-]+/)"[^>]*>\s*([^<]{12,160})\s*</a>', page):
        url, title = m.group(1), htmllib.unescape(m.group(2)).strip()
        if url in seen or "report" not in (url + title).lower() or url.rstrip("/").endswith(("fishing-reports", "quick-reports")):
            continue
        seen.add(url)
        out.append({"title": title, "url": url})
    return out[:3]
