"""Pure meal-slot arithmetic for the diet_guard gate.

This module is deliberately I/O-free and clock-free: every function is a total
function of its ``now`` and ``schedule`` arguments, so the fiddly time-of-day
edges (07:59 vs 08:00, the 20:00->22:00 tail, the midnight reset) are
exhaustively unit-testable without mocking the filesystem or the wall clock.
The stateful "which slots have I actually logged?" question lives in
:mod:`diet_guard._state`; the two are composed in :mod:`diet_guard._gate`.

A "slot" is the *minute of day* (``0..1439``) at which a meal checkpoint opens
(480, 720, 960, 1200 -- 08:00, 12:00, 16:00, 20:00 -- by default).  A slot is
*elapsed* once its minute has arrived and we are still inside the daily
enforcement window; an elapsed slot with no logged meal is what makes the gate
fire.  How a log entry records its slot on the wire, and how the old
hour-valued ``slot`` field is read back, lives in :mod:`diet_guard._slot_wire`.

Logged meals are *assigned* to the day's slots one-to-one, each as near its
recorded slot minute as the others allow (:func:`satisfied_slots`), not only
by exact match.  That is how meals logged under an old schedule (or old
hour-valued entries) still fill the new slots after the eating window moves --
nothing on disk is ever rewritten.

``schedule`` is a required argument on every function here, deliberately: it
used to be read from module constants, and a default would let a call site that
was missed during a refactor keep deriving the old fixed hours on one device
only.  That is the split brain this design exists to prevent -- a slot one
device offers and the other does not is a checkpoint that can never be
satisfied.  Making it required lets mypy enumerate the call sites instead.
Callers resolve the value at the impure edge, mirroring how
:mod:`diet_guard._daystatus` takes an explicit budget schedule.

KEEP IN SYNC WITH ``packages/diet_guard/lib/models/slot.dart``; the shared vectors in
``tests/fixtures/meal_schedule_vectors/`` gate the two.
"""

from __future__ import annotations

from datetime import date, datetime, time
from typing import TYPE_CHECKING

from diet_guard._meal_schedule import MINUTES_PER_DAY

if TYPE_CHECKING:
    from collections.abc import Iterable
    from collections.abc import Set as AbstractSet

    from diet_guard._meal_schedule import MealSchedule


def minute_of_day(now: datetime) -> int:
    """Return ``now``'s minute of day, ``0..1439`` (seconds are ignored)."""
    return now.hour * 60 + now.minute


def day_slots(schedule: MealSchedule) -> tuple[int, ...]:
    """Return the meal-slot minutes for a day, e.g. ``(480, 720, 960, 1200)``.

    Args:
        schedule: The eating window and meal count to derive slots from.

    Returns:
        The slot minutes in ascending order.
    """
    return schedule.slots()


def within_enforcement_window(now: datetime, schedule: MealSchedule) -> bool:
    """Return True if ``now`` is inside the daily slot-enforcement window.

    Outside ``[first_slot, enforcement_end)`` the gate never fires, so unlogged
    slots lapse overnight instead of trapping you at 03:00.

    Args:
        now: Reference local time.
        schedule: The schedule in force for that day.

    Returns:
        True if slot enforcement is active at ``now``.
    """
    minute = minute_of_day(now)
    return schedule.slots()[0] <= minute < schedule.enforcement_end_minute


def elapsed_slots(now: datetime, schedule: MealSchedule) -> tuple[int, ...]:
    """Return today's slots whose minute has arrived as of ``now``.

    Empty outside the enforcement window (before the first slot, or after the
    overnight cutoff), so the caller never has to special-case the night.

    Args:
        now: Reference local time.
        schedule: The schedule in force for that day.

    Returns:
        The elapsed slot minutes, ascending (possibly empty).
    """
    return _elapsed_at(minute_of_day(now), schedule)


def _elapsed_at(minute: int, schedule: MealSchedule) -> tuple[int, ...]:
    """Return :func:`elapsed_slots` for a bare minute of day."""
    slots = day_slots(schedule)
    if not slots[0] <= minute < schedule.enforcement_end_minute:
        return ()
    return tuple(slot for slot in slots if slot <= minute)


