"""The CLI's trend, prediction and accuracy blocks (``diet_guard body``).

Split from :mod:`diet_guard._body_report` for the 250-line cap. Renders the
:class:`~diet_guard._body_outlook.Outlook` of a
:class:`~diet_guard._body_view.BodyView` as English lines; the gate's glyph
twin is :mod:`diet_guard._gatelock_body_glyphs_outlook`.
"""

from __future__ import annotations

import textwrap
from typing import TYPE_CHECKING

from diet_guard._body_accuracy import MIN_CALIBRATION_DAYS, WINDOW_DAYS
from diet_guard._body_calc import half_up
from diet_guard._body_energy import activity_label
from diet_guard._body_trend import HORIZON_DAYS, REACHED_HYSTERESIS_KG

if TYPE_CHECKING:
    from diet_guard._body_accuracy import Accuracy
    from diet_guard._body_outlook import Outlook
    from diet_guard._body_trend import Projection
    from diet_guard._body_view import BodyView

__all__ = [
    "accuracy_lines",
    "calibration_need",
    "kg",
    "outlook_lines",
    "range_label",
    "signed",
]

_NAME_W = 18
_WRAP = 88
_MODEL_NOTE = (
    "Model: Hall 2011 energy balance (each kg lost lowers the burn by about "
    "24 kcal/day, so loss slows); the rate is fitted on the range above."
)
_WEEK = 7


def kg(value: float) -> str:
    """A weight to one decimal, trailing ``.0`` dropped: ``65``, ``66.5``."""
    return f"{half_up(value, 1):g}"


def signed(value: float, digits: int = 1) -> str:
    """``value`` half-up with an explicit sign; a rounded zero is ``0.0``."""
    rounded = half_up(value, digits)
    return f"{rounded:+.{digits}f}" if rounded else f"{0.0:.{digits}f}"


def range_label(days: int | None) -> str:
    """``the last 90 days`` or ``all weigh-ins``."""
    return "all weigh-ins" if days is None else f"the last {days} days"


def calibration_need(acc: Accuracy | None) -> str:
    """Why Calibrated is not offered yet."""
    have = 0 if acc is None else acc.weighed_days
    return (
        f"needs {MIN_CALIBRATION_DAYS} food-logged days with a weigh-in in the "
        f"last {WINDOW_DAYS}; have {have}"
    )


def _target_line(outlook: Outlook) -> str:
    if outlook.target_kg is None:
        return "Target weight: not set (set the profile for the ideal default)."
    default = " (default: ideal-weight average, rounded up)"
    note = default if outlook.target_default else " (set)"
    return f"Target weight: {kg(outlook.target_kg)} kg{note}"


def _rate_line(outlook: Outlook, proj: Projection) -> str:
    # The band's slow edge loses least, so it is the larger signed change.
    low = signed(-proj.rate_fast * _WEEK, 2)
    high = signed(-proj.rate_slow * _WEEK, 2)
    return (
        f"Trend change over {range_label(outlook.range_days)} "
        f"({outlook.fit_points} weigh-ins): {signed(-proj.rate * _WEEK, 2)} "
        f"kg/week (95%: {low} to {high})"
    )


def _date_or_far(proj: Projection, days: float | None) -> str:
    if days is None:
        return "not on track"
    return "> 2 y" if days > HORIZON_DAYS else proj.day_after(days)


def _prediction(outlook: Outlook, proj: Projection, target: float) -> list[str]:
    if proj.reached:
        return [f"Target reached: the trend is at or under {kg(target)} kg."]
    lines = []
    if outlook.reached:
        back = kg(target + REACHED_HYSTERESIS_KG)
        lines.append(
            f"Target reached earlier: maintaining until the trend tops {back} kg."
        )
    if proj.days is None:
        level = outlook.equilibrium_kg
        why = (
            "the trend is flat or rising"
            if proj.rate <= 0 or level is None
            else f"at this rate the trend levels off at {kg(level)} kg"
        )
        lines.append(f"Not on track for {kg(target)} kg: {why}.")
    elif outlook.beyond_horizon:
        lines.append(f"Predicted: {kg(target)} kg more than 2 years away (> 2 y).")
    else:
        lines.append(
            f"Predicted: {kg(target)} kg on {proj.day_after(proj.days)} "
            f"(95% range {_date_or_far(proj, proj.days_fast)} to "
            f"{_date_or_far(proj, proj.days_slow)})."
        )
    return lines


def outlook_lines(view: BodyView) -> list[str]:
    """Target weight, trend weight, rate and the predicted target date."""
    outlook = view.outlook
    if outlook is None:
        return ["Trend: no weight logged yet."]
    lines = [_target_line(outlook)]
    newest = max(view.weights)
    lines.append(
        f"Trend weight: {half_up(outlook.trend_kg or 0.0, 1):.1f} kg (smoothed; "
        f"last weigh-in {view.weights[newest]:.1f} kg on {newest})"
    )
    proj, target = outlook.projection, outlook.target_kg
    if target is None:
        return lines
    if proj is None:
        lines.append(
            f"Prediction: needs 3 weigh-ins in {range_label(outlook.range_days)} "
            f"(have {outlook.fit_points})."
        )
        return lines
    lines.append(_rate_line(outlook, proj))
    lines.extend(_prediction(outlook, proj, target))
    lines.extend(
        textwrap.wrap(_MODEL_NOTE, _WRAP, initial_indent="  ", subsequent_indent="  ")
    )
    return lines


def accuracy_lines(view: BodyView) -> list[str]:
    """Each formula's predicted change vs the trend's, and Calibrated."""
    acc = None if view.outlook is None else view.outlook.accuracy
    if acc is None or view.numbers is None:
        return [
            (
                f"Accuracy (last {WINDOW_DAYS} days): no food-logged days with a "
                "weight trend yet."
            )
        ]
    lines = [
        (
            f"Accuracy, last {WINDOW_DAYS} days: {acc.days} food-logged days "
            f"({acc.weighed_days} with a weigh-in)."
        ),
        (
            f"  Actual trend change {signed(acc.actual_kg)} kg; implied "
            f"maintenance {half_up(acc.implied_tdee):.0f} kcal/day."
        ),
        f"  {'Formula':<{_NAME_W}}{'kcal/day':>9}  predicted",
    ]
    for check in acc.checks:
        mark = "  <- closest" if check.choice == acc.closest else ""
        lines.append(
            f"  {activity_label(check.choice):<{_NAME_W}}"
            f"{half_up(check.tdee):>9.0f}  {signed(check.predicted_kg):>6} kg{mark}"
        )
    calibrated = view.numbers.calibrated
    if calibrated is None:
        lines.append(f"Calibrated: not enough data ({calibration_need(acc)}).")
    else:
        lines.append(
            f"Calibrated maintenance: {half_up(calibrated):.0f} kcal/day at "
            f"{kg(view.numbers.at_kg)} kg (--activity calibrated to use it)."
        )
    return lines
