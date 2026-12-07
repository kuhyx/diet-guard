"""The gate's trend, prediction and accuracy blocks -- glyphs and numbers.

The text-free twin of :mod:`diet_guard._body_report_outlook` (the CLI's
English lines), split from :mod:`diet_guard._gatelock_body_glyphs` for the
250-line cap. Same numbers through the same ``half_up``.
"""

from __future__ import annotations

from datetime import date
from typing import TYPE_CHECKING

from diet_guard import _gatelock_glyphs as g
from diet_guard._body_accuracy import MIN_CALIBRATION_DAYS, WINDOW_DAYS
from diet_guard._body_calc import half_up
from diet_guard._body_report_outlook import kg, signed
from diet_guard._body_trend import HORIZON_DAYS
from diet_guard._gatelock_body_glyphs import ACTIVITY, CALIBRATED_GLYPH
from diet_guard._gatelock_body_projection import FAR, OFF_TRACK, REACHED, TARGET

if TYPE_CHECKING:
    from diet_guard._body_trend import Projection
    from diet_guard._body_view import BodyView

__all__ = ["TREND", "accuracy_glyphs", "outlook_glyphs"]

# The smoothed trend weight.
TREND = "∿"
_WEEK = 7
_GLYPH_W = 7


def _kcal(value: float) -> str:
    return f"{half_up(value):.0f}"


def _dmy(iso: str) -> str:
    """``2027-04-11`` -> ``11.04.2027``."""
    return date.fromisoformat(iso).strftime("%d.%m.%Y")


def _when(proj: Projection, days: float | None) -> str:
    if days is None:
        return g.INFINITE
    return FAR if days > HORIZON_DAYS else _dmy(proj.day_after(days))


def _prediction(proj: Projection) -> str:
    if proj.reached:
        return REACHED
    if proj.days is None:
        return OFF_TRACK
    if proj.days > HORIZON_DAYS:
        return f"→ {FAR}"
    band = f"{_when(proj, proj.days_fast)}{g.DASH}{_when(proj, proj.days_slow)}"
    return f"→ {_dmy(proj.day_after(proj.days))}  ({band})"


def outlook_glyphs(view: BodyView) -> list[str]:
    """Target (◎ = the ideal default), trend, weekly rate and the date."""
    outlook = view.outlook
    if outlook is None:
        return [f"{TREND} {g.NO_VALUE} kg"]
    lines = []
    if outlook.target_kg is not None:
        source = g.IDEAL if outlook.target_default else g.EDIT
        lines.append(f"{TARGET} {kg(outlook.target_kg)} kg {source}")
    lines.append(f"{TREND} {kg(outlook.trend_kg or 0.0)} kg")
    proj = outlook.projection
    if outlook.target_kg is None:
        return lines
    if proj is None:
        lines.append(f"{g.AMOUNT} {g.TIMES}{outlook.fit_points} < 3")
        return lines
    week = g.SPAN["week"]
    low = signed(-proj.rate_fast * _WEEK, 2)
    high = signed(-proj.rate_slow * _WEEK, 2)
    lines.append(f"{signed(-proj.rate * _WEEK, 2)} kg/{week}  ({low}{g.DASH}{high})")
    lines.append(_prediction(proj))
    return lines


def accuracy_glyphs(view: BodyView) -> list[str]:
    """Days used, actual vs predicted change per formula, and Calibrated."""
    acc = None if view.outlook is None else view.outlook.accuracy
    if acc is None or view.numbers is None:
        return [f"{g.CLOCK} {g.EMPTY}"]
    lines = [
        f"{g.CLOCK} {WINDOW_DAYS}  {g.FOOD} {acc.days}  {g.AMOUNT} {acc.weighed_days}",
        f"{TREND} {signed(acc.actual_kg)} kg   = {_kcal(acc.implied_tdee)} kcal",
    ]
    for check in acc.checks:
        mark = f" {g.OK}" if check.choice == acc.closest else ""
        lines.append(
            f"  {ACTIVITY.get(check.choice, check.choice):<{_GLYPH_W}}"
            f"{_kcal(check.tdee):>6}  {signed(check.predicted_kg):>5} kg{mark}"
        )
    calibrated = view.numbers.calibrated
    if calibrated is None:
        lines.append(
            f"{CALIBRATED_GLYPH} {g.EMPTY}  {acc.weighed_days}/{MIN_CALIBRATION_DAYS}"
        )
    else:
        lines.append(f"{CALIBRATED_GLYPH} {_kcal(calibrated)} kcal")
    return lines