def missing_slots(
    now: datetime, logged: set[int], schedule: MealSchedule
) -> tuple[int, ...]:
    """Return elapsed slots that have not been satisfied by a logged meal.

    Args:
        now: Reference local time.
        logged: The slot minutes already covered by today's log -- normally
            :func:`satisfied_slots` of the entries' slot minutes.
        schedule: The schedule in force for that day.

    Returns:
        The unsatisfied elapsed slot minutes, ascending (empty == nothing due).
    """
    return tuple(slot for slot in elapsed_slots(now, schedule) if slot not in logged)


def current_slot(now: datetime, schedule: MealSchedule) -> int | None:
    """Return the most recent elapsed slot as of ``now``, or None.

    Reports the schedule position only.  Tagging a *log* with a slot goes
    through :func:`slot_for_log`, which additionally clamps off-hours meals
    instead of returning None.

    Args:
        now: Reference local time.
        schedule: The schedule in force for that day.

    Returns:
        The latest elapsed slot minute, or None when none have elapsed yet.
    """
    elapsed = elapsed_slots(now, schedule)
    return elapsed[-1] if elapsed else None


def slot_for_log(now: datetime, schedule: MealSchedule) -> int:
    """Return the slot a meal logged at ``now`` should be attributed to.

    CLAMP RULE (keep byte-identical with ``slot.dart``'s ``slotForLog``): before
    the first slot, clamp to the first slot; after the enforcement window ends,
    clamp to the last slot; behaviour inside a window is unchanged.  Both
    languages must reach each answer by the *same* branch, not merely agree on
    the value -- the shared fixture pins every minute edge for exactly that
    reason.

    Unlike :func:`current_slot` this never returns None, which is the point: an
    off-hours meal used to satisfy no slot at all, so eating at 07:30 or 22:30
    still left the gate firing for that checkpoint.  Attribution is deliberately
    separate from :func:`elapsed_slots`/:func:`missing_slots` -- widening *those*
    would instead make every slot fall due at the end of the day.

    Args:
        now: Reference local time.
        schedule: The schedule in force for that day.

    Returns:
        The slot minute to tag the log with.
    """
    slots = day_slots(schedule)
    if minute_of_day(now) < slots[0]:
        return slots[0]
    current = current_slot(now, schedule)
    return current if current is not None else slots[-1]


def nearest_slot(minute: int, schedule: MealSchedule) -> int:
    """Return the slot closest to ``minute``; an exact tie goes to the earlier.

    The tie rule is part of the cross-language contract: ``min`` keeps the
    first minimal element of the ascending slots, and the Dart loop replaces
    its best only on a strictly smaller distance.
    """
    return min(day_slots(schedule), key=lambda slot: abs(slot - minute))


def satisfied_slots(
    entry_minutes: Iterable[int],
    schedule: MealSchedule,
    waived: AbstractSet[int] = frozenset(),
) -> set[int]:
    """Return the slots covered by meals recorded at ``entry_minutes``.

    ``waived`` slots (:func:`waived_slots`) are left out of the assignment, so
    no meal is spent on a checkpoint that is not owed anyway.

    Each *distinct* recorded slot minute claims its own slot: the assignment
    is one-to-one, covers as many slots as there are distinct minutes (or
    slots, if fewer), and among those minimises the total distance.  So after
    the eating window moves, five meals logged under the old schedule still
    fill five checkpoints instead of two of them snapping onto one slot and
    re-opening another (kuhy, 2026-12-05: "logged meals do not get moved to
    time slots").

    Identical minutes collapse first, so a double breakfast logged for one
    slot still does not also clear lunch.  When every minute's nearest slot is
    distinct this is exactly :func:`nearest_slot` per minute.

    The assignment is a DP over the sorted minutes and slots (an optimal 1-D
    matching never crosses); ``best[i][j]`` is ``(matched, -distance)`` for
    ``minutes[i:]`` against ``slots[j:]``.  The walk back prefers, in order,
    matching, skipping the slot, skipping the minute -- so an exact tie still
    goes to the earlier slot.  Integer-only and mirrored step for step by
    ``satisfiedSlots`` in Dart; the shared vectors gate the two.
    """
    minutes = sorted(set(entry_minutes))
    slots = tuple(slot for slot in day_slots(schedule) if slot not in waived)
    rows, cols = len(minutes), len(slots)
    best = [[(0, 0)] * (cols + 1) for _ in range(rows + 1)]
    for i in reversed(range(rows)):
        for j in reversed(range(cols)):
            best[i][j] = max(
                _matched(best, minutes, slots, i, j), best[i][j + 1], best[i + 1][j]
            )
    satisfied: set[int] = set()
    i = j = 0
    while i < rows and j < cols:
        if _matched(best, minutes, slots, i, j) == best[i][j]:
            satisfied.add(slots[j])
            i, j = i + 1, j + 1
        elif best[i][j + 1] == best[i][j]:
            j += 1
        else:
            i += 1
    return satisfied


