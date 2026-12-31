"""Keeps every day's forecast as it was given, and scores it once the day is over.

data/forecast-archive/<dam>-<month>.json holds, per day a forecast was made: the first forecast of that day, what the model alone said for
it, and later what the dam did. It is never made again afterwards, so it can't flatter. `summary` turns it into the record the website
shows: how often the call was right, beside the simplest rule there is, "same as yesterday".
"""
from __future__ import annotations

import json
from pathlib import Path

import pandas as pd

import model


def _read(f: Path) -> dict:
    doc = json.loads(f.read_text()) if f.exists() else {}
    if not isinstance(doc, dict):
        raise ValueError(f"{f.name} is not an object")
    return doc


def _done(H: pd.Series, date: str) -> tuple[float, int] | None:
    """(MWh, hours of generation) of a day that is over and has all its readings, else None."""
    t = pd.Timestamp(date, tz=model.TZ)
    hours = H.reindex(pd.date_range(t, t + pd.DateOffset(days=1), freq="h", inclusive="left"))
    if hours.isna().any():
        return None
    return round(float(hours.sum()), 1), int((hours >= model.ON_MWH).sum())


def keep(folder: Path, dam_id: str, now: pd.Timestamp, forecast: list[dict], alone: list[dict], H: pd.Series) -> None:
    """Adds today's forecast if there is none yet, and what happened on the days that are over by now. `H`: hourly generation, local."""
    today = now.tz_convert(model.TZ).normalize()
    if forecast:
        f = folder / f"{dam_id}-{today:%Y-%m}.json"
        doc, key = _read(f), str(today.date())
        if key not in doc:
            before = _done(H, str((today - pd.DateOffset(days=1)).date()))
            doc[key] = {"made_at": now.isoformat(timespec="minutes"), "yesterday_mwh": before[0] if before else None, "yesterday_hours": before[1] if before else None,
                        "days": [{"date": d["date"], "basis": d["basis"], "p": d["p_generate"], "hours": d["gen_hours"], "mwh": d["expected_mwh"],
                                  "model_p": a["p_generate"], "model_hours": a.get("gen_hours")} for d, a in zip(forecast, alone)]}
            _write(f, doc)
    for f in {folder / f"{dam_id}-{m:%Y-%m}.json" for m in (today, today - pd.DateOffset(days=8))}:
        doc = _read(f)
        new = 0
        for made, x in doc.items():
            if x.get("yesterday_hours") is None and (d := _done(H, str(pd.Timestamp(made).date() - pd.Timedelta(days=1)))):
                (x["yesterday_mwh"], x["yesterday_hours"]), new = d, 1
            for day in x["days"]:
                if "ran_mwh" not in day and pd.Timestamp(day["date"], tz=model.TZ) < today and (d := _done(H, day["date"])):
                    day["ran_mwh"], day["ran_hours"] = d
                    new = 1
        if new:
            _write(f, doc)


def _write(f: Path, doc: dict) -> None:
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text("{\n" + ",\n".join(f'"{k}":{json.dumps(v, separators=(",", ":"))}' for k, v in sorted(doc.items())) + "\n}\n")


def summary(folder: Path, dam_id: str) -> dict | None:
    """The record so far, by month and by days ahead."""
    rows = []
    for f in sorted(folder.glob(f"{dam_id}-????-??.json")):
        for made, x in _read(f).items():
            for lead, d in enumerate(x["days"], 1):
                if "ran_mwh" in d and x.get("yesterday_hours") is not None:
                    ran = d["ran_hours"] > 0
                    rows.append((d["date"][:7], lead, (d["p"] >= .5) == ran, (d["model_p"] >= .5) == ran, (x["yesterday_hours"] > 0) == ran, made))
    if not rows:
        return None
    r = pd.DataFrame(rows, columns=["month", "lead", "right", "model_right", "yesterday_right", "made"])

    def count(g):
        return {"calls": len(g), **{k: int(g[k].sum()) for k in ("right", "model_right", "yesterday_right")}}
    return {"since": r.made.min(), **count(r), "by_lead": {str(k): count(g) for k, g in r.groupby("lead")}, "by_month": {k: count(g) for k, g in r.groupby("month")}}
