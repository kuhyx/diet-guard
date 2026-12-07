"""The calorie goal the user last picked -- remembered and synced.

Stored as one extra field, ``goal``, on the synced ``profile`` record, so the
sentence "To lose 0.5 kg / week on Moderate eat ..." reads the same on the PC
gate and the phone. Each part is validated on read: an unknown direction,
unit or activity (a peer on a newer version, a typo) falls back to that part
of :data:`~diet_guard._body_energy.DEFAULT_GOAL` rather than breaking the tab.

KEEP IN SYNC WITH ``app/lib/services/body_prefs.dart``.
"""

from __future__ import annotations

from dataclasses import replace

from diet_guard._body_energy import (
    ACTIVITY_CHOICES,
    DEFAULT_GOAL,
    DIRECTIONS,
    MIN_TARGET_KCAL,
    TIME_UNITS,
    WEIGHT_UNITS,
    Goal,
)
from diet_guard._body_store import MAX_KG, MIN_KG, as_number, read_body, set_profile

__all__ = [
    "GOAL_FIELD",
    "TARGET_FIELD",
    "goal_from_json",
    "goal_to_json",
    "saved_goal",
    "saved_target_kg",
    "set_goal",
    "set_target_kg",
    "target_from_raw",
]

GOAL_FIELD = "goal"
# The typed target weight; unset/empty = ``default_target_kg`` (ideal average).
TARGET_FIELD = "target_kg"
_MAX_FLOOR = 6000


def goal_to_json(goal: Goal) -> dict[str, object]:
    """The wire/disk form (short keys)."""
    return {
        "dir": goal.direction,
        "amt": goal.amount,
        "wu": goal.weight_unit,
        "tu": goal.time_unit,
        "act": goal.activity,
        # Optional (older readers ignore them): auto rate and its kcal floor.
        "auto": goal.auto,
        "fl": goal.floor,
    }


def goal_from_json(raw: object) -> Goal:
    """Parse a stored goal part by part, defaulting whatever is unusable."""
    if not isinstance(raw, dict):
        return DEFAULT_GOAL
    amount = as_number(raw.get("amt"))
    goal = DEFAULT_GOAL
    if raw.get("dir") in DIRECTIONS:
        goal = replace(goal, direction=str(raw["dir"]))
    if amount is not None and amount >= 0:
        goal = replace(goal, amount=amount)
    if raw.get("wu") in WEIGHT_UNITS:
        goal = replace(goal, weight_unit=str(raw["wu"]))
    if raw.get("tu") in TIME_UNITS:
        goal = replace(goal, time_unit=str(raw["tu"]))
    if raw.get("act") in ACTIVITY_CHOICES:
        goal = replace(goal, activity=str(raw["act"]))
    if raw.get("auto") is True:
        goal = replace(goal, auto=True)
    floor = as_number(raw.get("fl"))
    if floor is not None and MIN_TARGET_KCAL <= floor <= _MAX_FLOOR:
        goal = replace(goal, floor=int(floor))
    return goal


def saved_goal() -> Goal:
    """The remembered goal (the default until one is saved)."""
    cell = read_body()["profile"].get(GOAL_FIELD)
    return goal_from_json(cell.get("v") if isinstance(cell, dict) else None)


def set_goal(goal: Goal) -> None:
    """Remember (and sync) ``goal``."""
    set_profile(**{GOAL_FIELD: goal_to_json(goal)})


def target_from_raw(raw: object) -> float | None:
    """A stored target weight, or None (= the default) when unset or invalid."""
    kg = as_number(raw)
    return kg if kg is not None and MIN_KG <= kg <= MAX_KG else None


def saved_target_kg() -> float | None:
    """The typed target weight, or None while the default applies."""
    cell = read_body()["profile"].get(TARGET_FIELD)
    return target_from_raw(cell.get("v") if isinstance(cell, dict) else None)


def set_target_kg(kg: float | None) -> None:
    """Remember (and sync) a typed target; None clears it back to the default."""
    set_profile(**{TARGET_FIELD: kg})