def _matched(
    best: list[list[tuple[int, int]]],
    minutes: list[int],
    slots: tuple[int, ...],
    i: int,
    j: int,
) -> tuple[int, int]:
    """Return ``best[i][j]``'s score if ``minutes[i]`` takes ``slots[j]``."""
    matched, score = best[i + 1][j + 1]
    return matched + 1, score - abs(minutes[i] - slots[j])


def waived_slots(
    edit_minute: int,
    before: MealSchedule,
    after: MealSchedule,
    pre_edit_minutes: Iterable[int],
) -> frozenset[int]:
    """Return the slots of ``after`` that are not owed on the day of an edit.

    Moving the eating window's start earlier during the day creates slots that
    had already passed when the edit was saved -- overdue the moment they
    exist, with no meal that could have been logged for them (kuhy,
    2026-12-05: 10:30 -> 08:00 at 10:00 opened 08:00 as "no meal logged").
    So on the edit day those slots are skipped; the next day applies the new
    schedule in full.

    It must not double as a way to clear a missed checkpoint, so the old
    schedule's debt carries over: the slots ``before`` had elapsed at the edit
    and the meals logged until then did not cover (:func:`satisfied_slots`
    over ``pre_edit_minutes``) stay owed.  That many of ``after``'s
    pre-edit slots -- the latest ones -- are kept; only the earlier rest is
    waived.

    Args:
        edit_minute: Minute of day the edit was saved.
        before: The schedule in force before the edit.
        after: The schedule the edit saved (in force for the rest of the day).
        pre_edit_minutes: Slot minutes of the meals logged before the edit.

    Returns:
        The waived slot minutes of ``after`` (empty when nothing is skipped).
    """
    passed = _elapsed_at(edit_minute, after)
    covered = satisfied_slots(pre_edit_minutes, before)
    owed = sum(1 for slot in _elapsed_at(edit_minute, before) if slot not in covered)
    return frozenset(passed[: max(0, len(passed) - owed)])


def resolve_future_when(
    date_str: str, slot_minute: int, schedule: MealSchedule, now: datetime
) -> datetime:
    """Build a tz-aware datetime for a meal pre-logged against a future slot.

    Lets a caller (the CLI's ``--date`` flag, or the app's future-date picker)
    turn a user-picked date+slot into the ``when`` that
    :func:`diet_guard._state.log_meal` expects, with the same validation on
    both platforms. Still clock-free per the module's own rule: ``now`` is
    supplied by the caller rather than read here.

    Args:
        date_str: The chosen date as ``YYYY-MM-DD``.
        slot_minute: The chosen slot; must be one of ``schedule``'s slots.
        schedule: The schedule in force, used to validate ``slot_minute``.
        now: Reference local time, used to reject a non-future date.

    Returns:
        A tz-aware datetime combining ``date_str`` and ``slot_minute``, in
        ``now``'s timezone.

    Raises:
        ValueError: ``date_str`` doesn't parse, ``slot_minute`` isn't a slot,
            or the resulting date isn't strictly after ``now``'s date.
    """
    try:
        parsed_date = date.fromisoformat(date_str)
    except ValueError as exc:
        msg = f"invalid date {date_str!r}, expected YYYY-MM-DD"
        raise ValueError(msg) from exc
    slots = day_slots(schedule)
    if slot_minute not in slots:
        labels = ", ".join(slot_label(slot) for slot in slots)
        msg = f"{slot_label(slot_minute)} is not a meal slot; choose one of {labels}"
        raise ValueError(msg)
    if parsed_date <= now.date():
        msg = f"{date_str} is not a future date"
        raise ValueError(msg)
    clock = time(hour=slot_minute // 60, minute=slot_minute % 60)
    return datetime.combine(parsed_date, clock, tzinfo=now.tzinfo)


def slot_label(minute: int) -> str:
    """Return a human ``HH:MM`` label for a slot minute, e.g. ``"07:15"``."""
    wrapped = minute % MINUTES_PER_DAY
    return f"{wrapped // 60:02d}:{wrapped % 60:02d}"
