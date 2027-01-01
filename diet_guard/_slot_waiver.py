"""Which of a day's slots a same-day schedule edit leaves unowed.

The rule itself is pure slot arithmetic (:func:`diet_guard._slots.waived_slots`);
this module only digs its inputs out of the schedule history and the day's log:
when the day's schedule entry was saved, what applied before it, and which
meals were already logged by then.

Every input is an argument, so it stays clock-free and file-free like
:mod:`diet_guard._slots`; :func:`diet_guard._state_today.logged_slots_today`
supplies the real history and log.

KEEP IN SYNC WITH ``packages/diet_guard/lib/services/slot_waiver.dart``.
"""

from __future__ import annotations

from datetime import datetime
from typing import TYPE_CHECKING

from diet_guard._meal_schedule_store import schedule_for_day
from diet_guard._slot_wire import entry_slot_minute
from diet_guard._slots import minute_of_day, waived_slots

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping

    from diet_guard._meal_schedule import MealSchedule
    from diet_guard._meal_schedule_store import ScheduleEntry


def local_wall_time(stamp: object) -> datetime | None:
    """Return an ISO-8601 ``stamp`` as a naive local wall-clock time.

    An offset-carrying stamp (the PC's) is converted to local time; a naive
    one (the phone's ``toIso8601String`` of a local ``DateTime``) already is.
    Anything unparsable is None.
    """
    if not isinstance(stamp, str):
        return None
    try:
        moment = datetime.fromisoformat(stamp)
    except ValueError:
        return None
    if moment.tzinfo is None:
        return moment
    return moment.astimezone().replace(tzinfo=None)


def edit_waiver(
    history: tuple[ScheduleEntry, ...],
    day: str,
    schedule: MealSchedule,
    entries: Iterable[Mapping[str, object]],
) -> frozenset[int]:
    """Return the slots of ``schedule`` not owed on ``day`` after a same-day edit.

    Empty unless ``history`` holds an entry effective from ``day`` itself,
    saved on that day, whose schedule is ``schedule``.  A meal with no
    readable ``time`` is not counted as logged before the edit, which can only
    keep more slots owed -- the fail-closed direction.

    Args:
        history: The schedule history, ascending by ``effective_from``.
        day: ``YYYY-MM-DD``, the day being judged.
        schedule: The schedule in force on ``day``.
        entries: That day's decoded log entries.

    Returns:
        The waived slot minutes (see :func:`diet_guard._slots.waived_slots`).
    """
    edit = next((entry for entry in history if entry.effective_from == day), None)
    if edit is None or edit.schedule != schedule:
        return frozenset()
    edited = local_wall_time(edit.edited_at)
    if edited is None or edited.date().isoformat() != day:
        return frozenset()
    earlier = tuple(entry for entry in history if entry.effective_from != day)
    pre_edit = [
        minute
        for entry in entries
        if (logged := local_wall_time(entry.get("time"))) is not None
        and logged <= edited
        and (minute := entry_slot_minute(entry)) is not None
    ]
    return waived_slots(
        minute_of_day(edited), schedule_for_day(earlier, day), schedule, pre_edit
    )
