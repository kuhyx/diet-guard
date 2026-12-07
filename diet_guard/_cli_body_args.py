"""Argument parsers for the Body commands (``body``, ``weight``, ...).

Split from :mod:`diet_guard._cli_body` for the 250-line cap.
"""

from __future__ import annotations

import argparse
from datetime import date

from diet_guard._body_energy import (
    ACTIVITY_CHOICES,
    DIRECTIONS,
    TIME_UNITS,
    WEIGHT_UNITS,
)
from diet_guard._week_plan import WEEKDAYS

__all__ = ["register_body_subparsers"]


def _iso_date(text: str) -> str:
    """Argparse type: a ``YYYY-MM-DD`` date, normalised."""
    try:
        return date.fromisoformat(text).isoformat()
    except ValueError as exc:
        msg = f"not a YYYY-MM-DD date: {text!r}"
        raise argparse.ArgumentTypeError(msg) from exc


def _day_kcal(text: str) -> tuple[int, int]:
    """Argparse type: ``mon=2500`` -> ``(0, 2500)``."""
    name, _, kcal = text.partition("=")
    names = [w.lower() for w in WEEKDAYS]
    if name.lower()[:3] not in names or not kcal.isdigit():
        msg = f"expected e.g. mon=2500, got {text!r}"
        raise argparse.ArgumentTypeError(msg)
    return names.index(name.lower()[:3]), int(kcal)


def register_body_subparsers(sub: argparse._SubParsersAction) -> None:
    """Register ``body``, ``weight``, ``profile`` and ``plan-week``."""
    body = sub.add_parser("body", help="Calorie target, BMI, ideal weight, workouts.")
    body.add_argument("--direction", choices=DIRECTIONS, help="lose, maintain or gain.")
    body.add_argument("--amount", type=float, help="how much, e.g. 0.5.")
    body.add_argument(
        "--weight-unit", choices=list(WEIGHT_UNITS), help="kg, lb, g, st."
    )
    body.add_argument("--time-unit", choices=list(TIME_UNITS), help="per day/week/...")
    body.add_argument("--activity", choices=ACTIVITY_CHOICES, help="activity level.")
    body.add_argument(
        "--auto",
        action=argparse.BooleanOptionalAction,
        default=None,
        help="lose at the largest rate keeping the target >= the floor.",
    )
    body.add_argument("--floor", type=int, help="the auto rate's kcal floor.")
    body.add_argument("--at", type=float, help="compute the target at this kg.")
    body.add_argument(
        "--target-kg", type=float, help="save a target weight (0 = the default)."
    )
    body.add_argument("--save", action="store_true", help="remember this goal.")
    fat = sub.add_parser("bodyfat", help="Log (or list) body fat %%.")
    fat.add_argument("pct", nargs="?", type=float, help="body fat in %%.")
    fat.add_argument("--date", type=_iso_date, help="day (default today).")
    fat.add_argument("--delete", action="store_true", help="delete that day.")
    weight = sub.add_parser("weight", help="Log (or list) body weight.")
    weight.add_argument("kg", nargs="?", type=float, help="weight in kg.")
    weight.add_argument("--date", type=_iso_date, help="day (default today).")
    weight.add_argument("--delete", action="store_true", help="delete that day.")
    prof = sub.add_parser("profile", help="Set birth date, height and sex.")
    prof.add_argument("--birth", type=_iso_date, help="YYYY-MM-DD.")
    prof.add_argument("--height", type=float, help="height in cm.")
    prof.add_argument("--sex", choices=("m", "f"), help="for the BMR constant.")
    plan = sub.add_parser(
        "plan-week", help="kcal per remaining day for a weekly average."
    )
    plan.add_argument("--target", type=int, help="average kcal/day (default: budget).")
    plan.add_argument(
        "--day", type=_day_kcal, action="append", default=[], help="mon=2500"
    )
