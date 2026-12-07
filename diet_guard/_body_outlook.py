"""Where the weight is heading -- the target, trend, prediction and accuracy.

Glue between the pure services (:mod:`._body_trend`, :mod:`._body_accuracy`)
and the two Body surfaces (``diet_guard body`` and the gate's Body tab), so
both pick the same target, fit the same range and judge "reached" the same
way. Local reads only.

* **Target weight** -- the typed one (``_body_prefs.saved_target_kg``), else
  the ideal-weight average rounded up (``_body_calc.default_target_kg``).
* **Range** -- the rate is fitted on the weigh-ins of the chart's selected
  range; :data:`DEFAULT_RANGE_DAYS` is the phone chart's default
  (``app/lib/widgets/body/weight_chart.dart``: ``_days = 90``), and the CLI
  always uses it.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta
from typing import TYPE_CHECKING

from diet_guard._body_calc import default_target_kg
from diet_guard._body_prefs import saved_target_kg
from diet_guard._body_trend import (
    HORIZON_DAYS,
    TAU_DAYS,
    daily_trend,
    project,
    target_reached,
)
from diet_guard._daystatus import day_total_kcal
from diet_guard._state import load_log

if TYPE_CHECKING:
    from diet_guard._body_accuracy import Accuracy
    from diet_guard._body_trend import Projection
    from diet_guard._budget_biometrics import Biometrics

__all__ = [
    "DEFAULT_RANGE_DAYS",
    "Outlook",
    "build_outlook",
    "effective_target",
    "kcal_by_day",
    "series_in_range",
]

DEFAULT_RANGE_DAYS = 90


def series_in_range(
    series: list[tuple[str, float]], today: date, days: int | None
) -> list[tuple[str, float]]:
    """The points of ``series`` within the last ``days`` days (all when None).

    Same cut as the phone's ``seriesInRange``: on or after ``today - days``.
    """
    if days is None:
        return list(series)
    first = (today - timedelta(days=days)).isoformat()
    return [(day, kg) for day, kg in series if day >= first]


def effective_target(bio: Biometrics | None) -> tuple[float | None, bool]:
    """``(target kg, is the default)``; ``(None, True)`` without a profile."""
    typed = saved_target_kg()
    if typed is not None:
        return typed, False
    return (None if bio is None else default_target_kg(bio)), True


def kcal_by_day() -> dict[str, float]:
    """Logged food kcal per day (an unlogged day is absent, not zero)."""
    log = load_log()
    return {day: day_total_kcal(log, day) for day in log}


@dataclass(frozen=True)
class Outlook:
    """The weight's trend and where it is heading.

    Attributes:
        target_kg: The target weight, or None (no profile and none typed).
        target_default: Whether ``target_kg`` is the ideal-average default.
        trend: The smoothed trend, one point per day, oldest first.
        projection: The projection to the target, or None without a target
            or under three weigh-ins in the range.
        reached: Auto-maintain is on (the trend reached the target).
        accuracy: The formula check, or None without data.
        range_days: The range the rate is fitted on (None = everything).
        fit_points: Weigh-ins in that range.
    """

    target_kg: float | None
    target_default: bool
    trend: tuple[tuple[str, float], ...]
    projection: Projection | None
    reached: bool
    accuracy: Accuracy | None
    range_days: int | None
    fit_points: int

    @property
    def trend_kg(self) -> float | None:
        """Today's trend weight (the last one), or None."""
        return self.trend[-1][1] if self.trend else None

    @property
    def beyond_horizon(self) -> bool:
        """The central prediction lies more than two years out."""
        days = None if self.projection is None else self.projection.days
        return days is not None and days > HORIZON_DAYS

    @property
    def equilibrium_kg(self) -> float | None:
        """Where the trend levels off at the fitted rate (Hall), or None."""
        proj = self.projection
        return None if proj is None else proj.start_kg - proj.rate * TAU_DAYS


def build_outlook(
    series: list[tuple[str, float]],
    today: date,
    days: int | None,
    target: tuple[float | None, bool],
    accuracy: Accuracy | None,
) -> Outlook:
    """Trend, projection and auto-maintain for ``series`` (oldest first)."""
    kg, is_default = target
    fitted = series_in_range(series, today, days)
    return Outlook(
        target_kg=kg,
        target_default=is_default,
        trend=tuple(daily_trend(series)),
        projection=None if kg is None else project(series, fitted, kg),
        reached=kg is not None and target_reached(series, kg),
        accuracy=accuracy,
        range_days=days,
        fit_points=len(fitted),
    )
