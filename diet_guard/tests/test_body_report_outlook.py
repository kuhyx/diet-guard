"""The CLI's goal, trend/prediction and accuracy lines, case by case."""

from __future__ import annotations

from dataclasses import replace
from datetime import date

import pytest

from diet_guard._body_accuracy import Accuracy, FormulaCheck
from diet_guard._body_energy import CALIBRATED, Goal, Target
from diet_guard._body_outlook import Outlook
from diet_guard._body_prefs import set_target_kg
from diet_guard._body_report import goal_sentence, target_lines
from diet_guard._body_report_outlook import (
    accuracy_lines,
    calibration_need,
    outlook_lines,
    range_label,
    signed,
)
from diet_guard._body_store import set_profile, set_weight
from diet_guard._body_trend import Projection
from diet_guard._body_view import BodyView, build_view

_TODAY = date(2026, 9, 28)


def _proj(**changes: object) -> Projection:
    base = Projection(
        start_day="2026-09-27",
        start_kg=70.0,
        rate=0.05,
        rate_slow=0.04,
        rate_fast=0.06,
        days=120.0,
        days_slow=160.0,
        days_fast=100.0,
        reached=False,
    )
    return replace(base, **changes)


def _outlook(proj: Projection | None, **changes: object) -> Outlook:
    base = Outlook(
        target_kg=65.0,
        target_default=True,
        trend=(("2026-09-27", 70.0),),
        projection=proj,
        reached=False,
        accuracy=None,
        range_days=90,
        fit_points=30,
    )
    return replace(base, **changes)


@pytest.fixture
def view() -> BodyView:
    set_profile(birth="2000-05-22", height_cm=169.0, sex="m")
    set_weight("2026-09-27", 70.0)
    return build_view(_TODAY)


def _lines(view: BodyView, outlook: Outlook | None) -> list[str]:
    return outlook_lines(replace(view, outlook=outlook))


class TestOutlookLines:
    def test_no_weigh_in(self) -> None:
        assert outlook_lines(build_view(_TODAY)) == ["Trend: no weight logged yet."]

    def test_without_a_profile_there_is_no_target(self) -> None:
        set_weight("2026-09-27", 70.0)
        lines = outlook_lines(build_view(_TODAY))
        assert lines[0].startswith("Target weight: not set")
        assert lines[1].startswith("Trend weight: 70.0 kg")
        assert len(lines) == 2

    def test_default_target_needs_three_weigh_ins(self, view: BodyView) -> None:
        lines = outlook_lines(view)
        assert lines[0] == (
            "Target weight: 65 kg (default: ideal-weight average, rounded up)"
        )
        assert lines[2] == "Prediction: needs 3 weigh-ins in the last 90 days (have 1)."

    def test_typed_target_on_track(self, view: BodyView) -> None:
        set_target_kg(66.5)
        lines = _lines(view, _outlook(_proj(), target_kg=66.5, target_default=False))
        assert lines[0] == "Target weight: 66.5 kg (set)"
        assert lines[2] == (
            "Trend change over the last 90 days (30 weigh-ins): -0.35 kg/week "
            "(95%: -0.42 to -0.28)"
        )
        assert lines[3] == (
            "Predicted: 66.5 kg on 2027-01-25 (95% range 2027-01-05 to 2027-03-06)."
        )
        assert lines[4].startswith("  Model: Hall 2011")

    def test_band_edges_never_and_far(self, view: BodyView) -> None:
        lines = _lines(view, _outlook(_proj(days_slow=None), range_days=None))
        assert "over all weigh-ins" in lines[2]
        assert lines[3].endswith("to not on track).")
        lines = _lines(view, _outlook(_proj(days_slow=900.0)))
        assert lines[3].endswith("to > 2 y).")

    def test_reached(self, view: BodyView) -> None:
        lines = _lines(view, _outlook(_proj(reached=True)))
        assert lines[3] == "Target reached: the trend is at or under 65 kg."

    def test_reached_earlier_keeps_maintaining(self, view: BodyView) -> None:
        lines = _lines(view, _outlook(_proj(), reached=True))
        assert (
            lines[3]
            == "Target reached earlier: maintaining until the trend tops 66 kg."
        )
        assert lines[4].startswith("Predicted: 65 kg on")

    def test_not_on_track_levels_off_or_rises(self, view: BodyView) -> None:
        lines = _lines(view, _outlook(_proj(rate=0.01, days=None)))
        assert lines[3] == (
            "Not on track for 65 kg: at this rate the trend levels off at 66.8 kg."
        )
        lines = _lines(view, _outlook(_proj(rate=-0.01, days=None)))
        assert lines[3] == "Not on track for 65 kg: the trend is flat or rising."

    def test_beyond_two_years(self, view: BodyView) -> None:
        lines = _lines(view, _outlook(_proj(days=800.0)))
        assert lines[3] == "Predicted: 65 kg more than 2 years away (> 2 y)."


