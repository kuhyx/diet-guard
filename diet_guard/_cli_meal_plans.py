"""``meal-plan``: list, show, add or delete the synced meal plans.

Plans are mostly written by Claude after a grocery/catering order
(``~/.claude/tools/delio-order``), as a Markdown file, and read in the app's
Meal plans tab. ``add`` publishes straight away, like the Body edits, so the
phone sees the plan without waiting for the next meal.
"""

from __future__ import annotations

import json
from pathlib import Path
import re
from typing import TYPE_CHECKING

from diet_guard._meal_plans import (
    delete_meal_plan,
    read_meal_plans,
    save_meal_plan,
    visible_plans,
)
from diet_guard._sync_events import publish_after_log

if TYPE_CHECKING:
    import argparse
    from collections.abc import Callable

_DAY = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def register_meal_plan_subparser(sub: argparse._SubParsersAction) -> None:
    """Register ``meal-plan [list|show ID|add FILE|delete ID]``."""
    plan = sub.add_parser("meal-plan", help="List, show, add or delete meal plans.")
    plan.add_argument(
        "action", nargs="?", default="list", choices=["list", "show", "add", "delete"]
    )
    plan.add_argument(
        "target", nargs="?", help="plan id (show/delete) or Markdown file (add)."
    )
    plan.add_argument(
        "--id", dest="plan_id", help="plan id for add (default: the file name)."
    )
    plan.add_argument(
        "--title", help="title for add (default: the file's first # heading)."
    )
    plan.add_argument("--from", dest="first_day", help="first day covered, YYYY-MM-DD.")
    plan.add_argument("--to", dest="last_day", help="last day covered, YYYY-MM-DD.")


def _title_of(text: str, fallback: str) -> str:
    for line in text.splitlines():
        if line.startswith("# "):
            return line[2:].strip()
    return fallback


def _structured(text: str) -> dict[str, object]:
    """Return a JSON plan's fields, or ``{}`` when it is not one.

    A JSON plan is ``{"title", "from", "to", "days": [{"day": "YYYY-MM-DD",
    "meals": [{"name", "kcal", "protein_g", "fat_g", "carbs_g"}]}]}``; meal
    *i* is eaten at slot *i* of that day's meal schedule, which the app shows.
    """
    try:
        raw = json.loads(text)
    except json.JSONDecodeError:
        return {}
    if not isinstance(raw, dict) or not isinstance(raw.get("days"), list):
        return {}
    return raw


def _add(emit: Callable[[str], None], args: argparse.Namespace) -> int:
    if not args.target:
        emit("add needs a Markdown file.")
        return 1
    path = Path(args.target)
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        emit(f"cannot read {path}: {exc.strerror}")
        return 1
    plan_id = args.plan_id or path.stem
    structured: dict[str, object] = {}
    if path.suffix == ".json":
        structured = _structured(text)
        if not structured:
            emit(f"{path} is not a plan: want {{title, from, to, days: [...]}}.")
            return 1
    first = args.first_day or str(
        structured.get("from") or (plan_id[:10] if _DAY.match(plan_id[:10]) else "")
    )
    last = args.last_day or str(structured.get("to") or first)
    if not (_DAY.match(first) and _DAY.match(last)) or last < first:
        emit("give --from/--to as YYYY-MM-DD (or name the file after the first day).")
        return 1
    title = args.title or str(structured.get("title") or _title_of(text, plan_id))
    plan: dict[str, object] = {"title": title, "from": first, "to": last}
    if structured:
        plan["days"] = structured["days"]
    else:
        plan["text"] = text
    save_meal_plan(plan_id, plan)
    emit(f"saved meal plan {plan_id} ({first} .. {last}): {title}")
    failure = publish_after_log()
    if failure is not None:
        emit(f"saved locally, not yet published ({failure}).")
    return 0


def cmd_meal_plan(emit: Callable[[str], None], args: argparse.Namespace) -> int:
    """Run one ``meal-plan`` action; returns the exit code."""
    if args.action == "add":
        return _add(emit, args)
    if args.action in {"show", "delete"}:
        plan = read_meal_plans().get(args.target or "")
        if plan is None or plan.get("deleted"):
            emit(f"no meal plan {args.target!r}.")
            return 1
        if args.action == "delete":
            delete_meal_plan(args.target)
            emit(f"deleted meal plan {args.target}.")
            publish_after_log()
            return 0
        emit(str(plan.get("text", "")))
        return 0
    plans = visible_plans()
    if not plans:
        emit("no meal plans yet.")
    for plan_id, plan in plans:
        emit(f"{plan_id}  {plan.get('from')} .. {plan.get('to')}  {plan.get('title')}")
    return 0
