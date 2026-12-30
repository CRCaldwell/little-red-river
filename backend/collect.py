"""Hourly: archive SWPA schedules, pull recent USACE data and NWS rain, run the forecast,
and write docs/data/<dam>.json for the app.

Usage: python backend/collect.py
"""
from __future__ import annotations

import json
import os
import pickle
import re
import sys
import traceback
import urllib.request
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).parent))
import cwms  # noqa: E402
import demand  # noqa: E402
import model  # noqa: E402
import model_before  # noqa: E402
import net  # noqa: E402
import plan  # noqa: E402
import reports  # noqa: E402
import scorecard  # noqa: E402
import seal  # noqa: E402
import swpa  # noqa: E402
import weather  # noqa: E402
import gauges  # noqa: E402
from release import total_release  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "data"
ARCHIVE = ROOT / "data" / "swpa-archive"
FORECASTS = ROOT / "data" / "forecast-archive"
TZ = model.TZ
UA = cwms.UA


def get(url: str, accept: str = "*/*", within: net.Deadline | None = None) -> bytes:
    return net.fetch(urllib.request.Request(url, headers={"User-Agent": UA, "Accept": accept}), 30, within)


# ---------- what we published last time ----------
FEED = os.environ.get("FEED_URL", "https://data.arkansastailwaters.com/data/").rstrip("/") + "/"


def published(name: str, within: net.Deadline | None = None) -> dict | None:
    """A file of the feed as it is online now, or None unless every part of it arrived (seal.py)."""
    try:
        doc = json.loads(get(FEED + name, within=within), parse_constant=not_json)
        if not isinstance(doc, dict) or doc.get("parts") != seal.size(doc):
            raise ValueError("not whole")
        return doc
    except Exception as e:
        print(f"warn: last published {name}: {type(e).__name__} {e}")
        return None


def carry_over(names: list[str], now: pd.Timestamp, hours: float = 24):
    """Publishing replaces the whole site, so a file this run could not make would vanish, and every phone would then ask the
    agency itself. The last published copy goes out again instead, unchanged and with its own times, so that readers see how old
    it is. Not after a day: by then it is no use."""
    within = net.Deadline("last published files", 60)
    for name in names:
        doc = published(name, within)
        try:
            if doc and pd.Timedelta(0) <= now - pd.Timestamp(doc["generated_at"]) <= pd.Timedelta(hours=hours):
                (OUT / name).parent.mkdir(parents=True, exist_ok=True)
                (OUT / name).write_text(json.dumps(doc, separators=(",", ":"), ensure_ascii=False))
                print(f"warn: {name} is the copy from {doc['generated_at']}")
        except (KeyError, TypeError, ValueError) as e:
            print(f"warn: last published {name}: {type(e).__name__} {e}")


# ---------- files kept in this repository ----------
def not_json(word: str):
    raise ValueError(f"{word} is not JSON")  # Python reads NaN and Infinity, browsers and phones don't


def depth(v) -> int:
    inside = v.values() if isinstance(v, dict) else v if isinstance(v, list) else ()
    return 1 + max(map(depth, inside), default=0)


def kept(path: Path) -> dict | None:
    """A JSON file kept in this repository, or None when it is absent or damaged: one bad file must not stop the rest from
    being published. The apps say so where a part is missing."""
    try:
        doc = json.loads(path.read_text(), parse_constant=not_json) if path.exists() else None
        if doc is not None and not isinstance(doc, dict):
            raise ValueError("not an object")
        if depth(doc) > 40:
            raise ValueError("nested too deep")
        json.dumps(doc, ensure_ascii=False, allow_nan=False).encode()  # half a character can be read, but not published
        return doc
    except (ValueError, OSError, RecursionError) as e:
        print(f"warn: {path.name} can't be read: {e}")
        return None


def without(what: str, make, instead=None):
    """`make()`, or `instead` with a warning when a file it uses lost a part."""
    try:
        return make()
    except Exception as e:
        print(f"warn: {what} left out: {type(e).__name__} {e}")
        return instead


# ---------- SWPA ----------
ISO_TIME = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d(:\d\d(\.\d+)?)?(Z|[+-]\d\d:\d\d)")  # what the apps can read


def archived(path: Path) -> dict | None:
    """One date of the schedule archive, or None when it is absent or damaged."""
    rec = kept(path)
    if rec is None:
        return None
    ours = {d["swpa_code"] for d in json.loads((ROOT / "backend" / "dams.json").read_text())["dams"]}  # a pump-back dam elsewhere may be below 0
    try:
        if rec["date"] != path.stem or not isinstance(rec["weekday"], str) or not isinstance(rec["versions"], list):
            raise ValueError("wrong date, weekday or versions")
        for v in rec["versions"]:
            if not v["projects"] or not ISO_TIME.fullmatch(v["fetched_at"]) or pd.isna(pd.Timestamp(v["fetched_at"])):
                raise ValueError("no schedule or no time")
            if not all(len(h) == 24 and all(type(x) in (int, float) and (0 if code in ours else -10_000) <= x <= 10_000 for x in h) for code, h in v["projects"].items()):
                raise ValueError("a schedule without 24 hours")
        return rec
    except (KeyError, TypeError, ValueError, AttributeError) as e:
        print(f"warn: {path.name} is damaged: {type(e).__name__} {e}")
        return None


