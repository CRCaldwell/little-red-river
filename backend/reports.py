"""Weekly river report digest: who reported what, when, and which flies/lures they named.

We don't republish anyone's text. For each source we keep the reporter, the date,
the flies and lures they mention (matched against a pattern list), a short
regulation note when AGFC gives one, and a link to the full report.

Sources (all public web pages):
  - AGFC "Arkansas Wildlife Weekly Fishing Report" (government; quotes local guides and shops)
  - Orvis fishing report pages (the Little Red page is written by Rouse Fly Fishing)
  - Flys & Guides quick reports (White River / Norfork), plus the newest full report post
  - Rouse Fly Fishing's own Little Red report (rouseflyfishing.com/fishing-report): the short labelled
    conditions (flow, visibility, water temp, hatches) and the flies named; tips and outlook stay on his page

Hot fly: when a fresh report says a fly is working (a sentence that names a fly next to words like
"hot", "producing", "favorite", "best"), we record the fly name only, never the sentence.
"""
from __future__ import annotations

import html as htmllib
import re
from datetime import date as Date, datetime
from urllib.parse import quote_plus

AGFC_INDEX = "https://www.agfc.com/tag/arkansas-wildlife-fishing-report/"
ORVIS = {
    "greers_ferry": "https://fishingreports.orvis.com/southeast/arkansas/little-red-river",
    "bull_shoals": "https://fishingreports.orvis.com/southeast/arkansas/white-river",
    "norfork": "https://fishingreports.orvis.com/southeast/arkansas/norfork-north-fork-of-the-white-river",
}
FLYS_AND_GUIDES = "https://flysandguides.com/fishing-reports/"
ROUSE = "https://www.rouseflyfishing.com/fishing-report"
ROUSE_SOURCE = "Rouse Fly Fishing report"
# Which river a Rouse post is about, from words in its title (he guides all three).
ROUSE_RIVERS = {"greers_ferry": ("little red",), "bull_shoals": ("white river",), "norfork": ("norfork",)}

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
    "sunday special", "root beer midge", "rootbeer midge", "mega worm", "bead rig", "jack daniel's nymph",
    "duracell", "miracle fly", "rs2", "wd-40", "perdigon", "frenchie", "walt's worm", "leech", "crayfish",
    "fire bait", "fire worm", "power egg", "flatliner", "double deceiver", "zonker", "clouser minnow", "stonefly",
], key=len, reverse=True)

# Spin gear and bait: reported as "what's working", never labelled a fly.
LURES = {"marabou jig", "jig", "trout magnet", "d2 jig", "spoon", "inline spinner", "rooster tail", "crankbait",
         "powerbait", "nightcrawler", "corn", "minnow", "fire bait", "fire worm", "power egg"}

# Broad categories: shown as a hot fly only when the report names nothing more specific.
GENERIC = {"midge", "egg", "egg pattern", "bead rig", "streamer", "worm", "nymph", "caddis", "scud", "sowbug",
           "terrestrial", "soft hackle", "jig", "minnow"}
ALIASES = {"egg": "egg pattern", "sow bug": "sowbug", "rootbeer midge": "root beer midge"}

# Words that mean "this is catching fish right now" when they share a sentence with a fly.
WORKING = re.compile(
    r"\b(hot|producing|produced|productive|working( well)?|been good|best|great fly|favou?rites?|go-to|"
    r"getting the job done|key|deadly|on fire|eating|ate|taking|hitting|caught (on|with)|"
    r"(running|fishing|throwing) (plenty of|a lot of|lots of))\b", re.I)

