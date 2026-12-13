"""Is the published feed fresh? Used by the collector's gate and by the feed-health workflow.

    python backend/feed_health.py age            -> prints the live feed's age in minutes ("" if unreadable)
    python backend/feed_health.py check          -> exit 0 if fresh, 1 if stale or unreadable; prints a summary

Reads index.json from the public feed (the same file every app reads), so it checks what users actually get,
not what a run thinks it published.
"""
from __future__ import annotations

import json
import os
import sys
import urllib.request
from datetime import datetime, timezone

FEED = os.environ.get("FEED_URL", "https://data.arkansastailwaters.com/data/")
STALE_MIN = float(os.environ.get("STALE_MINUTES", "90"))
UA = "arkansas-tailwaters-health (github.com/CRCaldwell/little-red-river)"


def age_minutes(generated_at: str, now: datetime | None = None) -> float:
    g = datetime.fromisoformat(generated_at.replace("Z", "+00:00"))
    if g.tzinfo is None:
        g = g.replace(tzinfo=timezone.utc)
    now = now or datetime.now(timezone.utc)
    return (now - g).total_seconds() / 60


def live_index(url: str = FEED) -> dict:
    req = urllib.request.Request(url.rstrip("/") + "/index.json", headers={"User-Agent": UA, "Cache-Control": "no-cache"})
    return json.load(urllib.request.urlopen(req, timeout=30))


def summary(idx: dict | None, err: str | None, now: datetime | None = None) -> tuple[bool, str]:
    if idx is None:
        return False, f"The feed at {FEED}index.json could not be read: {err}"
    mins = age_minutes(idx["generated_at"], now)
    fresh = mins <= STALE_MIN
    word = "fresh" if fresh else "STALE"
    return fresh, f"Feed is {word}: built {idx['generated_at']} ({mins:.0f} min ago; alert threshold {STALE_MIN:.0f} min)."


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "check"
    idx, err = None, None
    try:
        idx = live_index()
    except Exception as e:  # network error, 404, bad JSON
        err = str(e)
    if cmd == "age":
        print(f"{age_minutes(idx['generated_at']):.0f}" if idx else "")
        return 0
    fresh, text = summary(idx, err)
    print(text)
    return 0 if fresh else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
