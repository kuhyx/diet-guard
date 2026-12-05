"""Tests for _slot_waiver.py: same-day schedule edits do not open passed slots.

The pure rule (which slots, how the old schedule's debt carries over) is pinned
by the shared ``waived`` vectors; these cover how the inputs are dug out of
the history and the log, and the end-to-end path through the gate.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta, timezone
from typing import TYPE_CHECKING

from diet_guard import _state
from diet_guard._estimator import Nutrition
from diet_guard._gate import due_slots
from diet_guard._meal_schedule import DEFAULT_SCHEDULE, MealSchedule
from diet_guard._meal_schedule_store import ScheduleEntry, record_schedule_change
from diet_guard._slot_waiver import edit_waiver, local_wall_time
from diet_guard._state import log_meal
from diet_guard._state_today import logged_slots_today

if TYPE_CHECKING:
    import pytest

DAY = "2026-12-05"
OLD = MealSchedule(630, 1200, 5)  # 10:30-20:00 x5, the user's until 2026-12-05
NEW = MealSchedule(480, 1140, 5)  # 08:00-19:00 x5: 08:00, 10:45, 13:30, ...
PANCAKES = {"time": "2026-12-05T10:00:25", "slot": 10}


def _history(edited_at: str = "2026-12-05T10:00:36") -> tuple[ScheduleEntry, ...]:
    """Return a history moving OLD -> NEW on DAY at ``edited_at``."""
    return (
        ScheduleEntry("2026-11-21", OLD, "2026-11-21T19:04:03"),
        ScheduleEntry(DAY, NEW, edited_at),
    )


class TestLocalWallTime:
    """Stamps from either device become naive local times."""

    def test_naive_is_kept(self) -> None:
        """The phone's offset-less stamp is already local."""
        moment = local_wall_time("2026-12-05T10:00:36.123")
        assert moment is not None
        assert moment.isoformat() == "2026-12-05T10:00:36.123000"

    def test_offset_is_converted_to_local(self) -> None:
        """The PC's offset stamp names the same instant in local time."""
        moment = datetime(2026, 12, 5, 9, 0, tzinfo=UTC)
        expected = moment.astimezone().replace(tzinfo=None)
        assert local_wall_time("2026-12-05T10:00:00+01:00") == expected

    def test_unreadable_is_none(self) -> None:
        """A non-string or garbage stamp yields None."""
        assert local_wall_time(None) is None
        assert local_wall_time("yesterday") is None


class TestEditWaiver:
    """Digging the edit, the old schedule and pre-edit meals out of storage."""

    def test_the_reported_case_waives_eight(self) -> None:
        """10:30 -> 08:00 at 10:00 with pancakes logged: 08:00 is not owed."""
        assert edit_waiver(_history(), DAY, NEW, [PANCAKES]) == {480}

    def test_no_edit_that_day_waives_nothing(self) -> None:
        """The day after, the new schedule applies in full."""
        assert edit_waiver(_history(), "2026-12-06", NEW, [PANCAKES]) == frozenset()

    def test_another_schedule_waives_nothing(self) -> None:
        """A caller judging some other schedule gets no waiver."""
        assert edit_waiver(_history(), DAY, DEFAULT_SCHEDULE, []) == frozenset()

    def test_an_unreadable_edit_time_waives_nothing(self) -> None:
        """Without a readable edit moment there is nothing to anchor on."""
        assert edit_waiver(_history("garbage"), DAY, NEW, []) == frozenset()

    def test_an_edit_stamped_on_another_day_waives_nothing(self) -> None:
        """A synced entry whose stamp is not that day is not a mid-day edit."""
        history = _history("2026-12-04T23:00:00")
        assert edit_waiver(history, DAY, NEW, []) == frozenset()

    def test_the_old_debt_counts_only_meals_before_the_edit(self) -> None:
        """A missed 10:00 under the old schedule keeps 08:00 owed."""
        history = (
            ScheduleEntry("2026-11-21", MealSchedule(600, 1200, 5), "x"),
            ScheduleEntry(DAY, NEW, "2026-12-05T10:20:00"),
        )
        late = {"time": "2026-12-05T10:30:00", "slot": 10}
        no_time = {"slot": 10}
        no_slot = {"time": "2026-12-05T10:00:00"}
        assert edit_waiver(history, DAY, NEW, [late, no_time, no_slot]) == set()
        on_time = {"time": "2026-12-05T10:05:00", "slot": 10}
        assert edit_waiver(history, DAY, NEW, [on_time]) == {480}

    def test_an_offset_edit_stamp_is_read_in_local_time(self) -> None:
        """An offset stamp anchors at the local minute it names."""
        local = datetime(2026, 12, 5, 10, 0).astimezone()
        offset = local.utcoffset() or timedelta()
        stamp = local.astimezone(timezone(offset)).isoformat()
        assert edit_waiver(_history(stamp), DAY, NEW, [PANCAKES]) == {480}


class TestGateAfterAMidDayEdit:
    """End to end: record the edit, log the meal, ask the gate."""

    def test_the_passed_slot_is_not_due(self, monkeypatch: pytest.MonkeyPatch) -> None:
        """Pancakes at 10:00, start moved to 08:00 at 10:00: nothing due at 11:09."""
        now = datetime.now(tz=UTC).astimezone()

        def at(hour: int, minute: int = 0) -> datetime:
            return now.replace(hour=hour, minute=minute, second=0, microsecond=0)

        record_schedule_change(OLD, when=at(0))
        monkeypatch.setattr(_state, "now_local", lambda: at(10))
        log_meal("pancakes", Nutrition(400, 20, 50, 10, 250, "manual"), slot=600)
        record_schedule_change(NEW, when=at(10, 1))
        assert logged_slots_today() == {480, 645}
        assert due_slots(at(11, 9)) == ()
        assert due_slots(at(13, 30)) == (810,)
