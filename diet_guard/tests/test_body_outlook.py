"""The Body outlook: target weight, trend, projection and the view's target."""

from __future__ import annotations

from datetime import date, timedelta
from typing import TYPE_CHECKING
from unittest.mock import patch

import pytest

from diet_guard import _body_view
from diet_guard._activity_kcal import Session
from diet_guard._body_activity_store import set_activity
from diet_guard._body_energy import CALIBRATED, Goal
from diet_guard._body_outlook import (
    build_outlook,
    effective_target,
    kcal_by_day,
    series_in_range,
)
from diet_guard._body_prefs import set_target_kg
from diet_guard._body_store import profile, set_profile, set_weight
from diet_guard._body_trend import HORIZON_DAYS, TAU_DAYS
from diet_guard._body_view import build_view
from diet_guard._state import log_meal
from diet_guard.tests.conftest import _nutrition

if TYPE_CHECKING:
    from collections.abc import Iterator

_TODAY = date(2026, 9, 28)


def trending_person(days: int = 60, start: float = 75.0, step: float = 0.05) -> None:
    """A profile and a daily weigh-in falling ``step`` kg/day up to yesterday."""
    set_profile(birth="2000-05-22", height_cm=169.0, sex="m")
    for back in range(days, 0, -1):
        day = (_TODAY - timedelta(days=back)).isoformat()
        set_weight(day, round(start - step * (days - back), 2))


@pytest.fixture
def eaten() -> Iterator[None]:
    """2000 kcal logged on every day before today."""
    food = {
        (_TODAY - timedelta(days=back)).isoformat(): 2000.0 for back in range(1, 90)
    }
    with patch.object(_body_view, "kcal_by_day", return_value=food):
        yield


class TestHelpers:
    def test_series_in_range_matches_the_phone_cut(self) -> None:
        series = [("2026-06-29", 80.0), ("2026-06-30", 79.0), ("2026-09-27", 75.0)]
        assert series_in_range(series, _TODAY, None) == series
        assert series_in_range(series, _TODAY, 90) == series[1:]

    def test_effective_target_typed_default_and_none(self) -> None:
        assert effective_target(None) == (None, True)
        trending_person(3)
        weight = 74.9
        bio = profile().biometrics(weight, _TODAY)
        assert effective_target(bio) == (65.0, True)
        set_target_kg(66.5)
        assert effective_target(bio) == (66.5, False)

    def test_kcal_by_day_sums_the_log(self) -> None:
        log_meal("apple", _nutrition(kcal=300))
        log_meal("pear", _nutrition(kcal=200))
        assert sum(kcal_by_day().values()) == 500


class TestOutlook:
    def test_on_track_projection(self) -> None:
        series = [
            ((_TODAY - timedelta(days=30 - i)).isoformat(), 75.0 - 0.05 * i)
            for i in range(30)
        ]
        outlook = build_outlook(series, _TODAY, 90, (70.0, True), None)
        proj = outlook.projection
        assert proj is not None
        assert proj.days is not None
        assert outlook.fit_points == 30
        assert outlook.trend_kg == outlook.trend[-1][1]
        assert not outlook.beyond_horizon
        assert not outlook.reached
        assert outlook.equilibrium_kg == pytest.approx(
            proj.start_kg - proj.rate * TAU_DAYS
        )

    def test_no_target_means_no_projection(self) -> None:
        outlook = build_outlook([("2026-09-27", 70.0)], _TODAY, 90, (None, True), None)
        assert outlook.projection is None
        assert outlook.equilibrium_kg is None
        assert not outlook.beyond_horizon
        assert not outlook.reached

    def test_far_target_is_beyond_the_horizon(self) -> None:
        series = [
            ((_TODAY - timedelta(days=30 - i)).isoformat(), 75.0 - 0.01 * i)
            for i in range(30)
        ]
        near = build_outlook(series, _TODAY, None, (70.0, False), None)
        assert near.projection is not None
        # 95 % of the way to the equilibrium is ~3 time constants out.
        level = near.equilibrium_kg or 0.0
        far_target = near.projection.start_kg - 0.95 * (
            near.projection.start_kg - level
        )
        outlook = build_outlook(series, _TODAY, None, (far_target, False), None)
        assert outlook.projection is not None
        assert outlook.projection.days is not None
        assert outlook.projection.days > HORIZON_DAYS
        assert outlook.beyond_horizon

    def test_empty_trend(self) -> None:
        outlook = build_outlook([], _TODAY, 90, (None, True), None)
        assert outlook.trend_kg is None


class TestViewTarget:
    def test_view_carries_outlook_accuracy_and_calibrated(self, eaten: None) -> None:
        trending_person()
        view = build_view(_TODAY)
        assert view.outlook is not None
        assert view.outlook.target_kg == 65.0
        assert view.outlook.accuracy is not None
        assert view.numbers is not None
        assert view.numbers.calibrated is not None
        assert view.numbers.at_kg == view.weight

    def test_at_weight_moves_only_the_target(self, eaten: None) -> None:
        trending_person()
        base = build_view(_TODAY)
        lighter = build_view(_TODAY, at_kg=60.0)
        assert base.numbers is not None
        assert lighter.numbers is not None
        assert lighter.numbers.at_kg == 60.0
        assert lighter.numbers.bmi == base.numbers.bmi
        base_kcal = base.numbers.target.kcal or 0
        assert (lighter.numbers.target.kcal or 0) < base_kcal

    def test_at_weight_rescales_measured_exercise(self, eaten: None) -> None:
        trending_person()
        set_activity((Session("2026-09-25", "run", 60.0, 6.0, "Run", "runnerup"),))
        goal = Goal("lose", 0.5, "kg", "week", "measured:MET")
        base = build_view(_TODAY, goal)
        heavier = build_view(_TODAY, goal, at_kg=90.0)
        assert base.numbers is not None
        assert heavier.numbers is not None
        assert (heavier.numbers.target.tdee or 0) > (base.numbers.target.tdee or 0)

    def test_reached_target_maintains(self, eaten: None) -> None:
        trending_person()
        set_target_kg(80.0)
        view = build_view(_TODAY)
        assert view.outlook is not None
        assert view.outlook.reached
        assert view.numbers is not None
        assert view.numbers.target.maintained

    def test_calibrated_without_data_has_no_kcal(self) -> None:
        trending_person(5)
        goal = Goal("lose", 0.5, "kg", "week", CALIBRATED)
        view = build_view(_TODAY, goal)
        assert view.numbers is not None
        assert view.numbers.target.kcal is None
        assert view.numbers.calibrated is None
