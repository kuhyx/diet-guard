"""Meal plans: whole-day eating plans, stored and synced like the curated bank.

A plan is written once (usually by Claude, for a catering gap or a grocery
order) and read on the phone, so the shape is deliberately plain: an id
(``YYYY-MM-DD`` of the day it was made, plus a suffix when there are more),
a title, the first and last day it covers, and the plan itself as Markdown
text. Nothing here judges or logs food; the plan is a note to follow.

On disk: ``{plan_id: {"title", "from", "to", "text", "t"}}``, where ``t`` is
the edit stamp the last-writer-wins merge compares (see
:mod:`diet_guard.sync_merge._meal_plans`). A deleted plan stays as a
``{"deleted": true, "t": ...}`` tombstone, so a peer that still has it cannot
bring it back on the next tick.
"""

from __future__ import annotations

from datetime import UTC, datetime
import json
import logging

from diet_guard._constants import MEAL_PLANS_FILE

_logger = logging.getLogger(__name__)

#: One plan as stored: title, from, to, text, t (and ``deleted`` for a tombstone).
MealPlan = dict[str, object]

_EPOCH_ISO = "1970-01-01T00:00:00+00:00"


def read_meal_plans() -> dict[str, MealPlan]:
    """Return every stored plan (tombstones included), or ``{}`` on any error."""
    if not MEAL_PLANS_FILE.exists():
        return {}
    try:
        with MEAL_PLANS_FILE.open() as handle:
            plans = json.load(handle)
    except OSError, json.JSONDecodeError:
        _logger.warning("Meal plans file %s is unreadable", MEAL_PLANS_FILE)
        return {}
    if not isinstance(plans, dict):
        return {}
    return {str(key): value for key, value in plans.items() if isinstance(value, dict)}


def write_meal_plans(plans: dict[str, MealPlan]) -> None:
    """Persist ``plans`` verbatim, overwriting the file."""
    MEAL_PLANS_FILE.parent.mkdir(parents=True, exist_ok=True)
    with MEAL_PLANS_FILE.open("w") as handle:
        json.dump(plans, handle, ensure_ascii=False)


def plan_edit_time(plan: MealPlan) -> str:
    """Return ``plan``'s edit stamp, or the epoch when it has none."""
    stamp = plan.get("t")
    return stamp if isinstance(stamp, str) else _EPOCH_ISO


def _now_iso() -> str:
    return datetime.now(tz=UTC).astimezone().isoformat(timespec="seconds")


def visible_plans() -> list[tuple[str, MealPlan]]:
    """Return the live (non-deleted) plans, newest first by first day."""
    live = [
        (pid, plan)
        for pid, plan in read_meal_plans().items()
        if not plan.get("deleted")
    ]
    return sorted(
        live, key=lambda item: (str(item[1].get("from", "")), item[0]), reverse=True
    )


def save_meal_plan(plan_id: str, plan: MealPlan) -> None:
    """Add or replace the plan ``plan_id``, stamping the edit time.

    ``plan`` holds ``title``, ``from``, ``to`` and either ``days`` (the
    structured plan the app shows one row per day) or ``text`` (the older
    free Markdown form); any other key is dropped.
    """
    plans = read_meal_plans()
    kept = {
        key: plan[key] for key in ("title", "from", "to", "text", "days") if key in plan
    }
    plans[plan_id] = kept | {"t": _now_iso()}
    write_meal_plans(plans)


def delete_meal_plan(plan_id: str) -> bool:
    """Tombstone ``plan_id``; returns False when there is no such live plan."""
    plans = read_meal_plans()
    if plan_id not in plans or plans[plan_id].get("deleted"):
        return False
    plans[plan_id] = {"deleted": True, "t": _now_iso()}
    write_meal_plans(plans)
    return True