DISPLAY = {"bwo": "BWO", "rs2": "RS2", "wd-40": "WD-40", "y2k": "Y2K", "d2 jig": "D2 jig", "egg": "Egg pattern",
           "san juan worm": "San Juan Worm", "zebra midge": "Zebra Midge", "root beer midge": "Root Beer Midge",
           "rootbeer midge": "Root Beer Midge", "ruby midge": "Ruby Midge", "pheasant tail": "Pheasant Tail",
           "hare's ear": "Hare's Ear", "prince nymph": "Prince Nymph", "prince": "Prince Nymph",
           "copper john": "Copper John", "woolly bugger": "Woolly Bugger", "slump buster": "Slump Buster",
           "peanut envy": "Peanut Envy", "elk hair caddis": "Elk Hair Caddis", "sunday special": "Sunday Special",
           "mega worm": "Mega Worm", "jack daniel's nymph": "Jack Daniel's Nymph", "duracell": "Hot Rib Duracell",
           "miracle fly": "Miracle Fly", "trout magnet": "Trout Magnet", "rooster tail": "Rooster Tail",
           "powerbait": "PowerBait", "fire bait": "Fire Bait", "power egg": "Power Eggs", "walt's worm": "Walt's Worm", "egg pattern": "Egg pattern", "bead rig": "Bead rig (egg-imitation bead)",
           "fire worm": "Fire Worms",
           "blue-winged olive": "Blue-Winged Olive (BWO)", "clouser minnow": "Clouser Minnow"}


def display_name(p: str) -> str:
    return DISPLAY.get(p, p[:1].upper() + p[1:])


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


def working(text: str) -> list[str]:
    """Flies/lures named in sentences that say they are catching fish, in order of first mention."""
    out: list[str] = []
    for sent in re.split(r"(?<=[.!?”\"])\s+|\n+", text):
        if WORKING.search(sent):
            for f in mentions(sent):
                if f not in out:
                    out.append(f)
    return out



SIZE = re.compile(r"^[\s,(]*(?:in\s+)?(?:(?:a|in)\s+)?(?:size|sz\.?|#)\s*(\d{1,2}(?:\s*(?:-|–|to|/)\s*#?\d{1,2})?)\b", re.I)


def sizes(text: str) -> dict[str, str]:
    """Hook size a report gives right after a fly ("zebra midge #18", "San Juan worms in size 12-14")."""
    low, out = text.lower(), {}
    for p in PATTERNS:
        for m in re.finditer(r"\b" + re.escape(p) + r"s?\b", low):
            g = SIZE.match(low[m.end(): m.end() + 24])
            if g:
                name = ALIASES.get(p, p)
                out.setdefault(name, re.sub(r"\s*(?:-|–|to|/)\s*#?", "-", g.group(1)))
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
    # Orvis lists flies "in descending order of importance" and links its own product page for the top few.
    links = {}
    for m in re.finditer(r'<a[^>]+href="(https://www\.orvis\.com/product/[^"]+)"[^>]*>.*?</a>', page, re.S):
        nm = htmllib.unescape(re.sub(r"<[^>]+>", "", m.group(0))).replace("’", "'").strip()
        if nm and nm not in links:
            links[nm] = m.group(1)
    for f in flies:
        if f["name"] in links:
            f["orvis_url"] = links[f["name"]]
    return {"source": "Orvis fishing report", "reporter": who.group(2).strip() if who else None,
            "reporter_url": who.group(1) if who else None, "date": date, "url": url, "flies": flies,
            "ranked": True}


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
                        "flies_and_lures": mentions(body), "working": working(body), "sizes": sizes(body),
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


# Which Flys & Guides headings belong to which river.
FG_RIVERS = {"bull_shoals": ("white river", "bull shoals"), "norfork": ("norfork",)}


