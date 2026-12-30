"""Weekly: pull full USACE history, backtest, train the forecast model, write lake history.

Each dam is finished before the next one starts, and one that fails keeps the model it has. Then the exit code is 1, so that the next
run tries again; what was read of the history is kept for it in backend/history.

Usage: python backend/train.py [dam_id ...]
"""
from __future__ import annotations

import json
import pickle
import sys
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).parent))
import cwms  # noqa: E402
import model  # noqa: E402
import net  # noqa: E402
import plan  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "data"
MODELS = ROOT / "backend" / "models"
HISTORY = ROOT / "backend" / "history"
START = "2006-01-01"


def train(dam: dict, within: net.Deadline):
    h = cwms.history(dam["cwms_prefix"], ("gen", "elev", "precip", "inflow"), pd.Timestamp(START, tz="UTC"), pd.Timestamp.now(tz="UTC"), HISTORY, within)
    fr = model.frames(h["gen"], h["elev"], h["precip"], h["inflow"])
    m, bt = model.train(fr, dam["units"], dam["unit_mw"])
    m["plan"] = plan.learn(ROOT / "data" / "swpa-archive", dam["swpa_code"], fr["H"])
    print(json.dumps({"weights": m["weights"], "plan": m["plan"], **{k: v for k, v in bt.items() if k != "units"}}, indent=1))
    part = MODELS / f"{dam['id']}.part"  # stopped halfway, the old model must still be whole
    part.write_bytes(pickle.dumps(m))
    part.replace(MODELS / f"{dam['id']}.pkl")
    # long-range daily history for charts: lake level (noon reading) and daily generation
    e = h["elev"].tz_convert(model.TZ).resample("D").mean().round(2)
    g = fr["D"].round(1)
    hist = pd.DataFrame({"elev": e, "gen_mwh": g}).dropna(how="all")
    rows = [[str(i.date()), None if pd.isna(r.elev) else float(r.elev), None if pd.isna(r.gen_mwh) else float(r.gen_mwh)]
            for i, r in hist.iterrows()]
    json.dump({"dam": dam["id"], "columns": ["date", "lake_ft", "gen_mwh"], "rows": rows,
               "generated_at": pd.Timestamp.now(tz="UTC").isoformat(timespec="seconds")},
              open(OUT / f"{dam['id']}_history.json", "w"), separators=(",", ":"))
    bt["trained_through"] = m["trained_through"]
    json.dump(bt, open(OUT / f"{dam['id']}_backtest.json", "w"), indent=1)


def main(ids):
    dams = [d for d in json.load(open(ROOT / "backend" / "dams.json"))["dams"] if d["enabled"] and (not ids or d["id"] in ids)]
    OUT.mkdir(parents=True, exist_ok=True)
    MODELS.mkdir(parents=True, exist_ok=True)
    within, failed = net.Deadline("Corps history", 480), []
    for dam in dams:
        print("training", dam["id"], flush=True)
        try:
            train(dam, within)
        except Exception as e:  # the others can still be trained
            print(f"warn: {dam['id']} keeps the model it has: {type(e).__name__} {e}", flush=True)
            failed.append(dam["id"])
    if failed:
        sys.exit(f"not trained: {', '.join(failed)}")


if __name__ == "__main__":
    main(sys.argv[1:])
