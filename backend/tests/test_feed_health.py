import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import feed_health  # noqa: E402

NOW = datetime(2026, 12, 12, 18, 0, tzinfo=timezone.utc)


def test_age_handles_offsets_and_z():
    assert feed_health.age_minutes("2026-12-12T17:30:00+00:00", NOW) == 30
    assert feed_health.age_minutes("2026-12-12T17:30:00Z", NOW) == 30
    assert feed_health.age_minutes("2026-12-12T11:30:00-06:00", NOW) == 30


def test_summary_fresh_and_stale():
    fresh, _ = feed_health.summary({"generated_at": "2026-12-12T17:00:00+00:00"}, None, NOW)
    assert fresh
    fresh, text = feed_health.summary({"generated_at": "2026-12-12T16:00:00+00:00"}, None, NOW)
    assert not fresh and "STALE" in text


def test_unreadable_feed_is_not_fresh():
    fresh, text = feed_health.summary(None, "HTTP Error 404", NOW)
    assert not fresh and "404" in text
