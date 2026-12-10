"""Parse SWPA's daily generation schedule pages (https://www.energy.gov/swpa/<day>.htm).

Each page is a fixed-width text table inside HTML:
  - a header line "PROJECTED LOADING SCHEDULE   THURSDAY DECEMBER 10, 2026 ..."
  - a row of project codes (BBD DEN KEY ... GFD ...)
  - 24 rows of hour-ending MW values (hour 1 = midnight-1 AM, Central time)
  - a TOT row with the daily MWh per project.
SWPA overwrites each weekday's page every week and keeps no archive.
"""
from __future__ import annotations

import html
import re
from datetime import datetime

DAY_FILES = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
URL = "https://www.energy.gov/swpa/{day}.htm"

_DATE_RE = re.compile(
    r"PROJECTED\s+LOADING\s+SCHEDULE\s+([A-Z]+)\s+([A-Z]+)\s+(\d{1,2}),\s*(\d{4})"
)


def _text(page: str) -> str:
    page = re.sub(r"(?is)<script.*?</script>", "", page)
    page = re.sub(r"(?s)<[^>]+>", "", page)
    return html.unescape(page)


def parse(page: str) -> dict:
    """Return {"date": "YYYY-MM-DD", "weekday": "THURSDAY", "projects": {code: [24 MW]}, "totals": {code: MWh}}."""
    text = _text(page)
    m = _DATE_RE.search(text)
    if not m:
        raise ValueError("schedule date header not found")
    weekday, month, day, year = m.groups()
    date = datetime.strptime(f"{month} {day} {year}", "%B %d %Y").date()

    lines = text[m.end():].splitlines()
    codes: list[str] | None = None
    hours: dict[int, list[int]] = {}
    totals: list[int] | None = None
    for line in lines:
        tok = line.split()
        if not tok:
            continue
        if tok[0] == "HR" and codes is None:
            codes = tok[1:]
            continue
        if codes is None:
            continue
        if tok[0] == "TOT":
            totals = [int(x) for x in tok[1:1 + len(codes)]]
            break
        if tok[0].isdigit() and len(tok) == len(codes) + 1:
            h = int(tok[0])
            if 1 <= h <= 24:
                hours[h] = [int(x) for x in tok[1:]]
    if codes is None or len(hours) != 24:
        raise ValueError(f"expected 24 hour rows, got {len(hours)}")
    projects = {c: [hours[h][i] for h in range(1, 25)] for i, c in enumerate(codes)}
    out = {
        "date": date.isoformat(),
        "weekday": weekday,
        "projects": projects,
        "totals": dict(zip(codes, totals)) if totals else {c: sum(v) for c, v in projects.items()},
    }
    return out