def parse_flys_and_guides_post(page: str, url: str) -> dict | None:
    """One full Flys & Guides report: date, author, and per river the flies named and the ones said to work.
    Sections are split on the post's headings ("Bull Shoals and the White River", "Norfork River")."""
    art = re.search(r"(?s)<article\b.*?</article>", page)
    body = art.group(0) if art else page
    title = re.search(r'<meta property="og:title" content="([^"]+)"', page)
    when = re.search(r'article:published_time" content="(\d{4}-\d{2}-\d{2})', page)
    by = re.search(r'(?s)class="author[^"]*".*?<a[^>]*>([^<]+)</a>', body)
    parts = re.split(r"(?is)<h[2-4][^>]*>(.*?)</h[2-4]>", body)
    sections: list[tuple[str, str]] = [("", parts[0])] + [(text_of(parts[i]).strip().lower(), parts[i + 1])
                                                       for i in range(1, len(parts) - 1, 2)]
    rivers: dict[str, dict] = {}
    for head, chunk in sections:
        for dam, keys in FG_RIVERS.items():
            if any(k in head for k in keys):
                t = text_of(chunk)
                r = rivers.setdefault(dam, {"flies": [], "working": [], "sizes": {}})
                r["flies"] += [f for f in mentions(t) if f not in r["flies"]]
                r["sizes"] = {**sizes(t), **r["sizes"]}
                r["working"] += [f for f in working(t) if f not in r["working"]]
    if not when:
        return None
    return {"title": htmllib.unescape(title.group(1)).strip() if title else None, "url": url, "date": when.group(1),
            "reporter": by.group(1).strip() if by else None, "rivers": rivers}


# ---------- Rouse Fly Fishing ----------
# Labelled lines we keep from a Rouse report, as (label shown in the app, words the line starts with).
# Only short facts: "Tip of the week", "7 day outlook" and "Best techniques" are his writing, so the app
# links to them instead of copying them.
ROUSE_FIELDS = [("Conditions", "fishing conditions"), ("Flow", "flow"), ("Visibility", "visibility"),
                ("Water", "water condition"), ("Water temp", "water temp"), ("Hatches", "hatches")]
ROUSE_MAX_VALUE = 60  # longer than this is prose, not a condition: leave it on his page


def parse_rouse(page: str, dam_id: str) -> dict | None:
    """The newest post on Rouse Fly Fishing's report page about this river: title, date, author, link, the short
    labelled conditions, and which flies it names (and says are working). None when no post is about this river."""
    if dam_id not in ROUSE_RIVERS:
        return None
    best = None
    for art in re.split(r"(?i)<article\b", page)[1:]:
        # Squarespace serves relative links ("/fishing-report/2026/12/17/slug"); browsers show them absolute.
        link = re.search(r'href="((?:https?://(?:www\.)?rouseflyfishing\.com)?/fishing-report/(\d{4})/(\d{1,2})/(\d{1,2})/[^"?#]+)"[^>]*>(.*?)</a>',
                         art, re.S)
        if not link:
            continue
        title = re.sub(r"\s+", " ", text_of(link.group(5))).strip()
        rivers = {d for d, ks in ROUSE_RIVERS.items() if any(k in title.lower() for k in ks)}
        body = re.search(r'(?s)<div class="body">(.*)', art)
        t = re.split(r"(?i)TRIP INFO\s*&\s*RATES", text_of(body.group(1) if body else art))[0]
        if not rivers and not any(w in f"{title} {t}".lower() for w in ("white river", "norfork", "bull shoals")):
            rivers = {"greers_ferry"}  # his page is the "Little Red River Fishing Report", and some titles leave the river out
        if "report" not in title.lower() or dam_id not in rivers:
            continue
        shown = re.search(r">\s*([A-Z][a-z]+ \d{1,2}, \d{4})\s*<", art)
        try:
            date = datetime.strptime(shown.group(1), "%B %d, %Y").date().isoformat()
        except (AttributeError, ValueError):
            date = Date(*(int(link.group(i)) for i in (2, 3, 4))).isoformat()
        if best and best["date"] >= date:
            continue
        author = re.search(r'class="author".*?<a[^>]*>([^<]+)</a>', art, re.S)
        conditions = []
        for line in (x.strip() for x in t.split("\n")):
            m = re.match(r"([A-Za-z0-9 ,'-]{3,50}):\s*(.+)", line)
            if not m:
                continue
            head, value = m.group(1).lower(), m.group(2).strip()
            for label, start in ROUSE_FIELDS:
                if head.startswith(start) and len(value) <= ROUSE_MAX_VALUE and label not in [c["label"] for c in conditions]:
                    conditions.append({"label": label, "value": value})
                    break
        best = {"source": ROUSE_SOURCE, "reporter": "Rouse Fly Fishing",
                "reporter_url": "https://www.rouseflyfishing.com", "author": author.group(1).strip() if author else None,
                "title": title, "date": date,
                "url": link.group(1) if link.group(1).startswith("http") else "https://www.rouseflyfishing.com" + link.group(1), "conditions": conditions,
                "entries": [{"reporter": "Rouse Fly Fishing", "date": date,
                             "flies_and_lures": mentions(t), "working": working(t), "sizes": sizes(t)}]}
    return best


