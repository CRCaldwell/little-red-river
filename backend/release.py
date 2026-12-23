"""One rule for total release, shared by the collector and the river-data alert. docs/app/js/check.js follows the same rule."""
from __future__ import annotations


def total_release(total: float | None, turbine: float | None, spill: float | None) -> tuple[float | None, str | None]:
    """(cfs, "reported" | "calculated"), or (None, None) when the total isn't known.

    The Corps often posts generation before the total for the same hour, so fall back to turbine + spillway, but only
    when both are known: a spillway figure that hasn't been posted is not zero, and turbine flow alone is not the total.

    A posted total well below the flows that make it up is not believed (Norfork, 2026-12-18 6 AM: 823 cfs against
    2,903 from the turbines). Design choice: up to 10% (at least 50 cfs) below is accepted as metering and rounding.
    """
    known = (turbine or 0) + (spill or 0)
    if total is not None and total >= known - max(50, known * 0.1):
        return total, "reported"
    if turbine is not None and spill is not None:
        return round(turbine + spill), "calculated"
    return None, None
