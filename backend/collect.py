"""Hourly: archive SWPA schedules, pull recent USACE data and NWS rain, run the forecast,
and write docs/data/<dam>.json for the app.

Usage: python backend/collect.py
"""
from __future__ import annotations

import json
import hashlib
import pickle
import re
import sys
import urllib.request
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).parent))
import cwms  # noqa: E402
import model  # noqa: E402
import reports  # noqa: E402
import swpa  # noqa: E402
import weather  # noqa: E402
import gauges  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "data"
ARCHIVE = ROOT / "data" / "swpa-archive"
TZ = model.TZ
UA = cwms.UA


def get(url: str, accept: str = "*/*") -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": accept})
    return urllib.request.urlopen(req, timeout=60).read()


# ---------- SWPA ----------
def archive_swpa(now: pd.Timestamp) -> dict:
    """Fetch all 7 weekday pages; store each distinct version per date. Returns {date: latest schedule}."""
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    latest = {}
    for day in swpa.DAY_FILES:
        try:
            s = swpa.parse(get(swpa.URL.format(day=day)).decode("utf-8", "replace"))
        except Exception as e:
            print(f"warn: swpa {day}: {e}")
            continue
        f = ARCHIVE / f"{s['date']}.json"
        rec = json.load(open(f)) if f.exists() else {"date": s["date"], "weekday": s["weekday"], "versions": []}
        if not rec["versions"] or rec["versions"][-1]["projects"] != s["projects"]:
            rec["versions"].append({"fetched_at": now.isoformat(timespec="seconds"), "projects": s["projects"]})
            json.dump(rec, open(f, "w"), separators=(",", ":"))
        latest[s["date"]] = rec
    # also include archived dates from the last 14 days that are no longer on SWPA's site
    for f in sorted(ARCHIVE.glob("*.json"))[-21:]:
        rec = json.load(open(f))
        latest.setdefault(rec["date"], rec)
    return latest


