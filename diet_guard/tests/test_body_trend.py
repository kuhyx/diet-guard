"""Trend, projection, auto-maintain and accuracy: fixture parity and edges.

``tests/fixtures/body_trend.json`` is built from this implementation by
``scripts/build_body_trend_fixture.py`` and asserted by the Dart suite too
(``app/test/services/body_trend_parity_test.dart``).
"""

from __future__ import annotations

from dataclasses import replace
from datetime import date
import importlib.util
import json
import types
from pathlib import Path

import pytest

from diet_guard._body_accuracy import accuracy, calibrated_tdee
from diet_guard._body_calc import default_target_kg
from diet_guard._body_energy import (
    DEFAULT_GOAL,
    Goal,
    activity_label,
    auto_amount,
    goal_target,
)
from diet_guard._body_prefs import (
    goal_from_json,
    goal_to_json,
    saved_target_kg,
    set_target_kg,
    target_from_raw,
)
from diet_guard._body_trend import (
    TAU_DAYS,
    daily_trend,
    days_to_target,
    fit_rate,
    project,
    target_reached,
)
from diet_guard._budget_biometrics import Biometrics

_ROOT = Path(__file__).resolve().parents[2]
_FIXTURE = _ROOT / "tests/fixtures/body_trend.json"
_BIO = Biometrics(weight_kg=68.6, height_cm=178.0, age_years=26, is_male=True)


def _builder() -> types.ModuleType:
    spec = importlib.util.spec_from_file_location(
        "build_body_trend_fixture", _ROOT / "scripts/build_body_trend_fixture.py"
    )
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _same(actual: object, expected: object) -> None:
    """Deep equality with float tolerance (JSON turns tuples into lists)."""
    if isinstance(expected, float) or isinstance(actual, float):
        assert actual == pytest.approx(expected, rel=1e-12, abs=1e-9)
    elif isinstance(expected, dict):
        assert isinstance(actual, dict)
        assert set(actual) == set(expected)
        for key, value in expected.items():
            _same(actual[key], value)
    elif isinstance(expected, list):
        assert isinstance(actual, list)
        assert len(actual) == len(expected)
        for a, e in zip(actual, expected, strict=True):
            _same(a, e)
    else:
        assert actual == expected


def test_fixture_matches_the_code() -> None:
    built = json.loads(json.dumps(_builder().build()))
    _same(built, json.loads(_FIXTURE.read_text(encoding="utf-8")))


def test_trend_interpolates_gaps_and_smooths() -> None:
    assert daily_trend([]) == []
    trend = daily_trend([("2026-01-01", 70.0), ("2026-01-03", 72.0)])
    assert [day for day, _ in trend] == ["2026-01-01", "2026-01-02", "2026-01-03"]
    assert trend[1][1] == pytest.approx(70.1)
    assert trend[2][1] == pytest.approx(70.1 + 0.1 * (72.0 - 70.1))


def test_fit_needs_three_spread_points() -> None:
    assert fit_rate([("2026-01-01", 70.0), ("2026-01-02", 69.0)]) is None
    same_day = [("2026-01-01", 70.0)] * 3
    assert fit_rate(same_day) is None
    fit = fit_rate([("2026-01-01", 70.0), ("2026-01-02", 69.0), ("2026-01-03", 68.0)])
    assert fit is not None
    assert fit.slope == pytest.approx(-1.0)
    assert fit.se == pytest.approx(0.0)


def test_days_to_target_edges() -> None:
    assert days_to_target(64.0, 0.05, 65.0) == 0.0
    assert days_to_target(70.0, 0.0, 65.0) is None
    assert days_to_target(70.0, -0.1, 65.0) is None
    # Equilibrium 70 - r x tau at or above the target: never.
    assert days_to_target(70.0, 5.0 / TAU_DAYS, 65.0) is None
    assert days_to_target(70.0, 0.05, 65.0) == pytest.approx(
        -TAU_DAYS * __import__("math").log(1 - 5.0 / (0.05 * TAU_DAYS))
    )


def test_project_without_a_fit() -> None:
    assert project([], [], 65.0) is None
    two = [("2026-01-01", 70.0), ("2026-01-02", 69.0)]
    assert project(two, two, 65.0) is None


def test_auto_maintain_has_one_kg_hysteresis() -> None:
    down = [("2026-01-01", 66.0), ("2026-01-30", 64.5)]
    assert target_reached(down, 65.0)
    # Drifting back up within 1 kg keeps maintain; beyond it returns to lose.
    slightly = [*down, ("2026-03-30", 65.8)]
    assert target_reached(slightly, 65.0)
    far = [*down, ("2026-05-30", 67.0)]
    assert not target_reached(far, 65.0)


def test_goal_target_auto_and_reached() -> None:
    goal = Goal("lose", 0.3, "kg", "week", "sedentary", auto=True)
    target = goal_target(goal, 1700.0, "M", None)
    assert target.kcal is not None
    assert target.kcal >= goal.floor
    assert target.kcal < goal.floor + 0.05 * 7700 / 7
    assert target.amount == auto_amount(1700.0 * 1.2, goal)
    low = goal_target(replace(goal, floor=2500), 1700.0, "M", None)
    assert low.amount == 0.0
    reached = goal_target(goal, 1700.0, "M", None, reached=True)
    assert reached.maintained
    assert reached.kcal == round(1700.0 * 1.2)
    gain = goal_target(replace(goal, direction="gain"), 1700.0, "M", None, reached=True)
    assert not gain.maintained


def test_calibrated_choice() -> None:
    goal = replace(DEFAULT_GOAL, activity="calibrated")
    assert activity_label("calibrated") == "Calibrated"
    assert goal_target(goal, 1700.0, "M", None).kcal is None
    assert goal_target(goal, 1700.0, "M", None, 2400.0).kcal == 2400 - 550


def test_goal_prefs_round_trip_auto_and_floor() -> None:
    goal = Goal("lose", 0.3, "kg", "week", "calibrated", auto=True, floor=2100)
    assert goal_from_json(goal_to_json(goal)) == goal
    old = {"dir": "lose", "amt": 0.3, "wu": "kg", "tu": "week", "act": "light"}
    assert goal_from_json(old) == Goal("lose", 0.3, "kg", "week", "light")
    assert goal_from_json({**old, "auto": "yes", "fl": 100}).floor == 2000
    assert not goal_from_json({**old, "auto": "yes"}).auto


def test_target_weight_storage() -> None:
    assert target_from_raw(66) == 66.0
    assert target_from_raw("66") is None
    assert target_from_raw(5) is None
    assert saved_target_kg() is None
    set_target_kg(66.0)
    assert saved_target_kg() == 66.0
    set_target_kg(None)
    assert saved_target_kg() is None


def test_default_target_is_the_ceiling_of_the_ideal_average() -> None:
    assert default_target_kg(_BIO) == 72.0
    assert default_target_kg(Biometrics(40.0, 100.0, 30, is_male=True)) is not None


def test_accuracy_edges() -> None:
    weights = [("2026-12-01", 70.0), ("2026-12-02", 69.9), ("2026-12-03", 69.8)]
    today = date(2026, 12, 4)
    assert accuracy(weights, {}, _BIO, None, (), {}, today) is None
    acc = accuracy(
        weights, {"2026-12-02": 2000.0, "2026-12-03": 2100.0}, _BIO, None, (), {}, today
    )
    assert acc is not None
    assert acc.days == 2
    assert not acc.calibrated_ok
    assert calibrated_tdee(acc, _BIO) is None
    assert calibrated_tdee(None, _BIO) is None
