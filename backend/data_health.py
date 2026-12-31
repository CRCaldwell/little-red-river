"""Does each river have current readings? Separate from feed_health.py, which only asks whether the feed was published.

    python backend/data_health.py docs/data      -> prints one line per river; exit 0 if all are healthy, 1 if not

A feed can be published on time and still carry no readings, or old ones, for a river (S-04). Run by the collector
after it publishes; the workflow step opens or closes a GitHub issue, which emails the repo owner.
"""
from __future__ import annotations

import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from release import total_release  # noqa: E402

LATE_MIN = 180  # same limit as "Data delayed" in the apps (docs/app/js/check.js)
AHEAD_MIN = 5  # a reading further in the future than this has a wrong stamp


def _num(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool) and v >= 0


def _hour_end(v) -> datetime | None:
    """CWMS hours are stored by their start; a reading describes the hour that ended 60 minutes later."""
    try:
        t = datetime.fromisoformat(v.replace("Z", "+00:00"))
        return t + timedelta(hours=1) if t.tzinfo else None
    except (AttributeError, ValueError):
        return None


def _total(release, turbine, spill) -> float | None:
    """The hour's total by the same rule as the apps: a posted total that its own parts contradict doesn't count."""
    return total_release(*(v if _num(v) else None for v in (release, turbine, spill)))[0]


def _age(end: datetime, now: datetime) -> str:
    m = int((now - end).total_seconds() // 60)
    return f"{m} min" if m < 120 else f"{m // 60} h {m % 60} min"


def problems(doc, dam_id: str, now: datetime) -> list[str]:
    """What is wrong with one river's readings; [] when they are present and current."""
    if not isinstance(doc, dict) or not isinstance(doc.get("dam"), dict) or not isinstance(doc.get("current"), dict):
        return ["feed file missing or unreadable"]
    if doc["dam"].get("id") != dam_id:
        return [f"feed file is for another river ({doc['dam'].get('id')})"]
    c, late, out = doc["current"], timedelta(minutes=LATE_MIN), []
    ahead = now + timedelta(minutes=AHEAD_MIN)
    end = _hour_end(c.get("hour_start"))
    if end is None or not _num(c.get("gen_mwh")):
        out.append("generation reading missing")
    elif end > ahead:
        out.append("generation reading is stamped in the future")
    elif now - end > late:
        out.append(f"generation reading delayed ({_age(end, now)} old)")
    # The Corps posts the total release a little after generation, so the newest hour often has none yet. That is
    # only a fault once no hour inside the limit has a total.
    hourly = doc.get("hourly") if isinstance(doc.get("hourly"), dict) else {}
    totals = [_hour_end(r[0]) for r in hourly.get("rows") or [] if isinstance(r, list) and len(r) > 4 and _total(r[4], r[2], r[3]) is not None]
    if end and _total(c.get("release_cfs"), c.get("turbine_cfs"), c.get("spill_cfs")) is not None:
        totals.append(end)
    newest = max((t for t in totals if t and t <= ahead), default=None)
    if newest is None:
        out.append("total release missing")
    elif now - newest > late:
        out.append(f"total release delayed ({_age(newest, now)} old)")
    return out


def check(folder: Path, dam_ids: list[str], now: datetime) -> dict[str, list[str]]:
    res = {}
    for i in dam_ids:
        try:
            doc = json.loads((folder / f"{i}.json").read_text())
        except (OSError, ValueError):
            doc = None
        res[i] = problems(doc, i, now)
    return res


def main(argv: list[str]) -> int:
    folder = Path(argv[1] if len(argv) > 1 else "docs/data")
    dams = json.loads((Path(__file__).parent / "dams.json").read_text())["dams"]
    names = {d["id"]: d["name"] for d in dams if d["enabled"]}  # from our own list, so a river missing from the feed is noticed
    res = check(folder, list(names), datetime.now(timezone.utc))
    for i, p in res.items():
        print(f"- {names[i]} Dam: {'; '.join(p) or 'ok'}")
    return 1 if any(res.values()) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
