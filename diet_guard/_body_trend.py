"""Weight trend, the projection to the target weight, and auto-maintain.

* **Trend** -- the Hacker's Diet moving average (Walker): every calendar day
  from the first weigh-in to the last, weights linearly interpolated over the
  gaps, ``trend += 10 % x (weight - trend)``. It smooths out water and food
  swings so a day's jump does not move the prediction.
* **Rate** -- an ordinary least-squares line through the weigh-ins of the
  selected chart range, with the slope's standard error (95 % band = 1.96 SE).
* **Projection** -- Hall's energy-balance rule (Hall et al. 2011, *Lancet*
  378:826; NIH Body Weight Planner): every kg lost lowers daily expenditure by
  about 100 kJ (24 kcal), so at a fixed intake the weight approaches an
  equilibrium exponentially instead of falling in a straight line (the
  "7700 kcal = 1 kg forever" rule, Thomas et al. 2013, overstates long-term
  loss). With ``tau = 7700 / 24`` days and today's rate ``r0``:
  ``W(t) = W0 - r0 x tau x (1 - e^(-t / tau))``, so the target ``T`` is met at
  ``t* = -tau x ln(1 - (W0 - T) / (r0 x tau))`` -- or never, when the
  equilibrium ``W0 - r0 x tau`` is at or above ``T``.
* **Auto-maintain** -- a walk over the whole trend: switch to maintain when
  the trend reaches the target, back to lose once it is more than 1 kg above.

Mirrored in ``packages/diet_guard/lib/services/body_trend.dart``; gated by the shared
``tests/fixtures/body_trend.json``.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta
import math

from diet_guard._body_energy import KCAL_PER_KG

__all__ = [
    "ADAPT_KCAL_PER_KG",
    "HORIZON_DAYS",
    "REACHED_HYSTERESIS_KG",
    "TAU_DAYS",
    "Fit",
    "Projection",
    "daily_trend",
    "days_to_target",
    "fit_rate",
    "project",
    "target_reached",
    "weight_at",
]

TREND_ALPHA = 0.1
# Hall 2011: ~100 kJ/day less expenditure per kg lost.
ADAPT_KCAL_PER_KG = 24.0
TAU_DAYS = KCAL_PER_KG / ADAPT_KCAL_PER_KG
HORIZON_DAYS = 730
Z95 = 1.96
REACHED_HYSTERESIS_KG = 1.0
# A standard error needs n - 2 > 0.
_MIN_FIT_POINTS = 3


def _ordinal(day: str) -> int:
    return date.fromisoformat(day).toordinal()


def _day(ordinal: int) -> str:
    return date.fromordinal(ordinal).isoformat()


def daily_trend(series: list[tuple[str, float]]) -> list[tuple[str, float]]:
    """One ``(day, trend kg)`` per calendar day, first weigh-in to last."""
    if not series:
        return []
    out: list[tuple[str, float]] = []
    trend = series[0][1]
    out.append((series[0][0], trend))
    for (day_a, kg_a), (day_b, kg_b) in zip(series, series[1:], strict=False):
        start, end = _ordinal(day_a), _ordinal(day_b)
        gap = end - start
        for step in range(1, gap + 1):
            weight = kg_a + (kg_b - kg_a) * step / gap
            trend += TREND_ALPHA * (weight - trend)
            out.append((_day(start + step), trend))
    return out


@dataclass(frozen=True)
class Fit:
    """A least-squares line through weigh-ins: kg/day and its standard error."""

    slope: float
    se: float
    n: int


def fit_rate(series: list[tuple[str, float]]) -> Fit | None:
    """The OLS slope (kg/day) of ``series``; None under three points."""
    n = len(series)
    if n < _MIN_FIT_POINTS:
        return None
    first = _ordinal(series[0][0])
    xs = [float(_ordinal(day) - first) for day, _ in series]
    ys = [kg for _, kg in series]
    # Plain loops, not sum(): Python 3.12+ compensates float sums, Dart does not.
    total_x = 0.0
    total_y = 0.0
    for x, y in zip(xs, ys, strict=True):
        total_x += x
        total_y += y
    mean_x = total_x / n
    mean_y = total_y / n
    sxx = 0.0
    sxy = 0.0
    for x, y in zip(xs, ys, strict=True):
        sxx += (x - mean_x) * (x - mean_x)
        sxy += (x - mean_x) * (y - mean_y)
    if sxx <= 0:
        return None
    slope = sxy / sxx
    sse = 0.0
    for x, y in zip(xs, ys, strict=True):
        residual = y - (mean_y + slope * (x - mean_x))
        sse += residual * residual
    return Fit(slope=slope, se=math.sqrt(sse / (n - 2) / sxx), n=n)


def weight_at(start_kg: float, rate: float, days: float) -> float:
    """Hall's projected weight ``days`` after ``start_kg`` losing ``rate`` kg/day."""
    return start_kg - rate * TAU_DAYS * (1.0 - math.exp(-days / TAU_DAYS))


def days_to_target(start_kg: float, rate: float, target: float) -> float | None:
    """Days until ``target`` at ``rate`` kg/day lost; None when never."""
    if start_kg <= target:
        return 0.0
    if rate <= 0:
        return None
    fraction = (start_kg - target) / (rate * TAU_DAYS)
    if fraction >= 1:
        return None
    return -TAU_DAYS * math.log(1.0 - fraction)


@dataclass(frozen=True)
class Projection:
    """Where the trend is heading, from the last weigh-in.

    Attributes:
        start_day: The last weigh-in (day 0 of the projection).
        start_kg: The trend that day.
        rate: kg/day lost now (negative = gaining), central estimate.
        rate_slow: The 95 % band's slow edge.
        rate_fast: The 95 % band's fast edge.
        days: Days to the target at ``rate``; None = not on track.
        days_slow: Same at ``rate_slow`` (None = never).
        days_fast: Same at ``rate_fast`` (None = never).
        reached: The trend is already at or under the target.
    """

    start_day: str
    start_kg: float
    rate: float
    rate_slow: float
    rate_fast: float
    days: float | None
    days_slow: float | None
    days_fast: float | None
    reached: bool

    def day_after(self, days: float) -> str:
        """The calendar day ``days`` (rounded up) after :attr:`start_day`."""
        return (
            date.fromisoformat(self.start_day) + timedelta(days=math.ceil(days))
        ).isoformat()


def project(
    full: list[tuple[str, float]], in_range: list[tuple[str, float]], target: float
) -> Projection | None:
    """Project the trend of ``full`` to ``target``, rate fitted on ``in_range``."""
    trend = daily_trend(full)
    fit = fit_rate(in_range)
    if not trend or fit is None:
        return None
    start_day, start_kg = trend[-1]
    rate = -fit.slope
    slow = rate - Z95 * fit.se
    fast = rate + Z95 * fit.se
    return Projection(
        start_day=start_day,
        start_kg=start_kg,
        rate=rate,
        rate_slow=slow,
        rate_fast=fast,
        days=days_to_target(start_kg, rate, target),
        days_slow=days_to_target(start_kg, slow, target),
        days_fast=days_to_target(start_kg, fast, target),
        reached=start_kg <= target,
    )


def target_reached(full: list[tuple[str, float]], target: float) -> bool:
    """Whether auto-maintain is on: the trend hit ``target`` and stayed within 1 kg."""
    reached = False
    for _, kg in daily_trend(full):
        if not reached and kg <= target:
            reached = True
        elif reached and kg > target + REACHED_HYSTERESIS_KG:
            reached = False
    return reached