def last_checks(url: str | None = None) -> dict:
    """The feed we published last time: {"checked_at": {date: time}, "pages": {...}}. It is the only place that remembers
    when an unchanged schedule was last confirmed (the archive only gets a line when SWPA changes something)."""
    try:
        doc = json.loads(get(url or FEED + "swpa.json", within=net.Deadline("last published schedules", 45)))
        return doc if isinstance(doc, dict) else {}
    except Exception as e:
        print(f"warn: last published schedule check: {e}")
        return {}


def checked_at(rec: dict, prior: dict, now: pd.Timestamp) -> str:
    """When this schedule was last confirmed on SWPA's site, for one that couldn't be read this time. Never later than
    we can prove: the published time counts only if it was for this same schedule."""
    v = rec["versions"][-1]
    times = [pd.Timestamp(v["fetched_at"])]
    try:
        if prior["pages"][rec["date"]] == v["projects"]:
            t = pd.Timestamp(prior["checked_at"][rec["date"]])
            if t <= now:
                times.append(t)
    except (KeyError, TypeError, ValueError):
        pass
    return max(times).isoformat(timespec="seconds")


def archive_swpa(now: pd.Timestamp) -> dict:
    """Fetch all 7 weekday pages; store each distinct version per date. Returns {date: latest schedule}, each with
    `checked_at`: when SWPA's page last showed this schedule (S-07)."""
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    latest, missed = {}, {}
    within, first = net.Deadline("SWPA", 90), now.tz_convert(TZ).dayofweek
    for day in swpa.DAY_FILES[first:] + swpa.DAY_FILES[:first]:  # today's page first, in case time runs out
        try:
            s = swpa.parse(get(swpa.URL.format(day=day), within=within).decode("utf-8", "replace"))
        except Exception as e:
            print(f"warn: swpa {day}: {e}")
            continue
        f = ARCHIVE / f"{s['date']}.json"
        rec = archived(f) or {"date": s["date"], "weekday": s["weekday"], "versions": []}
        if not rec["versions"] or rec["versions"][-1]["projects"] != s["projects"]:
            rec["versions"].append({"fetched_at": now.isoformat(timespec="seconds"), "projects": s["projects"]})
            if not f.exists() or archived(f):  # a damaged file is left for a person to repair
                json.dump(rec, open(f, "w"), separators=(",", ":"))
        latest[s["date"]] = dict(rec, checked_at=now.isoformat(timespec="seconds"))  # not archived: it changes every run
    # also include archived dates from the last 14 days that are no longer on SWPA's site
    for f in sorted(ARCHIVE.glob("*.json"))[-21:]:
        rec = archived(f)
        if not rec:
            continue
        missed.setdefault(rec["date"], rec)
    missed = {d: r for d, r in missed.items() if d not in latest and r["versions"]}
    today = now.tz_convert(TZ).strftime("%Y-%m-%d")
    prior = last_checks() if any(d >= today for d in missed) else {}  # days already over can't change any more
    for d, r in missed.items():
        latest[d] = dict(r, checked_at=checked_at(r, prior, now))
    return latest


