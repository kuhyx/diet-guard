"""Schedule-edit helpers shared by tests that judge *today* after an edit.

A schedule saved mid-day waives the slots that had already passed by then
(:func:`diet_guard._slots.waived_slots`), so a test that records an edit at
the real clock would see different due slots at 07:00 than at 15:00.  Saving
the edit at today's 00:00 -- before any slot -- keeps such tests independent
of when they run.
"""

from __future__ import annotations

from datetime import UTC, datetime
from typing import TYPE_CHECKING

from diet_guard._meal_schedule_store import record_schedule_change

if TYPE_CHECKING:
    from diet_guard._meal_schedule import MealSchedule


def record_schedule_at_midnight(schedule: MealSchedule) -> None:
    """Record ``schedule`` as edited at today's local 00:00 (no slot waived)."""
    now = datetime.now(tz=UTC).astimezone()
    midnight = now.replace(hour=0, minute=0, second=0, microsecond=0)
    record_schedule_change(schedule, when=midnight)
