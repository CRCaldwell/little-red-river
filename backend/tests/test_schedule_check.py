"""S-07: when each schedule was last confirmed on SWPA's site. Everything here is simulated; no network."""
import json
import sys
from pathlib import Path

import pandas as pd
import pytest

sys.path.insert(0, str(Path(__file__).parents[1]))
import collect  # noqa: E402

NOW = pd.Timestamp("2026-12-22T22:50:00Z")  # 4:50 PM Central
YESTERDAY = "2026-12-21T23:00:00+00:00"
MW = {"GFD": [0] * 18 + [48] + [0] * 5}


@pytest.fixture
def run(tmp_path, monkeypatch):
    """run(page, prior): one collector pass where only Tuesday's page (Dec 22) can answer."""
    monkeypatch.setattr(collect, "ARCHIVE", tmp_path)

    def go(page=None, prior=None, now=NOW, archived=None):
        if archived:
            (tmp_path / "2026-12-22.json").write_text(json.dumps(archived))

        def get(url, accept="*/*", within=None):
            if url.endswith("swpa.json"):
                if prior is None:
                    raise OSError("503")
                return json.dumps(prior).encode()
            if page is None or "tue" not in url:
                raise OSError("503")
            return b"page"

        monkeypatch.setattr(collect, "get", get)
        monkeypatch.setattr(collect.swpa, "parse", lambda _: {"date": "2026-12-22", "weekday": "TUESDAY", "projects": page})
        return collect.archive_swpa(now).get("2026-12-22"), (tmp_path / "2026-12-22.json")
    return go


def rec(projects=MW, at=YESTERDAY):
    return {"date": "2026-12-22", "weekday": "TUESDAY", "versions": [{"fetched_at": at, "projects": projects}]}


def test_failed_fetch_keeps_the_last_time_the_same_schedule_was_confirmed(run):
    prior = {"checked_at": {"2026-12-22": "2026-12-22T15:20:00+00:00"}, "pages": {"2026-12-22": MW}}
    assert run(prior=prior, archived=rec())[0]["checked_at"] == "2026-12-22T15:20:00+00:00"


@pytest.mark.parametrize("prior", [None, {}, [], {"checked_at": {"2026-12-22": "2026-12-22T15:20:00+00:00"}},
                                   {"checked_at": {"2026-12-22": "2026-12-22T15:20:00+00:00"}, "pages": {"2026-12-22": {"GFD": [0] * 24}}},
                                   {"checked_at": {"2026-12-22": "2027-01-01T00:00:00+00:00"}, "pages": {"2026-12-22": MW}},
                                   {"checked_at": {"2026-12-22": "2026-12-22T15:20:00"}, "pages": {"2026-12-22": MW}},
                                   {"checked_at": {"2026-12-22": "soon"}, "pages": {"2026-12-22": MW}}])
def test_without_proof_the_time_falls_back_to_when_it_was_first_read(run, prior):
    assert run(prior=prior, archived=rec())[0]["checked_at"] == YESTERDAY


def test_a_recheck_of_unchanged_content_moves_the_time_but_not_the_archive(run):
    got, f = run(page=MW, archived=rec())
    assert got["checked_at"] == "2026-12-22T22:50:00+00:00"
    assert got["versions"][-1]["fetched_at"] == YESTERDAY
    assert json.loads(f.read_text()) == rec()


def test_a_changed_schedule_is_archived_without_the_check_time(run):
    got, f = run(page={"GFD": [48] * 24}, archived=rec())
    assert len(got["versions"]) == 2 and got["checked_at"] == "2026-12-22T22:50:00+00:00"
    assert "checked_at" not in f.read_text()