# ---------- NWS ----------
def nws_rain(lat: float, lon: float, within: net.Deadline | None = None, now: pd.Timestamp | None = None) -> list[dict]:
    """Daily forecast rain (inches) and chance, from the NWS gridpoint forecast. A day is given only when the forecast has a figure
    for each of its hours, for both; for today, each hour still to come. An hour without one is not an hour without rain."""
    try:
        pt = json.loads(get(f"https://api.weather.gov/points/{lat},{lon}", "application/geo+json", within))
        grid = json.loads(get(pt["properties"]["forecastGridData"], "application/geo+json", within))["properties"]
    except Exception as e:
        print(f"warn: nws: {e}")
        return []

    def expand(prop):
        out = {}
        for v in (grid.get(prop) or {}).get("values") or []:
            if not isinstance(v["value"], (int, float)):
                continue
            start, dur = v["validTime"].split("/")
            t0 = pd.Timestamp(start).tz_convert(TZ)
            hrs = max(1, int(pd.Timedelta(_iso_dur(dur)).total_seconds() // 3600))
            for k in range(hrs):
                out[t0 + pd.Timedelta(hours=k)] = (v["value"], hrs)
        return out

    qpf = expand("quantitativePrecipitation")  # mm over the period
    pop = expand("probabilityOfPrecipitation")
    this = (now if now is not None else pd.Timestamp.now(tz="UTC")).tz_convert(TZ).floor("h")
    out = []
    for k in range(10):
        day = this.normalize() + pd.DateOffset(days=k)
        hours = [t for t in pd.date_range(day, day + pd.DateOffset(days=1), freq="h", inclusive="left") if t >= this]
        if all(t in qpf and t in pop for t in hours):
            out.append({"date": str(day.date()), "rain_in": round(sum(qpf[t][0] / 25.4 / qpf[t][1] for t in hours), 2), "pop": max(int(pop[t][0]) for t in hours)})
    return out


def _iso_dur(d: str) -> str:
    m = re.fullmatch(r"P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?", d)
    days, hours, mins = (int(x) if x else 0 for x in m.groups())
    return f"{days * 24 + hours}h{mins}m"


# ---------- river reports (looked for once a day, before people go fishing) ----------
REPORTS = ROOT / "data" / "reports"
REPORTS_HOUR = 4  # Central
REPORTS_RETRY = pd.Timedelta(hours=2)  # for a source that could not be read


def reports_due(now: pd.Timestamp) -> pd.Timestamp:
    """The latest 4 AM Central. By the clock, not 24 hours after the last check, which would come later every day."""
    local = now.tz_convert(TZ)
    today = local.normalize().replace(hour=REPORTS_HOUR)
    return today if local >= today else (local.normalize() - pd.DateOffset(days=1)).replace(hour=REPORTS_HOUR)


def river_report(dam_id: str, now: pd.Timestamp, agfc_page: dict) -> dict | None:
    """Every source once a day. One that could not be read keeps its last report, is named in `missed`, and is the only one
    asked again two hours later."""
    REPORTS.mkdir(parents=True, exist_ok=True)
    f = REPORTS / f"{dam_id}.json"
    old = without(f"last report {dam_id}", lambda: {**o, "items": list(o["items"]), "missed": [str(s) for s in o.get("missed") or []],
                                                    "checked_at": pd.Timestamp(o["checked_at"]).tz_convert("UTC").isoformat()} if (o := kept(f)) else None)
    if old and not pd.Timedelta(0) <= now - pd.Timestamp(old["checked_at"]):
        print(f"warn: last report {dam_id} says it was checked in the future: looked for again")
        old = None
    only = None  # every source
    if old and pd.Timestamp(old["checked_at"]) >= reports_due(now):
        if not old["missed"] or now - pd.Timestamp(old["checked_at"]) < REPORTS_RETRY:
            return old
        only = old["missed"]
    last = {i["source"]: i for i in old["items"] if isinstance(i, dict) and "source" in i} if old else {}
    missed: list[str] = []
    within = agfc_page.setdefault("within", net.Deadline("fishing reports", 120))  # one limit for all rivers together

    def page(url: str) -> str:
        return get(url, within=within).decode("utf-8", "replace")

    def rouse():
        r = reports.parse_rouse(page(reports.ROUSE), dam_id)
        if not r and dam_id == "greers_ferry":  # he always has a Little Red post: none parsed means the page changed
            raise ValueError(f"no report parsed from {reports.ROUSE}")
        return r

    def orvis():
        o = reports.parse_orvis(page(reports.ORVIS[dam_id]), reports.ORVIS[dam_id])
        if not o:
            raise ValueError("no report parsed")
        return o

    def agfc():
        if "error" in agfc_page:  # one failed read counts for every river of this run
            raise ValueError(agfc_page["error"])
        if "html" not in agfc_page:
            try:
                url = reports.agfc_latest_url(page(reports.AGFC_INDEX))
                if not url:
                    raise ValueError("no weekly report listed")
                agfc_page.update(url=url, html=page(url))
            except Exception as e:
                agfc_page["error"] = str(e)
                raise
        return reports.parse_agfc(agfc_page["html"], agfc_page["url"], dam_id)

    def flys_and_guides():
        posts = reports.parse_flys_and_guides(page(reports.FLYS_AND_GUIDES))
        if not posts:
            raise ValueError("no posts parsed")
        fg = {"source": FG, "url": reports.FLYS_AND_GUIDES, "posts": posts}
        parsed, failed = [], None  # the newest full report: date, author and which flies are working, per river
        for post in posts[:3]:  # the page doesn't list posts newest-first, so read a few and keep the newest
            try:
                pp = reports.parse_flys_and_guides_post(page(post["url"]), post["url"])
                if pp:
                    parsed.append(pp)
            except Exception as e:
                print(f"warn: flys&guides post: {e}")
                failed = e
        if failed and not parsed:
            raise failed
        if failed:
            missed.append(FG)  # what was read is used, and the rest is asked for again
        dated = {pp["url"]: pp["date"] for pp in parsed}
        for post in posts:  # so the apps can list them newest first and drop old ones
            if post["url"] in dated:
                post["date"] = dated[post["url"]]
        if parsed:
            fg["post"] = max(parsed, key=lambda pp: pp["date"])
        return fg

    FG = "Flys & Guides quick reports"
    sources = [("AGFC weekly fishing report", agfc)]
    if dam_id in reports.ORVIS:
        sources.insert(0, ("Orvis fishing report", orvis))
    if dam_id in reports.ROUSE_RIVERS:  # the guide's own site: richest report, listed first when it has one
        sources.insert(0, (reports.ROUSE_SOURCE, rouse))
    if dam_id in ("bull_shoals", "norfork"):
        sources.append((FG, flys_and_guides))

    items = []
    for name, read in sources:
        item = last.get(name)
        if only is None or name in only:
            try:
                item = read()
            except Exception as e:
                print(f"warn: {name} {dam_id}: {e}")
                missed.append(name)
        if item:
            items.append(item)
    if not items:
        return old  # nothing read and nothing kept: the next run tries again
    out = {"checked_at": now.isoformat(timespec="seconds"), "items": items, **({"missed": missed} if missed else {})}
    json.dump(out, open(f, "w"), indent=1)  # once a day, and after a retry
    return out


# ---------- flies ----------
def _shops() -> list[dict]:
    f = ROOT / "data" / "flies" / "shops.json"
    return (kept(f) or {}).get("shops") or []


def fly_report(dam_id: str, now: pd.Timestamp, river: dict | None = None) -> dict | None:
    """Current season's fly list from data/flies/<dam>.json (reviewed by hand), plus what fresh reports add:
    a hot fly (hidden when no report is recent), which listed flies recent reports also name, flies reports
    name that aren't on the list, and "See it" links to fly shops' own online stores."""
    f = ROOT / "data" / "flies" / f"{dam_id}.json"
    d = kept(f)
    if not d:
        return None
    month = now.tz_convert(TZ).month
    season = next((s for s in d["seasons"] if month in s["months"]), None)
    if season is None:
        return None
    shops = _shops()
    today = now.tz_convert(TZ).date()
    signals = reports.report_signals(river, dam_id, today)
    recent = [s for s in signals if s["age_days"] <= reports.RECENT_DAYS]
    matched: set[str] = set()

    def enrich(items: list[dict]) -> list[dict]:
        out = []
        for i in items:
            i = dict(i)
            keys = {reports.ALIASES.get(k, k) for k in reports.mentions(i["name"])}
            hit = next((s for s in recent if s["key"] in keys), None)
            matched.update(k for k in keys if any(s["key"] == k for s in recent))
            if hit:
                i["in_reports"] = {"source": hit.get("reporter") or hit["source"], "date": hit["date"], "url": hit.get("url")}
            links = reports.see_it(i["name"], dam_id, shops, allowed=reports.own_store(i.get("src")))
            if links:
                i["see_it"] = links
            out.append(i)
        return out

    low, gen, spin = (enrich(season.get(k, [])) for k in ("low_water", "generation", "spin"))
    also, seen = [], set()
    for s in recent:
        if s["key"] in matched or s["key"] in seen or s["key"] in reports.GENERIC:
            continue
        seen.add(s["key"])
        also.append({"name": s["name"], "size": s.get("size"), "source": s.get("reporter") or s["source"],
                     "date": s["date"], "url": s.get("url"),
                     "see_it": reports.see_it(s["name"], dam_id, shops, s.get("orvis_url"), reports.own_store(s["source"]))})
    h = reports.hot_fly(signals)
    hot = None
    if h:
        hot = {k: h.get(k) for k in ("name", "size", "color", "label", "kind", "why", "also", "source", "reporter", "date", "url")}
        hot["see_it"] = reports.see_it(h["name"], dam_id, shops, h.get("orvis_url"), reports.own_store(h["source"]))
    srcs = d.get("sources", {})
    used = {i["src"] for k in ("low_water", "generation", "spin") for i in season.get(k, [])}
    top = [{"name": i["name"] + (f" #{i['size']}" if i.get("size") and not i["size"].endswith("oz") else (f" {i['size']}" if i.get("size") else "")),
            "note": i.get("note", "")} for i in season.get("low_water", [])[:4]]
    return {"season": season["label"], "summary": season["summary"], "low_water": low, "generation": gen, "spin": spin,
            "hot_fly": hot, "also_reported": also[:6],
            "sources": [dict(srcs[k], id=k) for k in sorted(used) if k in srcs],
            "regulations_note": d.get("regulations_note"), "updated": d.get("updated"), "top": top}


# ---------- regulations & research (hand-curated, reviewed on a schedule) ----------
def whole_rules(d: dict) -> bool:
    """The same demands as `rules` in docs/app/js/check.js: a summary, and sections that each have a name and at least one rule."""
    def text(s) -> bool:
        return isinstance(s, str) and bool(s.strip())
    parts = d.get("sections")
    return text(d.get("summary")) and isinstance(parts, list) and bool(parts) and all(
        isinstance(s, dict) and text(s.get("name")) and isinstance(s.get("rules"), list) and bool(s["rules"]) and all(map(text, s["rules"])) for s in parts)


def curated(kind: str, dam_id: str) -> dict | None:
    """data/<kind>/<dam>.json, minus the internal 'watch' list."""
    f = ROOT / "data" / kind / f"{dam_id}.json"
    d = kept(f)
    if not d:
        return None
    d.pop("watch", None)
    if kind == "regulations" and not whole_rules(d):  # the apps would refuse the file they are in; without rules they point to AGFC
        print(f"warn: regulations {dam_id} lost a part and are left out")
        return None
    return d


# ---------- per dam ----------
USACE_ARCHIVE = ROOT / "data" / "usace-forecast-archive"


def archive_usace_forecast(dam: dict, fD: pd.Series, now: pd.Timestamp) -> list[dict]:
    """The Corps' daily release forecast (cfs, ~5 days ahead). CWMS overwrites it daily, so keep each
    day's issue (one file per dam per month) to measure later how good a 2-5 day issue is."""
    today = now.tz_convert(TZ).normalize()
    fut = fD[fD.index >= today].dropna()
    rows = [{"date": str(t.date()), "release_cfs": round(float(v)),
             "approx_unit_hours": round(float(v) * 24 / dam["unit_cfs"], 1)} for t, v in fut.items()]
    if rows:
        USACE_ARCHIVE.mkdir(parents=True, exist_ok=True)
        f = USACE_ARCHIVE / f"{dam['id']}-{today:%Y-%m}.json"
        arc = kept(f) if f.exists() else {}
        key = str(today.date())
        if arc is not None and key not in arc:  # first issue seen each day; a damaged file is left for a person to repair
            arc[key] = {"fetched_at": now.isoformat(timespec="minutes"), "forecast": {r["date"]: r["release_cfs"] for r in rows}}
            json.dump(arc, open(f, "w"), indent=0, sort_keys=True)
    return rows


def _hourly_list(s: pd.Series, shift_end_stamp=False, nd=1):
    s = s.copy()
    if shift_end_stamp:
        s.index = s.index - pd.Timedelta(hours=1)
    s.index = s.index.floor("h").tz_convert(TZ)
    s = s[~s.index.duplicated(keep="last")]
    return {t: (None if pd.isna(v) else round(float(v), nd)) for t, v in s.items()}


def metered(gen: dict, date: str) -> list[float | None]:
    """The metered MWh of one day by clock hour (hour h = h:00 to h+1:00), to stand beside SWPA's 24 scheduled hours. The clock
    skips 2 AM on one day a year, which stays unknown, and repeats 1 AM on another, where the larger of the two readings counts."""
    out: list[float | None] = [None] * 24
    for t in pd.date_range(date, pd.Timestamp(date) + pd.Timedelta(days=1), freq="h", tz=TZ, inclusive="left"):
        v = gen.get(t)
        if v is not None:
            out[t.hour] = v if out[t.hour] is None else max(out[t.hour], v)
    return out


def metered_hours(gen: pd.Series) -> pd.Series:
    """The Corps' hourly generation by the hour's start, Central: they stamp the end."""
    H = gen.tz_convert(TZ)
    H.index = H.index - pd.Timedelta(hours=1)
    return H[~H.index.duplicated()].sort_index()


def _release(h, out: dict, plant: dict, spill: dict) -> tuple[float | None, str | None]:
    """(Total release for hour h, where it came from). See release.py."""
    return total_release(out.get(h), plant.get(h), spill.get(h)) if h is not None else (None, None)


OBSERVED = {"gen": "gen_mwh", "plant": "turbine_cfs", "spill": "spill_cfs", "out": "release_cfs", "elev": "lake_ft", "tw": "tailwater_ft"}


def corps(dams: list[dict], now: pd.Timestamp) -> dict[str, dict]:
    """The Corps' series for every dam: {dam id: {key: series, or None when it could not be read}}. For an observed series that
    failed, the readings we published last time are used: they are the Corps' own, each with its own hour."""
    begin, wanted = now - pd.Timedelta(days=45), {}
    for d in dams:
        wanted |= {(d["id"], k): (d["cwms_prefix"], k, begin, now) for k in (*OBSERVED, "precip", "inflow")}
        wanted[d["id"], "fcout"] = (d["cwms_prefix"], "fcout", now - pd.Timedelta(days=3), now + pd.Timedelta(days=10))
    got = cwms.live(wanted, net.Deadline("Corps readings", 240))
    out, within = {}, net.Deadline("last published readings", 60)
    for d in dams:
        raw = {k: got[d["id"], k] for k in (*OBSERVED, "precip", "inflow", "fcout")}
        lost = [k for k in OBSERVED if raw[k] is None]
        if lost and (doc := published(f"{d['id']}.json", within)):
            raw |= {k: without(f"last {k} of {d['id']}", lambda: last_readings(doc, d["id"], k, now)) for k in lost}
        out[d["id"]] = raw
    return out


def last_readings(doc: dict, dam_id: str, key: str, now: pd.Timestamp) -> pd.Series:
    """One series out of a published river file, stamped the way the Corps stamps it."""
    if doc["dam"]["id"] != dam_id:
        raise ValueError("the file of another river")
    at = doc["hourly"]["columns"].index(OBSERVED[key])
    ended = pd.Timedelta(hours=0 if key in ("elev", "tw") else 1)  # flows and generation carry the hour's end, levels its start
    vals = {pd.Timestamp(r[0]).tz_convert("UTC") + ended: r[at] for r in doc["hourly"]["rows"] if r[at] is not None}
    s = pd.Series(vals, index=pd.DatetimeIndex(list(vals), tz="UTC"), dtype=float).sort_index()
    return s[s.index <= now]


def build(dam: dict, sched: dict, now: pd.Timestamp, read: dict, agfc_page: dict | None = None, nws: net.Deadline | None = None) -> dict:
    """The river's file. `read` = its series from corps()."""
    nothing = pd.Series(dtype=float, index=pd.DatetimeIndex([], tz="UTC"))
    raw = {k: nothing if v is None else v for k, v in read.items()}
    fD = model.usace_forecast(read["fcout"])
    usace_fc = archive_usace_forecast(dam, fD, now)

    gen = _hourly_list(raw["gen"], shift_end_stamp=True)
    plant = _hourly_list(raw["plant"], shift_end_stamp=True, nd=0)
    spill = _hourly_list(raw["spill"], shift_end_stamp=True, nd=0)
    out = _hourly_list(raw["out"], shift_end_stamp=True, nd=0)
    elev = _hourly_list(raw["elev"], nd=2)
    tw = _hourly_list(raw["tw"], nd=2)

    hours = sorted(set(gen) | set(elev))
    hours = [h for h in hours if h >= (now - pd.Timedelta(days=30)).tz_convert(TZ)]
    rows = [[h.isoformat(), gen.get(h), plant.get(h), spill.get(h), out.get(h), elev.get(h), tw.get(h)] for h in hours]

    def last(d):
        for h in sorted(d, reverse=True):
            if d[h] is not None:
                return h, d[h]
        return None, None

    tg, g = last(gen)
    te, e = last(elev)
    ttw = last(tw)
    release, release_source = _release(tg, out, plant, spill)
    current = {
        "hour_start": tg.isoformat() if tg is not None else None,
        "gen_mwh": g,
        "units_equiv": round(g / dam["unit_mw"], 2) if g is not None else None,
        "turbine_cfs": plant.get(tg) if tg is not None else None,
        "spill_cfs": spill.get(tg) if tg is not None else None,
        "release_cfs": release,
        "release_source": release_source,  # "reported" by the Corps, "calculated" (turbine + spillway), or null
        "lake_ft": e,
        "lake_at": te.isoformat() if te is not None else None,
        "tailwater_ft": ttw[1],
        "tailwater_at": ttw[0].isoformat() if ttw[0] is not None else None,  # each level says when it was measured
        "lake_vs_top_conservation_ft": round(e - dam["top_conservation_ft"], 2) if e is not None and dam.get("top_conservation_ft") else None,
    }

    # schedule vs actual, last 14 days + today
    code = dam["swpa_code"]
    schedule = []
    for date, rec in sorted(sched.items()):
        v = rec["versions"][-1]["projects"].get(code)
        if v is None:
            continue
        actual = metered(gen, date)
        schedule.append({"date": date, "weekday": rec["weekday"], "scheduled_mw": v,
                         "scheduled_mwh": int(sum(v)), "actual_mwh": actual,
                         "versions": len(rec["versions"]), "fetched_at": rec["versions"][-1]["fetched_at"], "checked_at": rec["checked_at"]})
    schedule = schedule[-15:]

    # forecast
    forecast, fmeta = [], None
    mp = ROOT / "backend" / "models" / f"{dam['id']}.pkl"
    if mp.exists():
        try:
            m = pickle.loads(mp.read_bytes())
            # The model can do without the rain and the inflow (see model.late_inputs), but not without one of these.
            if gone := [k for k in ("gen", "elev") if raw[k].empty]:
                raise ValueError(f"no {', '.join(gone)}")
            # Kept from an earlier run for a day: a forecast made from it now would look new.
            if raw["gen"].index.max() < now - pd.Timedelta(hours=24):
                raise ValueError("the newest generation reading is over a day old")
            today = now.tz_convert(TZ).normalize()
            hist = raw["gen"][raw["gen"].index >= now - pd.Timedelta(days=40)]
            fr = model.frames(hist, raw["elev"], raw["precip"], raw["inflow"], today=today)
            alone = model.predict(m, fr, today) if m.get("version") == model.VERSION else model_before.forecast(m, fr, today, dam)
            forecast = plan.apply(alone, sched, dam, m.get("plan"), now)
            fmeta = {"trained_through": m["trained_through"], "units_method":
                     "Unit-equivalents (hourly MWh / one unit's MW, rounded). A day with a posted SWPA schedule shows that schedule; any other day blends a model with yesterday's amounts."}
            without(f"forecast record {dam['id']}", lambda: scorecard.keep(FORECASTS, dam["id"], now, forecast, alone, metered_hours(raw["gen"])))
        except Exception as e:
            print(f"warn: forecast {dam['id']}: {e}")
        bt = OUT / f"{dam['id']}_backtest.json"
        if fmeta and (tested := kept(bt)):
            fmeta["backtest"] = tested
        if fmeta and (record := without(f"forecast record {dam['id']}", lambda: scorecard.summary(FORECASTS, dam["id"]))):
            fmeta["record"] = record

    river = without(f"river report {dam['id']}", lambda: river_report(dam["id"], now, agfc_page if agfc_page is not None else {}))
    flies = without(f"flies {dam['id']}", lambda: fly_report(dam["id"], now, river)) or without(f"flies {dam['id']}", lambda: fly_report(dam["id"], now))
    return {
        "schema": 1,
        "generated_at": now.isoformat(timespec="seconds"),
        "dam": {k: dam[k] for k in ("id", "name", "river", "swpa_code", "units", "unit_mw", "unit_cfs", "top_conservation_ft", "top_flood_ft", "lat", "lon")},
        "current": current,
        "schedule": schedule,
        "forecast": forecast,
        "forecast_meta": fmeta,
        "usace_release_forecast": usace_fc,
        "rain_forecast": without(f"rain {dam['id']}", lambda: nws_rain(dam["lat"], dam["lon"], nws, now), []),
        "fly_report": flies,
        "river_report": without(f"river report {dam['id']}", lambda: reports.recent_report(river, now.tz_convert(TZ).date())),  # last 60 days, newest first
        "flies": (flies or {}).get("top", []),
        "regulations": curated("regulations", dam["id"]),
        "research": curated("research", dam["id"]),
        "hourly": {"columns": ["hour_start", "gen_mwh", "turbine_cfs", "spill_cfs", "release_cfs", "lake_ft", "tailwater_ft"], "rows": rows},
        "sources": {
            "schedule": "Southwestern Power Administration, energy.gov/swpa (archived hourly by this project)",
            "observed": "U.S. Army Corps of Engineers, Little Rock District, CWMS Data API",
            "rain": "National Weather Service, api.weather.gov",
            "usace_release_forecast": "U.S. Army Corps of Engineers daily release forecast (CWMS), as published",
        },
    }


def publish(kind: str, name: str, data: dict, now: pd.Timestamp):
    """Writes one of the supporting files with the time it was published. The apps never let a file without that time, or an
    older one, take the place of the copy they have saved."""
    (OUT / kind).mkdir(parents=True, exist_ok=True)
    (OUT / kind / name).write_text(json.dumps({**data, "generated_at": now.isoformat(timespec="seconds")}, separators=(",", ":"), ensure_ascii=False))


def river_map(mp: dict, river_id: str, dams: set[str]) -> dict:
    """A river map ready to publish: `areas` (special regulations) and `closures` (closed water) are always there, as an empty
    list for a river that has none. A dam always has both, so a map that lost them is refused (the apps refuse it too)."""
    for ok, what in [(mp.get("id") == river_id, "wrong id"), (len(mp.get("riverLine", [])) > 10, "no river line"), (mp.get("points"), "no points"),
                     (river_id not in dams or (mp.get("areas") and mp.get("closures")), "regulation areas or closures missing")]:
        if not ok:
            raise ValueError(what)
    return {**mp, **{k: mp.get(k) or [] for k in ("areas", "closures")}}


def main():
    now = pd.Timestamp.now(tz="UTC").floor("min")
    dams = [d for d in json.load(open(ROOT / "backend" / "dams.json"))["dams"] if d["enabled"]]
    sched = archive_swpa(now)
    without("temperatures for the forecast", lambda: demand.archive(now))
    OUT.mkdir(parents=True, exist_ok=True)
    index = []
    agfc_page: dict = {}  # fetched once per run, shared by all dams
    # Regulations/research for every river, including dams whose live feed isn't enabled yet.
    for d in json.load(open(ROOT / "backend" / "dams.json"))["dams"]:
        publish("fishing", f"{d['id']}.json", {"dam": {"id": d["id"], "name": d["name"], "river": d["river"]},
                "regulations": curated("regulations", d["id"]), "research": curated("research", d["id"])}, now)
    # Files kept by hand or built by tools/: the guides & lodges directory; "know before you go" (emergency contacts, safety, rise
    # times and flow notes); hatch calendars and water-temperature normals, which the Apple apps also bundle. Published here so
    # changes go live without an app update.
    for kind in ("guides", "local", "hatches", "water_temp"):
        for g in sorted((ROOT / "data" / kind).glob("*.json")):
            if g.name == "directory.json":
                continue
            try:
                publish(kind, g.name, kept(g), now)
            except Exception as e:
                print(f"warn: {kind} {g.name}: {e}")
    # River maps (built geometry + points from data/maps via tools/sync_map_points.py). The apps prefer this copy
    # over their bundled one, so access points, docks and notes go live without an app update.
    with_dam = {d["id"] for d in dams}
    for m in sorted((ROOT / "data" / "rivermaps").glob("*.json")):
        try:
            publish("maps", m.name, river_map(kept(m), m.stem, with_dam), now)
        except Exception as e:
            print(f"warn: map {m.name} not published: {e}")
    # Every SWPA page we hold (all dams, latest version per date), so phones read SWPA from here and only go to
    # energy.gov themselves if this copy is stale. Same shape as the apps' own page reader: {date: {code: [24 MW]}}.
    cutoff = (now.tz_convert(TZ) - pd.Timedelta(days=14)).strftime("%Y-%m-%d")
    json.dump({"generated_at": now.isoformat(timespec="seconds"),
               "fetched_at": {d: r["versions"][-1]["fetched_at"] for d, r in sorted(sched.items()) if d >= cutoff and r["versions"]},
               "checked_at": {d: r["checked_at"] for d, r in sorted(sched.items()) if d >= cutoff and r["versions"]},
               "pages": {d: r["versions"][-1]["projects"] for d, r in sorted(sched.items()) if d >= cutoff and r["versions"]}},
              open(OUT / "swpa.json", "w"), separators=(",", ":"))
    # Weather per river from NWS, fetched once here for every user instead of by each phone (alerts stay live).
    got = without("weather", lambda: weather.publish(ROOT / "data" / "rivermaps", OUT / "weather"), [])
    print("weather:", ", ".join(got) or "none")
    missed = [f"weather/{m.name}" for m in sorted((ROOT / "data" / "rivermaps").glob("*.json")) if m.stem not in got]
    got = without("gauges", lambda: gauges.publish(ROOT, OUT / "gauges"), [])
    print("gauges:", ", ".join(got) or "none")
    missed += [f"gauges/{g}.json" for g in gauges.sites(ROOT) if g not in got]
    # Trout waters with no SWPA schedule (Ouachita, Spring River): curated data only.
    tw_path = ROOT / "data" / "trout_waters.json"
    listed = ("id", "name", "subtitle", "kind", "season", "lat", "lon")
    trout_waters = without("trout waters", lambda: [dict(w, **{k: w[k] for k in listed}) for w in (kept(tw_path) or {})["waters"]])
    for w in trout_waters or []:
        mp = ROOT / "data" / "maps" / f"{w['id']}.json"
        if mp.exists() and not kept(mp):
            continue  # its phone numbers and gauges would be gone without a word: the apps keep the copy they have
        without(f"fishing {w['id']}", lambda: publish("fishing", f"{w['id']}.json", {"water": w, "regulations": curated("regulations", w["id"]),
                                                                                    "map": kept(mp)}, now))
    readings, nws = corps(dams, now), net.Deadline("NWS rain", 60)
    for dam in dams:
        index.append({"id": dam["id"], "name": dam["name"], "river": dam["river"]})
        name = f"{dam['id']}.json"
        try:  # one river that can't be put together must not hold back the other three
            doc = build(dam, sched, now, readings[dam["id"]], agfc_page, nws)
            whole = json.dumps(doc, separators=(",", ":"), allow_nan=False)
        except Exception:
            traceback.print_exc()
            print(f"::warning::{name} could not be made")
            missed.insert(0, name)
            continue
        (OUT / name).write_text(whole)
        c = doc["current"]
        print(dam["id"], c["hour_start"], c["gen_mwh"], c["lake_ft"], "forecast days", len(doc["forecast"]))
    # The yearly charts are only made by train.py, once a week.
    carry_over(missed, now)
    carry_over([f"{d['id']}_history.json" for d in dams if not (OUT / f"{d['id']}_history.json").exists()], now, hours=60 * 24)
    if trout_waters:  # a list that lost a river must not take the place of the whole one the apps have
        json.dump({"generated_at": now.isoformat(timespec="seconds"), "dams": index,
                   "trout_waters": [{k: w[k] for k in listed} for w in trout_waters]}, open(OUT / "index.json", "w"), indent=1)
    seal.seal_folder(OUT)


if __name__ == "__main__":
    main()
