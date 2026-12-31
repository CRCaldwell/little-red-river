"""Copies what a collector run archived into this checkout, for push_archive.sh. It runs in the one job that may write to the
repository, so it takes nothing but readable JSON files that belong in the archive folders.

Usage: python3 backend/take_archive.py run-data.tar <checkout>
"""
import json
import re
import sys
import tarfile
from pathlib import Path

OURS = re.compile(r"data/(swpa-archive|reports|usace-forecast-archive|forecast-archive|demand-weather)/[A-Za-z0-9_-]+\.json")
MOST = 5_000_000  # bytes in one file


def main(tar: str, checkout: str) -> int:
    refused = 0
    with tarfile.open(tar) as t:
        for m in t:
            if m.isdir() or m.name.startswith("docs/data/"):  # the river files are there for the alerts
                continue
            to = Path(checkout) / m.name
            try:
                if not (m.isfile() and OURS.fullmatch(m.name) and m.size <= MOST) or to.is_symlink():
                    raise ValueError("not a file of the archive")
                new = t.extractfile(m).read()
                if to.exists() and to.read_bytes() == new:
                    continue
                json.loads(new)
            except ValueError as e:
                print(f"::warning::{m.name!r} is not archived: {e}")
                refused += 1
                continue
            to.parent.mkdir(parents=True, exist_ok=True)
            to.write_bytes(new)
            print("new or changed:", m.name)
    return 1 if refused else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
