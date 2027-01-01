"""How well each maintenance formula matches what the scale actually did.

Over the last :data:`WINDOW_DAYS` full days, using only days with logged food
(an unlogged day is unknown, not zero) whose trend and the day before's are
known (``_body_trend.daily_trend``):

* **predicted** change per formula = ``sum(intake - TDEE) / 7700``, each
  day's TDEE at that day's trend weight (the five levels scale the table
  BMR; MET / ACSM / Per-km add that day's own workouts and steps to
  ``BMR x 1.2``);
* **actual** change = the sum of those days' trend changes;
* **implied maintenance** = ``sum(intake - 7700 x trend change) / days`` --
  the burn the user's real numbers imply. The formula whose mean TDEE is
  nearest it is marked.
* **Calibrated** TDEE at a weight ``W`` = implied + (Mifflin(W) -
  Mifflin(mean trend)) x 1.2, offered with >= :data:`MIN_CALIBRATION_DAYS`
  food-logged days that also have a weigh-in.

Mirrored in ``packages/diet_guard/lib/services/body_accuracy.dart``; gated by
``tests/fixtures/body_trend.json``.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from datetime import date, timedelta
from typing import TYPE_CHECKING

from diet_guard._activity_kcal import FORMULAS, session_kcal
from diet_guard._body_calc import table_bmr
from diet_guard._body_energy import ACTIVITY_LEVELS, KCAL_PER_KG, MEASURED_PREFIX
from diet_guard._body_steps import step_kcal
from diet_guard._body_trend import daily_trend
from diet_guard._budget_biometrics import mifflin_st_jeor_bmr

if TYPE_CHECKING:
    from diet_guard._activity_kcal import Session
    from diet_guard._budget_biometrics import Biometrics

__all__ = [
    "MIN_CALIBRATION_DAYS",
    "WINDOW_DAYS",
    "Accuracy",
    "FormulaCheck",
    "accuracy",
    "calibrated_tdee",
]

WINDOW_DAYS = 28
MIN_CALIBRATION_DAYS = 14
_SEDENTARY = 1.2


@dataclass(frozen=True)
class FormulaCheck:
    """One activity choice against the window: its mean TDEE and predicted kg."""

    choice: str
    tdee: float
    predicted_kg: float


@dataclass(frozen=True)
class Accuracy:
    """The accuracy table.

    Attributes:
        days: Food-logged days used.
        weighed_days: Of those, days with a real weigh-in.
        actual_kg: Sum of their trend changes (negative = lost).
        implied_tdee: Maintenance the intake and trend imply, kcal/day.
        mean_kg: Mean trend weight over the used days.
        checks: One row per activity choice (levels, then measured).
        closest: The choice whose mean TDEE is nearest ``implied_tdee``.
    """

    days: int
    weighed_days: int
    actual_kg: float
    implied_tdee: float
    mean_kg: float
    checks: tuple[FormulaCheck, ...]
    closest: str

    @property
    def calibrated_ok(self) -> bool:
        """Enough weighed, food-logged days to offer Calibrated."""
        return self.weighed_days >= MIN_CALIBRATION_DAYS


def _day_tdees(
    bio: Biometrics,
    body_fat_pct: float | None,
    exercise: dict[str, float],
) -> list[tuple[str, float]]:
    """Every choice's TDEE for one day: ``bio`` at that day's trend weight."""
    bmr = table_bmr(bio, body_fat_pct).value or 0.0
    rows = [(lvl.key, bmr * lvl.factor) for lvl in ACTIVITY_LEVELS]
    rows += [
        (f"{MEASURED_PREFIX}{name}", bmr * _SEDENTARY + exercise[name])
        for name in FORMULAS
    ]
    return rows


def _exercise(
    sessions: tuple[Session, ...], steps: int | None, bio: Biometrics
) -> dict[str, float]:
    """One day's net exercise per formula (workouts + steps) at ``bio``'s weight."""
    totals = dict.fromkeys(FORMULAS, 0.0)
    for session in sessions:
        for name, kcal in session_kcal(session, bio.weight_kg).kcal.items():
            totals[name] += kcal
    if steps is not None:
        extra = step_kcal(steps, bio)
        for name in FORMULAS:
            totals[name] += extra
    return totals


def accuracy(
    weights: list[tuple[str, float]],
    kcal_by_day: dict[str, float],
    bio: Biometrics,
    body_fat_pct: float | None,
    sessions: tuple[Session, ...],
    steps_by_day: dict[str, int],
    today: date,
) -> Accuracy | None:
    """The accuracy table for the last :data:`WINDOW_DAYS`; None without data."""
    trend = dict(daily_trend(weights))
    weighed = {day for day, _ in weights}
    totals: dict[str, float] = {}
    days = weighed_days = 0
    actual = implied = mean_kg = intake_sum = 0.0
    for back in range(WINDOW_DAYS, 0, -1):
        day = (today - timedelta(days=back)).isoformat()
        prev = (today - timedelta(days=back + 1)).isoformat()
        intake = kcal_by_day.get(day, 0.0)
        if intake <= 0 or day not in trend or prev not in trend:
            continue
        kg = trend[day]
        change = kg - trend[prev]
        days += 1
        weighed_days += day in weighed
        actual += change
        intake_sum += intake
        implied += intake - KCAL_PER_KG * change
        mean_kg += kg
        day_bio = replace(bio, weight_kg=kg)
        day_sessions = tuple(s for s in sessions if s.day == day)
        exercise = _exercise(day_sessions, steps_by_day.get(day), day_bio)
        for choice, tdee in _day_tdees(day_bio, body_fat_pct, exercise):
            totals[choice] = totals.get(choice, 0.0) + tdee
    if days == 0:
        return None
    checks = tuple(
        FormulaCheck(
            choice=choice,
            tdee=total / days,
            predicted_kg=(intake_sum - total) / KCAL_PER_KG,
        )
        for choice, total in totals.items()
    )
    implied /= days
    closest = min(checks, key=lambda c: abs(c.tdee - implied)).choice
    return Accuracy(
        days=days,
        weighed_days=weighed_days,
        actual_kg=actual,
        implied_tdee=implied,
        mean_kg=mean_kg / days,
        checks=checks,
        closest=closest,
    )


def calibrated_tdee(acc: Accuracy | None, bio: Biometrics) -> float | None:
    """The Calibrated TDEE at ``bio``'s weight; None without enough data."""
    if acc is None or not acc.calibrated_ok:
        return None
    at_mean = replace(bio, weight_kg=acc.mean_kg)
    return (
        acc.implied_tdee
        + (mifflin_st_jeor_bmr(bio) - mifflin_st_jeor_bmr(at_mean)) * _SEDENTARY
    )
