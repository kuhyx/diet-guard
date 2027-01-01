"""Which slot a meal eaten a little *before* the next checkpoint belongs to.

``slot_for_log`` tags a meal with the last checkpoint that passed.  Eat at
13:10 with 10:45 already logged, and the meal lands on 10:45 a second time:
at 13:30 the gate asks for a meal that is in the log.  Logging before or while
eating is what the app wants, so that must not be punished.

The rule: when the last passed slot is already covered and the next one is
near, the meal belongs to the next one.  An uncovered slot always goes first.
``slot_for_log`` itself is unchanged, and :func:`satisfied_slots` needs
nothing: an entry may already claim a slot that has not opened yet.

KEEP IN SYNC WITH ``packages/diet_guard/lib/models/slot_early.dart``; the ``early`` section of
``tests/fixtures/meal_schedule_vectors/`` gates the two.
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from diet_guard._slots import day_slots, minute_of_day, slot_for_log

if TYPE_CHECKING:
    from collections.abc import Set as AbstractSet
    from datetime import datetime

    from diet_guard._meal_schedule import MealSchedule

#: How long before a checkpoint a meal may already count for it.
EARLY_MINUTES = 60


def slot_for_meal(
    now: datetime, logged: AbstractSet[int], schedule: MealSchedule
) -> int:
    """Return the slot a meal logged at ``now`` should be attributed to.

    The next slot takes over from :func:`slot_for_log`'s only when that one is
    in ``logged``, at most :data:`EARLY_MINUTES` are left, and the next slot is
    strictly the nearer of the two (so a second breakfast on a tight schedule
    does not clear lunch).

    Args:
        now: Reference local time.
        logged: The slots today's log covers (``logged_slots_today``).
        schedule: The schedule in force for that day.
    """
    base = slot_for_log(now, schedule)
    later = [slot for slot in day_slots(schedule) if slot > base]
    if base not in logged or not later:
        return base
    minute = minute_of_day(now)
    left = later[0] - minute
    return later[0] if left <= EARLY_MINUTES and left < minute - base else base