# ---------- NWS ----------
def nws_rain(lat: float, lon: float) -> list[dict]:
    """Daily forecast rain (inches) and chance, from the NWS gridpoint forecast."""
    try:
        pt = json.loads(get(f"https://api.weather.gov/points/{lat},{lon}", "application/geo+json"))
        grid = json.loads(get(pt["properties"]["forecastGridData"], "application/geo+json"))["properties"]
    except Exception as e:
        print(f"warn: nws: {e}")
        return []

    def expand(prop):
        out = {}
        for v in grid.get(prop, {}).get("values", []):
            start, dur = v["validTime"].split("/")
            t0 = pd.Timestamp(start).tz_convert(TZ)
            hrs = max(1, int(pd.Timedelta(_iso_dur(dur)).total_seconds() // 3600))
            for k in range(hrs):
                out[t0 + pd.Timedelta(hours=k)] = (v["value"], hrs)
        return out

    qpf = expand("quantitativePrecipitation")  # mm over the period
    pop = expand("probabilityOfPrecipitation")
    days = {}
    for t, (mm, hrs) in qpf.items():
        d = str(t.date())
        days.setdefault(d, {"date": d, "rain_in": 0.0, "pop": 0})
        days[d]["rain_in"] += (mm or 0) / 25.4 / hrs
    for t, (p, _) in pop.items():
        d = str(t.date())
        if d in days:
            days[d]["pop"] = max(days[d]["pop"], int(p or 0))
    out = sorted(days.values(), key=lambda x: x["date"])
    for d in out:
        d["rain_in"] = round(d["rain_in"], 2)
    return out


def _iso_dur(d: str) -> str:
    m = re.fullmatch(r"P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?", d)
    days, hours, mins = (int(x) if x else 0 for x in m.groups())
    return f"{days * 24 + hours}h{mins}m"


# ---------- river reports (refreshed at most twice a day) ----------
REPORTS = ROOT / "data" / "reports"


def river_report(dam_id: str, now: pd.Timestamp, agfc_page: dict) -> dict | None:
    REPORTS.mkdir(parents=True, exist_ok=True)
    f = REPORTS / f"{dam_id}.json"
    old = json.load(open(f)) if f.exists() else None
    if old and now - pd.Timestamp(old["checked_at"]) < pd.Timedelta(hours=12):
        return old
    out = {"checked_at": now.isoformat(timespec="seconds"), "items": []}
    if dam_id in reports.ROUSE_RIVERS:  # the guide's own site: richest report, listed first when it has one
        try:
            r = reports.parse_rouse(get(reports.ROUSE).decode("utf-8", "replace"), dam_id)
            if r:
                out["items"].append(r)
            elif dam_id == "greers_ferry":  # he always has a Little Red post: none parsed means the page changed
                print(f"warn: rouse {dam_id}: no report parsed from {reports.ROUSE}")
        except Exception as e:
            print(f"warn: rouse {dam_id}: {e}")
    if dam_id in reports.ORVIS:
        try:
            o = reports.parse_orvis(get(reports.ORVIS[dam_id]).decode("utf-8", "replace"), reports.ORVIS[dam_id])
            if o:
                out["items"].append(o)
        except Exception as e:
            print(f"warn: orvis {dam_id}: {e}")
    try:
        if "url" not in agfc_page:
            agfc_page["url"] = reports.agfc_latest_url(get(reports.AGFC_INDEX).decode("utf-8", "replace"))
            agfc_page["html"] = get(agfc_page["url"]).decode("utf-8", "replace") if agfc_page["url"] else ""
        a = reports.parse_agfc(agfc_page["html"], agfc_page["url"], dam_id) if agfc_page.get("html") else None
        if a:
            out["items"].append(a)
    except Exception as e:
        print(f"warn: agfc {dam_id}: {e}")
    if dam_id in ("bull_shoals", "norfork"):
        try:
            posts = reports.parse_flys_and_guides(get(reports.FLYS_AND_GUIDES).decode("utf-8", "replace"))
            fg = {"source": "Flys & Guides quick reports", "url": reports.FLYS_AND_GUIDES, "posts": posts}
            parsed = []  # the newest full report: date, author and which flies are working, per river
            for post in posts[:3]:  # the page doesn't list posts newest-first, so read a few and keep the newest
                try:
                    pp = reports.parse_flys_and_guides_post(get(post["url"]).decode("utf-8", "replace"), post["url"])
                    if pp:
                        parsed.append(pp)
                except Exception as e:
                    print(f"warn: flys&guides post: {e}")
            dated = {pp["url"]: pp["date"] for pp in parsed}
            for post in posts:  # so the apps can list them newest first and drop old ones
                if post["url"] in dated:
                    post["date"] = dated[post["url"]]
            if parsed:
                fg["post"] = max(parsed, key=lambda pp: pp["date"])
            out["items"].append(fg)
        except Exception as e:
            print(f"warn: flys&guides: {e}")
    if not out["items"]:
        return old  # every source failed: keep the last good report and retry next run
    json.dump(out, open(f, "w"), indent=1)  # at most every 12h, so at most 2 commits a day
    return out


# ---------- flies ----------
def _shops() -> list[dict]:
    f = ROOT / "data" / "flies" / "shops.json"
    return json.load(open(f))["shops"] if f.exists() else []


def fly_report(dam_id: str, now: pd.Timestamp, river: dict | None = None) -> dict | None:
    """Current season's fly list from data/flies/<dam>.json (reviewed by hand), plus what fresh reports add:
    a hot fly (hidden when no report is recent), which listed flies recent reports also name, flies reports
    name that aren't on the list, and "See it" links to fly shops' own online stores."""
    f = ROOT / "data" / "flies" / f"{dam_id}.json"
    if not f.exists():
        return None
    d = json.load(open(f))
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
def curated(kind: str, dam_id: str) -> dict | None:
    """data/<kind>/<dam>.json, minus the internal 'watch' list."""
    f = ROOT / "data" / kind / f"{dam_id}.json"
    if not f.exists():
        return None
    d = json.load(open(f))
    d.pop("watch", None)
    return d


def _fingerprint(url: str, body: bytes) -> str:
    """PDFs: hash the bytes. HTML: hash only the set of linked documents (Drive files, PDFs, news posts),
    so rotating 'recent news' boxes don't raise false alarms but a new report or guidebook does."""
    if body[:5] == b"%PDF-":
        return hashlib.sha256(body).hexdigest()
    html = body.decode("utf-8", "replace")
    links = sorted(set(re.findall(r'https://drive\.google\.com/file/d/[\w-]+|[\w/.:-]+\.pdf', html)))
    return hashlib.sha256("\n".join(links).encode()).hexdigest()


def watch_sources(now: pd.Timestamp) -> list[str]:
    """Weekly: fingerprint every 'watch' URL in data/regulations and data/research.
    Returns URLs whose fingerprint changed; the workflow turns those into a GitHub issue for review."""
    f = ROOT / "data" / "watch.json"
    state = json.load(open(f)) if f.exists() else {"checked_at": None, "urls": {}}
    if state["checked_at"] and now - pd.Timestamp(state["checked_at"]) < pd.Timedelta(days=7):
        return []
    urls = sorted({u for kind in ("regulations", "research") for g in (ROOT / "data" / kind).glob("*.json")
                   for u in json.load(open(g)).get("watch", [])})
    changed, ok = [], 0
    for u in urls:
        try:
            fp = _fingerprint(u, get(u))
            ok += 1
        except Exception as e:
            print(f"warn: watch {u}: {e}")
            continue
        old = state["urls"].get(u)
        if old and old["fp"] != fp:
            changed.append(u)
        if not old or old["fp"] != fp:
            state["urls"][u] = {"fp": fp, "changed_at": now.isoformat(timespec="seconds")}
    if ok:
        state["checked_at"] = now.isoformat(timespec="seconds")
        json.dump(state, open(f, "w"), indent=1)
    if changed:
        (ROOT / "data" / "watch-changed.txt").write_text("\n".join(changed) + "\n")
    return changed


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
        arc = json.load(open(f)) if f.exists() else {}
        key = str(today.date())
        if key not in arc:  # first issue seen each day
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


def _release(h, out: dict, plant: dict, spill: dict):
    """Total release for hour h. The Corps often posts generation before Res Out for the same hour
    (Beaver showed "–" on 2026-12-12), so fall back to turbine + spill, as the apps' live fallback does."""
    if h is None:
        return None
    if out.get(h) is not None:
        return out[h]
    if plant.get(h) is not None:
        return round(plant[h] + (spill.get(h) or 0))
    return None


def build(dam: dict, sched: dict, now: pd.Timestamp, agfc_page: dict | None = None) -> dict:
    p = dam["cwms_prefix"]
    begin = now - pd.Timedelta(days=45)
    raw = {k: cwms.series(p, k, begin, now) for k in ("gen", "plant", "spill", "out", "elev", "tw", "precip", "inflow")}
    try:
        fc_raw = cwms.series(p, "fcout", now - pd.Timedelta(days=3), now + pd.Timedelta(days=10))
    except Exception as e:
        print(f"warn: usace forecast {dam['id']}: {e}")
        fc_raw = None
    fD = model.usace_forecast(fc_raw)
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
    current = {
        "hour_start": tg.isoformat() if tg is not None else None,
        "gen_mwh": g,
        "units_equiv": round(g / dam["unit_mw"], 2) if g is not None else None,
        "turbine_cfs": plant.get(tg) if tg is not None else None,
        "spill_cfs": spill.get(tg) if tg is not None else None,
        "release_cfs": _release(tg, out, plant, spill),
        "lake_ft": e,
        "lake_at": te.isoformat() if te is not None else None,
        "tailwater_ft": last(tw)[1],
        "lake_vs_top_conservation_ft": round(e - dam["top_conservation_ft"], 2) if e is not None and dam.get("top_conservation_ft") else None,
    }

    # schedule vs actual, last 14 days + today
    code = dam["swpa_code"]
    schedule = []
    for date, rec in sorted(sched.items()):
        v = rec["versions"][-1]["projects"].get(code)
        if v is None:
            continue
        day0 = pd.Timestamp(date, tz=TZ)
        actual = [gen.get(day0 + pd.Timedelta(hours=h)) for h in range(24)]  # hour h = h:00-(h+1):00
        schedule.append({"date": date, "weekday": rec["weekday"], "scheduled_mw": v,
                         "scheduled_mwh": int(sum(v)), "actual_mwh": actual,
                         "versions": len(rec["versions"]), "fetched_at": rec["versions"][-1]["fetched_at"]})
    schedule = schedule[-15:]

    # forecast
    forecast, fmeta = [], None
    mp = ROOT / "backend" / "models" / f"{dam['id']}.pkl"
    if mp.exists():
        m = pickle.load(open(mp, "rb"))
        hist = cwms.series(p, "gen", now - pd.Timedelta(days=40), now)
        fr = model.frames(hist, raw["elev"], raw["precip"], raw["inflow"])
        try:
            forecast = model.predict(m, fr, now.tz_convert(TZ))
            fmeta = {"trained_through": m["trained_through"]}
            if "units_model" in m:
                today = now.tz_convert(TZ).normalize()
                fr2 = fr if today in fr["D"].index else dict(fr, D=fr["D"].reindex(
                    pd.date_range(fr["D"].index[0], today, freq="D", tz=TZ)))
                fr2 = dict(fr2, eD=fr["eD"].reindex(fr2["D"].index).ffill(), pD=fr["pD"].reindex(fr2["D"].index).fillna(0),
                           iD=fr["iD"].reindex(fr2["D"].index).ffill())
                Um = model.unit_matrix(fr["H"], dam["unit_mw"], dam["units"], fr2["D"].index).values
                uf = model.predict_units(m["units_model"], fr2, Um, today, fD, dam["unit_cfs"])
                for day, u in zip(forecast, uf):
                    if u:
                        day.update(u)
                fmeta["units_method"] = ("Unit-equivalents (hourly MWh / one unit's MW, rounded). Each day blends "
                                         "a model with yesterday's pattern; the weight per day ahead was chosen on held-out years.")
        except Exception as e:
            print(f"warn: forecast {dam['id']}: {e}")
        bt = OUT / f"{dam['id']}_backtest.json"
        if bt.exists() and fmeta:
            fmeta["backtest"] = json.load(open(bt))

    river = river_report(dam["id"], now, agfc_page if agfc_page is not None else {})
    flies = fly_report(dam["id"], now, river)
    return {
        "schema": 1,
        "generated_at": now.isoformat(timespec="seconds"),
        "dam": {k: dam[k] for k in ("id", "name", "river", "swpa_code", "units", "unit_mw", "unit_cfs", "top_conservation_ft", "top_flood_ft", "lat", "lon")},
        "current": current,
        "schedule": schedule,
        "forecast": forecast,
        "forecast_meta": fmeta,
        "usace_release_forecast": usace_fc,
        "rain_forecast": nws_rain(dam["lat"], dam["lon"]),
        "fly_report": flies,
        "river_report": reports.recent_report(river, now.tz_convert(TZ).date()),  # last 60 days, newest first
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


def main():
    now = pd.Timestamp.now(tz="UTC").floor("min")
    dams = [d for d in json.load(open(ROOT / "backend" / "dams.json"))["dams"] if d["enabled"]]
    sched = archive_swpa(now)
    OUT.mkdir(parents=True, exist_ok=True)
    index = []
    agfc_page: dict = {}  # fetched once per run, shared by all dams
    changed = watch_sources(now)
    if changed:
        print("sources changed, review needed:", *changed, sep="\n  ")
    # Regulations/research for every river, including dams whose live feed isn't enabled yet.
    (OUT / "fishing").mkdir(parents=True, exist_ok=True)
    for d in json.load(open(ROOT / "backend" / "dams.json"))["dams"]:
        json.dump({"dam": {"id": d["id"], "name": d["name"], "river": d["river"]},
                   "regulations": curated("regulations", d["id"]), "research": curated("research", d["id"])},
                  open(OUT / "fishing" / f"{d['id']}.json", "w"), separators=(",", ":"))
    # Guides & lodges directory (built by tools/build_guides.py), so listing changes go live without an app update.
    (OUT / "guides").mkdir(parents=True, exist_ok=True)
    for g in sorted((ROOT / "data" / "guides").glob("*.json")):
        if g.name != "directory.json":
            (OUT / "guides" / g.name).write_text(g.read_text())
    # Know before you go: emergency contacts, safety, rise times and flow notes per river (hand-curated, sourced).
    (OUT / "local").mkdir(parents=True, exist_ok=True)
    for g in sorted((ROOT / "data" / "local").glob("*.json")):
        try:
            (OUT / "local" / g.name).write_text(json.dumps(json.loads(g.read_text()), separators=(",", ":"), ensure_ascii=False))
        except Exception as e:
            print(f"warn: local {g.name}: {e}")
    # Hatch calendars and water-temperature normals: bundled in the Apple apps, published here for the web app
    # (Android/Windows), which has no bundle of its own.
    for sub in ("hatches", "water_temp"):
        (OUT / sub).mkdir(parents=True, exist_ok=True)
        for g in sorted((ROOT / "data" / sub).glob("*.json")):
            try:
                (OUT / sub / g.name).write_text(json.dumps(json.loads(g.read_text()), separators=(",", ":"), ensure_ascii=False))
            except Exception as e:
                print(f"warn: {sub} {g.name}: {e}")
    # River maps (built geometry + points from data/maps via tools/sync_map_points.py). The apps prefer this copy
    # over their bundled one, so access points, docks and notes go live without an app update. Only files that
    # parse and still have a river line and points are published.
    (OUT / "maps").mkdir(parents=True, exist_ok=True)
    for m in sorted((ROOT / "data" / "rivermaps").glob("*.json")):
        try:
            mp = json.loads(m.read_text())
            if mp.get("id") == m.stem and len(mp.get("riverLine", [])) > 10 and mp.get("points"):
                (OUT / "maps" / m.name).write_text(json.dumps(mp, separators=(",", ":")))
            else:
                print(f"warn: map {m.name} failed checks; not published")
        except Exception as e:
            print(f"warn: map {m.name}: {e}")
    # Every SWPA page we hold (all dams, latest version per date), so phones read SWPA from here and only go to
    # energy.gov themselves if this copy is stale. Same shape as the apps' own page reader: {date: {code: [24 MW]}}.
    cutoff = (now.tz_convert(TZ) - pd.Timedelta(days=14)).strftime("%Y-%m-%d")
    json.dump({"generated_at": now.isoformat(timespec="seconds"),
               "fetched_at": {d: r["versions"][-1]["fetched_at"] for d, r in sorted(sched.items()) if d >= cutoff and r["versions"]},
               "pages": {d: r["versions"][-1]["projects"] for d, r in sorted(sched.items()) if d >= cutoff and r["versions"]}},
              open(OUT / "swpa.json", "w"), separators=(",", ":"))
    # Weather per river from NWS, fetched once here for every user instead of by each phone (alerts stay live).
    print("weather:", ", ".join(weather.publish(ROOT / "data" / "rivermaps", OUT / "weather")) or "none")
    print("gauges:", ", ".join(gauges.publish(ROOT, OUT / "gauges")) or "none")
    # Trout waters with no SWPA schedule (Ouachita, Spring River): curated data only.
    tw_path = ROOT / "data" / "trout_waters.json"
    trout_waters = json.load(open(tw_path))["waters"] if tw_path.exists() else []
    for w in trout_waters:
        mp = ROOT / "data" / "maps" / f"{w['id']}.json"
        json.dump({"water": w, "regulations": curated("regulations", w["id"]),
                   "map": json.load(open(mp)) if mp.exists() else None},
                  open(OUT / "fishing" / f"{w['id']}.json", "w"), separators=(",", ":"))
    for dam in dams:
        doc = build(dam, sched, now, agfc_page)
        json.dump(doc, open(OUT / f"{dam['id']}.json", "w"), separators=(",", ":"))
        index.append({"id": dam["id"], "name": dam["name"], "river": dam["river"]})
        c = doc["current"]
        print(dam["id"], c["hour_start"], c["gen_mwh"], c["lake_ft"], "forecast days", len(doc["forecast"]))
    json.dump({"generated_at": now.isoformat(timespec="seconds"), "dams": index,
               "trout_waters": [{k: w[k] for k in ("id", "name", "subtitle", "kind", "season", "lat", "lon")} for w in trout_waters]}, open(OUT / "index.json", "w"), indent=1)


if __name__ == "__main__":
    main()