def _accuracy(weighed: int = 20) -> Accuracy:
    return Accuracy(
        days=24,
        weighed_days=weighed,
        actual_kg=-1.2,
        implied_tdee=2257.4,
        mean_kg=70.5,
        checks=(
            FormulaCheck("sedentary", 1965.0, -0.3),
            FormulaCheck("light", 2251.0, -1.2),
        ),
        closest="light",
    )


class TestAccuracyLines:
    def test_without_data(self, view: BodyView) -> None:
        assert accuracy_lines(view)[0].startswith("Accuracy (last 28 days): no food")
        assert accuracy_lines(build_view(_TODAY))[0].startswith("Accuracy (last 28")

    def test_table_closest_and_calibrated(self, view: BodyView) -> None:
        assert view.numbers is not None
        shown = replace(
            view,
            outlook=_outlook(None, accuracy=_accuracy()),
            numbers=replace(view.numbers, calibrated=2233.4),
        )
        lines = accuracy_lines(shown)
        assert lines[0] == (
            "Accuracy, last 28 days: 24 food-logged days (20 with a weigh-in)."
        )
        assert lines[1] == (
            "  Actual trend change -1.2 kg; implied maintenance 2257 kcal/day."
        )
        assert lines[3] == "  Sedentary              1965    -0.3 kg"
        assert lines[4].endswith("-1.2 kg  <- closest")
        assert lines[5] == (
            "Calibrated maintenance: 2233 kcal/day at 70 kg "
            "(--activity calibrated to use it)."
        )

    def test_not_enough_for_calibrated(self, view: BodyView) -> None:
        shown = replace(view, outlook=_outlook(None, accuracy=_accuracy(3)))
        assert accuracy_lines(shown)[-1] == (
            "Calibrated: not enough data (needs 14 food-logged days with a "
            "weigh-in in the last 28; have 3)."
        )


class TestFormatting:
    def test_signed_and_labels(self) -> None:
        assert signed(0.04) == "0.0"
        assert signed(-0.25, 2) == "-0.25"
        assert signed(1.0) == "+1.0"
        assert range_label(None) == "all weigh-ins"
        assert calibration_need(None).endswith("have 0")


class TestGoalLines:
    def test_auto_rate_in_the_sentence(self) -> None:
        goal = Goal("lose", 0.5, "kg", "week", "moderate", auto=True)
        target = Target(kcal=2000, tdee=2600.0, bmr_name="x", amount=0.55)
        assert goal_sentence(goal, target) == (
            "To lose 0.55 kg / week (auto, floor 2000 kcal) on Moderate"
        )
        # No answer yet: the saved manual amount stands in.
        assert goal_sentence(goal, Target(None, None, "x")).startswith("To lose 0.5 kg")

    def test_maintained_and_at_weight(self, view: BodyView) -> None:
        set_target_kg(75.0)
        lines = target_lines(build_view(_TODAY, at_kg=65.0))
        assert lines[0].startswith("Target weight reached: to maintain on Moderate eat")
        assert "  Computed at 65 kg (not saved)." in lines

    def test_calibrated_without_data(self, view: BodyView) -> None:
        goal = Goal("lose", 0.5, "kg", "week", CALIBRATED)
        lines = target_lines(build_view(_TODAY, goal))
        assert lines == [
            (
                "To lose 0.5 kg / week on Calibrated: not enough data (needs 14 "
                "food-logged days with a weigh-in in the last 28; have 0)."
            )
        ]
