"""Minimal client for the USACE CWMS Data API (public, no key, CORS-enabled)."""
from __future__ import annotations

import json
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pandas as pd

import net

BASE = "https://cwms-data.usace.army.mil/cwms-data/timeseries"
UA = "little-red-river-app (github.com/CRCaldwell/little-red-river)"

SERIES = {
    "gen":    "{p}.Energy-Gen_Plant.Total.1Hour.1Hour.CCP-Comp",       # MWh, stamped at hour end
    "plant":  "{p}.Flow-Plant.Ave.1Hour.1Hour.CCP-Comp",               # turbine cfs
    "spill":  "{p}.Flow-Tainter Total.Ave.1Hour.1Hour.Regi-Comp",      # spillway cfs
    "out":    "{p}.Flow-Res Out.Ave.1Hour.1Hour.Regi-Comp",            # total release cfs
    "elev":   "{p}-Headwater.Elev.Inst.1Hour.0.Decodes-rev",           # lake ft
    "tw":     "{p}-Tailwater.Elev-Downstream.Inst.1Hour.0.Decodes-rev",# tailwater ft
    "inflow": "{p}.Flow-Res In.Ave.~1Day.1Day.Adj",                    # daily cfs
    "precip": "{p}.Precip-Basin.Total.~1Day.1Day.Comp-7a",             # daily in
    "fcout":  "{p}.Flow-Res Out.Ave.~1Day.1Day.Forecast",             # USACE daily release forecast, cfs (~5 days ahead, overwritten daily)
}


NONSENSE = 1e9  # the Corps has sent -2.4e+40 cfs for an hour it had no reading of
UNITS = {"Energy": "MWh", "Flow": "cfs", "Elev": "ft", "Precip": "in", "Temp": "F"}  # what `units=EN` gives, by the series' parameter


def check(d: dict, name: str, office: str) -> None:
    """Refuses readings that don't say they are the series asked for: another dam's would look just as good."""
    got = tuple(str(d.get(k) or "") for k in ("name", "office-id"))
    if tuple(x.casefold() for x in got) != (name.casefold(), office.casefold()):
        raise ValueError(f"asked for {name} ({office}), the answer is {got[0] or 'unnamed'} ({got[1] or 'no office'})")
    if (unit := UNITS[name.split(".")[1].split("-")[0]]) != d.get("units"):
        raise ValueError(f"{name} came in {d.get('units')}, not {unit}")


def fetch(name: str, begin: pd.Timestamp, end: pd.Timestamp, office: str = "SWL", tries: int = 3, timeout: float = 120, within: net.Deadline | None = None) -> pd.Series:
    q = urllib.parse.urlencode({
        "name": name, "office": office, "units": "EN", "page-size": 500000,
        "begin": begin.tz_convert("UTC").strftime("%Y-%m-%dT%H:%M:%SZ"),
        "end": end.tz_convert("UTC").strftime("%Y-%m-%dT%H:%M:%SZ"),
    })
    req = urllib.request.Request(f"{BASE}?{q}", headers={"Accept": "application/json;version=2", "User-Agent": UA})
    for k in range(tries):
        try:
            d = json.loads(net.fetch(req, timeout, within))
            check(d, name, office)
            break
        except Exception:
            if k == tries - 1:
                raise
            time.sleep(min(5 * (k + 1), within.left()) if within else 5 * (k + 1))
    vals = [(t, x) for t, x, *_ in d.get("values") or [] if x is not None and abs(x) < NONSENSE]
    s = pd.Series([x for _, x in vals], index=pd.to_datetime([t for t, _ in vals], unit="ms", utc=True), dtype=float)
    return s[~s.index.duplicated()].sort_index()


def history(prefix: str, keys, begin, end, kept: Path, within: net.Deadline, chunk_years: int = 2) -> dict:
    """Long series for training: {key: series}. Every piece is saved in `kept` as soon as it is read, so that on a day when the Corps'
    server is slow the next run goes on where this one stopped. A piece that can't be read stops this dam: a model trained on a history
    with a hole in it would look like any other, and stay in use for a week."""
    begin, end = pd.Timestamp(begin), pd.Timestamp(end)
    starts = [begin]
    while (t := starts[-1] + pd.DateOffset(years=chunk_years)) < end:
        starts.append(t)

    def one(job):
        key, t = job
        file = kept / f"{prefix}-{key}-{t.date()}.pkl"
        if file.exists():
            return pd.read_pickle(file)
        s = fetch(SERIES[key].format(p=prefix), t, min(t + pd.DateOffset(years=chunk_years), end), tries=2, within=within)
        kept.mkdir(parents=True, exist_ok=True)
        s.to_pickle(part := file.with_suffix(".part"))
        part.replace(file)
        return s
    jobs, got, failed = [(k, t) for k in keys for t in starts], {}, None
    with ThreadPoolExecutor(4) as pool:
        for job, answer in [(j, pool.submit(one, j)) for j in jobs]:
            try:
                got[job] = answer.result()
            except Exception as e:  # the others go on, so that they are saved
                failed = failed or f"{prefix} {job[0]} from {job[1].date()}: {type(e).__name__} {e}"
    if failed:
        raise ValueError(f"history not complete ({len(got)} of {len(jobs)} pieces): {failed}")
    out = {k: pd.concat([got[k, t] for t in starts]) for k in keys}
    return {k: s[~s.index.duplicated()].sort_index() for k, s in out.items()}


def live(wanted: dict, within: net.Deadline) -> dict:
    """Many short series at once: {label: (prefix, key, begin, end)} -> {label: series, or None when it could not be read}.
    Four at a time, so the Corps' server is never asked for more than that, and never longer than `within` allows."""
    def one(label):
        prefix, key, begin, end = wanted[label]
        try:
            return fetch(SERIES[key].format(p=prefix), pd.Timestamp(begin), pd.Timestamp(end), tries=2, timeout=45, within=within)
        except Exception as e:  # one missing series shouldn't stop the others
            print(f"warn: {SERIES[key].format(p=prefix)}: {type(e).__name__} {e}")
            return None
    with ThreadPoolExecutor(4) as pool:
        return dict(zip(wanted, pool.map(one, wanted)))