# ---------- Hot fly and "seen in recent reports" ----------
HOT_DAYS = 14      # a report older than this never makes a hot fly
RECENT_DAYS = 30   # window for marking seasonal flies as "in recent reports"


def _age(d: str | None, today: Date) -> int | None:
    try:
        return (today - Date.fromisoformat(d)).days
    except (TypeError, ValueError):
        return None


REPORT_MAX_DAYS = 60  # Charles 2026-12-20: never show a report older than this; newest report listed first


def item_date(item: dict) -> str | None:
    """Newest date in one stored report item (its own date, an AGFC entry, or a Flys & Guides post), yyyy-mm-dd."""
    ds = [item.get("date"), (item.get("post") or {}).get("date")]
    ds += [e.get("date") for e in item.get("entries") or []] + [p.get("date") for p in item.get("posts") or []]
    return max((d for d in ds if isinstance(d, str) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", d)), default=None)


def recent_report(report: dict | None, today: Date, max_days: int = REPORT_MAX_DAYS) -> dict | None:
    """The river report as the apps show it: only reports from the last `max_days` days, newest first.
    Undated pieces are dropped too, since their age can't be shown. Items keep their shape, plus `latest_date`.
    An empty `items` list means no source has a recent report (the apps say so)."""
    if report is None:
        return None

    def fresh(d) -> bool:
        a = _age(d, today)
        return a is not None and -1 <= a <= max_days  # -1: a report dated tomorrow by time-zone skew

    items = []
    for item in report.get("items", []):
        i = dict(item)
        if "entries" in i:
            i["entries"] = sorted((e for e in i["entries"] or [] if fresh(e.get("date"))), key=lambda e: e["date"], reverse=True)
        if "posts" in i:
            i["posts"] = sorted((p for p in i["posts"] or [] if fresh(p.get("date"))), key=lambda p: p["date"], reverse=True)
        if i.get("post") and not fresh(i["post"].get("date")):
            del i["post"]
        if i.get("date") and not fresh(i["date"]):
            continue  # a single-report source (Orvis, Rouse) whose report is stale
        d = item_date(i)
        if not fresh(d):
            continue
        i["latest_date"] = d
        items.append(i)
    items.sort(key=lambda i: i["latest_date"], reverse=True)  # stable: same-day sources keep their listed order
    return {**{k: v for k, v in report.items() if k != "missed"}, "items": items, "max_age_days": max_days}  # `missed` is for the collector


def report_signals(report: dict | None, dam_id: str, today: Date) -> list[dict]:
    """Every dated (fly, source) signal in a stored river report, newest first.
    basis: 'working' (the report says it is catching fish), 'top_pick' (first on a ranked list) or 'named'."""
    out = []
    items = (report or {}).get("items", [])
    orvis_links = {ALIASES.get(k, k): f["orvis_url"] for item in items if item.get("source") == "Orvis fishing report"
                   for f in item.get("flies") or [] if f.get("orvis_url") for k in mentions(f["name"])[:1]}
    for item in items:
        src = item.get("source")
        if src == "Orvis fishing report" and item.get("flies"):
            for i, f in enumerate(item["flies"]):
                key = (mentions(f["name"]) or [f["name"].lower()])[0]
                out.append({"key": key, "name": f["name"], "size": f.get("size"), "color": f.get("color"),
                            "basis": "top_pick" if i == 0 and item.get("ranked", True) else "named",
                            "source": src, "reporter": item.get("reporter"), "date": item.get("date"),
                            "url": item.get("url"), "orvis_url": f.get("orvis_url")})
        for e in item.get("entries", []) or []:
            w = e.get("working") or []
            for f in e.get("flies_and_lures", []):
                out.append({"key": f, "name": display_name(f), "basis": "working" if f in w else "named",
                            "size": (e.get("sizes") or {}).get(f), "source": src, "reporter": e.get("reporter"), "date": e.get("date"), "url": item.get("url")})
                if src == ROUSE_SOURCE and ALIASES.get(f, f) in orvis_links:  # the Orvis page Rouse himself links
                    out[-1]["orvis_url"] = orvis_links[ALIASES.get(f, f)]
        post = item.get("post")
        if post and dam_id in (post.get("rivers") or {}):
            r = post["rivers"][dam_id]
            for f in r.get("flies", []):
                out.append({"key": f, "name": display_name(f), "basis": "working" if f in r.get("working", []) else "named",
                            "size": (r.get("sizes") or {}).get(f), "source": "Flys & Guides fishing report", "reporter": post.get("reporter"),
                            "date": post.get("date"), "url": post.get("url")})
    for s in out:
        s["key"] = ALIASES.get(s["key"], s["key"])
        if s["source"] != "Orvis fishing report":
            s["name"] = display_name(s["key"])
        s["age_days"] = _age(s.get("date"), today)
    seen: dict = {}
    uniq: list[dict] = []
    for s in out:  # one signal per fly per report; the strongest basis wins
        k = (s["key"], s["source"], s.get("date"), s.get("reporter"))
        if k not in seen:
            seen[k] = s
            uniq.append(s)
        elif s["basis"] != "named" and seen[k]["basis"] == "named":
            seen[k]["basis"] = s["basis"]
    out = uniq
    return sorted([s for s in out if s["age_days"] is not None and s["age_days"] >= 0], key=lambda s: s["age_days"])


def _vague(s: dict) -> bool:
    """A bare category. Orvis rows carry the shop's full pattern name ("Rouse's J-Dub Sow Bug" is specific
    even though it matches "sowbug"), so judge those by name; text reports only give us the matched word."""
    if s["source"] != "Orvis fishing report":
        return s["key"] in GENERIC
    n = re.sub(r"[^a-z' ]", "", (s.get("name") or "").lower()).strip()
    return n in GENERIC or n.rstrip("s") in GENERIC


def hot_fly(signals: list[dict]) -> dict | None:
    """The fly a fresh report says is working; else the #1 fly on a fresh ranked list; else nothing.
    Flies win over lures/bait from the same report so fly anglers aren't handed PowerBait."""
    fresh = [s for s in signals if s["age_days"] <= HOT_DAYS]
    for basis in ("working", "top_pick"):
        cand = [s for s in fresh if s["basis"] == basis]
        if not cand:
            continue
        newest = cand[0]["date"]
        same = [s for s in cand if s["date"] == newest and s["source"] == cand[0]["source"]]
        flies = [s for s in same if s["key"] not in LURES] or same
        # A bare category ("worm", "midge", "egg") is too vague to call a hot fly, and "worm" in a dock's
        # report is often bait: skip it and fall back to a named pattern (or the next basis, or nothing).
        flies = [s for s in flies if not _vague(s)]
        if not flies:
            continue
        h = dict(flies[0])
        if basis == "top_pick":  # the next flies on the same ranked list
            flies += [s for s in fresh if s["basis"] == "named" and s["source"] == h["source"] and s["date"] == newest]
        h["also"] = [s["name"] for s in flies[1:4] if not _vague(s)]
        h["kind"] = "lure" if h["key"] in LURES else "fly"
        h["label"] = ("Hot fly" if h["kind"] == "fly" else "What's working") if basis == "working" else "Top pick"
        who = h.get("reporter") or h["source"]
        h["why"] = (f"{who} says it's working" if basis == "working"
                    else f"#1 on {who}'s list of must-have flies")
        return h
    return None


# ---------- "See it": links to a shop's own online store ----------
STREAMERS = {"streamer", "woolly bugger", "leech", "sculpin", "slump buster", "peanut envy", "zonker", "flatliner",
             "double deceiver", "clouser minnow"}
QUERY = {"egg pattern": "egg", "bead rig": "bead", "sowbug": "sowbug", "scud": "scud", "midge": "midge",
         "streamer": "streamer", "blue-winged olive": "bwo", "terrestrial": "beetle", "duracell": "duracell",
         "prince": "prince", "prince nymph": "prince", "hare's ear": "hares ear", "jack daniel's nymph": "jack daniel",
         "woolly bugger": "bugger", "sulphur": "sulphur", "beetle": "beetle", "duracell": "duracell"}


def fly_query(name: str) -> str | None:
    """Search words for one fly list entry: 'Ruby or Root Beer Midge' -> 'ruby midge',
    'Elk Hair Caddis (dry)' -> 'elk hair caddis'. None for lures and bait (fly shops don't sell PowerBait)."""
    n = re.sub(r"\([^)]*\)", "", name).split(":")[0]
    parts = [x.strip() for x in re.split(r"\s+or\s+|/|,", n) if x.strip()]
    if not parts:
        return None
    first = parts[0]
    if len(first.split()) == 1 and len(parts) > 1 and len(parts[-1].split()) >= 2:
        first = f"{first} {parts[-1].split()[-1]}"   # "Ruby or Root Beer Midge" -> "Ruby Midge"
    keys = [ALIASES.get(k, k) for k in mentions(first)]
    if keys:
        return None if keys[0] in LURES else QUERY.get(keys[0], keys[0].replace("'", ""))
    q = re.sub(r"'s\b", "", first.lower())
    q = re.sub(r"[^a-z0-9 -]", "", q)
    q = re.sub(r"\b(\w{3,}[^is\W])s\b", r"\1", q).strip()   # "Streamers" -> "streamer", keep "caddis"
    return q or None


def own_store(src: str | None) -> list[str] | None:
    """Which shops a fly may link to, given where the recommendation came from.
    Rule (Charles, 2026-12-13): a fly from a guide's or shop's report links only to that guide's or shop's own
    store, never to a competitor. Our own general list ('general') may link to any listed shop (None = any).
    Government reports quoting guides (AGFC) and reporters without a listed store get no shop link ([])."""
    if src in (None, "general"):
        return None
    if src.startswith("fg_") or src == "Flys & Guides fishing report":
        return ["flys_and_guides"]
    return []


def see_it(name: str, dam_id: str, shops: list[dict], orvis_url: str | None = None,
           allowed: list[str] | None = None) -> list[dict]:
    """Links to the exact fly on a shop's own store, the river's local shop first.

    Only hand-checked product pages count: data/flies/shops.json "products" maps a fly list entry
    (exact name, case-insensitive) to the shop pages that sell that very pattern. Store searches are never
    used: their top hits are often a different fly (a sowbug search led with an egg). Orvis only when the
    Orvis report itself links that fly's product page. No exact match, no link."""
    out = []
    key = name.strip().lower()
    for shop in sorted(shops, key=lambda s: dam_id not in s.get("local", [])):
        if allowed is not None and shop["id"] not in allowed:
            continue
        for prod in shop.get("products", []):
            if key in [n.lower() for n in prod["for"]]:
                label = shop["name"] + (f" ({prod['fly']})" if prod.get("fly") else "")
                out.append({"shop": label, "url": prod["url"]})
    if orvis_url:
        out.append({"shop": "Orvis", "url": orvis_url})
    return out[:3]
