"""Every published file says how many parts it has, so that a reader can tell when one got lost on the way.

`parts` counts every named value and every list entry at every depth, the `parts` themselves left out. The apps and the website
count again before a file may take the place of the copy they hold (docs/app/js/check.js `sealed`, FeedWhole.kt, FeedWhole.swift).
The fishing rules carry their own count as well, because rules with a section missing must never be shown, not even when there is
nothing better.
"""
import json
from pathlib import Path


def size(v) -> int:
    if isinstance(v, dict):
        return sum(1 + size(x) for k, x in v.items() if k != "parts")
    return sum(1 + size(x) for x in v) if isinstance(v, (list, tuple)) else 0


def seal(doc: dict) -> dict:
    if isinstance(doc.get("regulations"), dict):
        doc = {**doc, "regulations": {**doc["regulations"], "parts": size(doc["regulations"])}}
    return {**doc, "parts": size(doc)}


def seal_folder(out: Path):
    """The last step before publishing, so no kind of file can be left out. One that can't be read, such as a damaged file kept from
    an earlier run, stays as it is (readers refuse it) and never stops the others."""
    for f in sorted(out.rglob("*.json")):
        if f.name.endswith("_backtest.json"):  # read by collect.py only
            continue
        try:
            whole = json.dumps(seal(json.loads(f.read_text())), separators=(",", ":"), ensure_ascii=False).encode()
            f.write_bytes(whole)
        except (ValueError, AttributeError) as e:
            print(f"warn: {f.relative_to(out)} can't be sealed: {e}")
