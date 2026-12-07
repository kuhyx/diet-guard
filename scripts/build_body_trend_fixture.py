#!/usr/bin/env python3
"""Regenerate the shared weight-trend / prediction / accuracy parity fixture.

``tests/fixtures/body_trend.json`` is read by ``diet_guard/tests/test_body_trend.py``
and ``app/test/services/body_trend_parity_test.dart``: the PC and the phone must
draw the same trend, predict the same date and print the same accuracy table.
``expected`` comes from the Python reference -- re-read the diff after an
intended change.

    PYTHONPATH=. python3 scripts/build_body_trend_fixture.py
"""

from __future__ import annotations

from dataclasses import asdict
from datetime import date, timedelta
import json
import math
from pathlib import Path

from diet_guard._activity_kcal import Session
from diet_guard._body_accuracy import accuracy, calibrated_tdee
from diet_guard._body_calc import default_target_kg
from diet_guard._body_trend import (
    daily_trend,
    fit_rate,
    project,
    target_reached,
    weight_at,
)
from diet_guard._budget_biometrics import Biometrics

FIXTURE = Path(__file__).resolve().parent.parent / "tests/fixtures/body_trend.json"
TODAY = date(2026, 12, 7)
_START = date(2026, 9, 8)
_BIO = Biometrics(weight_kg=68.6, height_cm=178.0, age_years=26, is_male=True)
_PEOPLE = (
    _BIO,
    Biometrics(weight_kg=80.0, height_cm=180.0, age_years=30, is_male=True),
    Biometrics(weight_kg=62.5, height_cm=165.0, age_years=45, is_male=False),
    Biometrics(weight_kg=50.0, height_cm=150.0, age_years=25, is_male=False),
)


def _series(
    days: int, start_kg: float, per_day: float, skip: int
) -> list[list[object]]:
    """Deterministic noisy weigh-ins; every ``skip``-th day is missing."""
    out: list[list[object]] = []
    for i in range(days):
        if skip and i % skip == skip - 1:
            continue
        noise = 0.6 * math.sin(i * 1.7) + 0.3 * math.cos(i * 0.45)
        out.append(
            [
                (_START + timedelta(days=i)).isoformat(),
                round(start_kg - per_day * i + noise, 1),
            ]
        )
    return out


_SERIES = {
    "losing": _series(91, 74.0, 0.06, 5),
    "slow": _series(91, 74.0, 0.004, 0),
    "gaining": _series(91, 68.0, -0.02, 7),
}
_RANGES = (30, 90, 365, None)
_TARGETS = (65.0, 66.0, 45.0, 72.5, 75.0)
_KCAL = {
    (_START + timedelta(days=i)).isoformat(): 2100.0 + 350.0 * math.sin(i * 0.9)
    for i in range(91)
    if i % 6 != 3
}


def _wire(s: Session) -> dict[str, object]:
    """The synced (short-key) form ``Session.fromWire`` reads."""
    return {
        "day": s.day,
        "kind": s.kind,
        "min": s.minutes,
        "km": s.km,
        "label": s.label,
        "src": s.source,
    }


_SESSIONS = (
    Session("2026-11-20", "run", 40.0, 6.5, "run", "runnerup"),
    Session("2026-11-25", "walk", 60.0, 5.0, "walk", "screen-locker"),
    Session("2026-11-25", "strength", 50.0, None, "lift", "screen-locker"),
    Session("2026-12-01", "cycle", 30.0, 10.0, "bike", "screen-locker"),
)
_STEPS = {"2026-11-21": 9000, "2026-11-28": 3000, "2026-12-02": 12000}


def _in_range(series: list[list[object]], days: int | None) -> list[list[object]]:
    if days is None:
        return series
    first = (TODAY - timedelta(days=days)).isoformat()
    return [p for p in series if str(p[0]) >= first]


def _pairs(series: list[tuple[str, float]]) -> list[tuple[str, float]]:
    return [(str(day), float(kg)) for day, kg in series]


def _series_case(name: str, series: list[list[object]]) -> dict[str, object]:
    pairs = _pairs(series)
    fits = {}
    projections = []
    for days in _RANGES:
        in_range = _pairs(_in_range(series, days))
        fit = fit_rate(in_range)
        fits[str(days)] = None if fit is None else asdict(fit)
        for target in _TARGETS:
            proj = project(pairs, in_range, target)
            projections.append(
                {
                    "range": days,
                    "target": target,
                    "projection": None if proj is None else asdict(proj),
                    "date": None
                    if proj is None or proj.days is None
                    else proj.day_after(proj.days),
                }
            )
    return {
        "name": name,
        "series": series,
        "trend": daily_trend(pairs),
        "fits": fits,
        "projections": projections,
        "reached": {str(t): target_reached(pairs, t) for t in (65.0, 70.0, 72.5)},
    }


def build() -> dict[str, object]:
    """Evaluate every vector against the Python reference."""
    pairs = _pairs(_SERIES["losing"])
    accuracies = []
    for fat in (None, 18.5):
        for steps, sessions in (({}, ()), (_STEPS, _SESSIONS)):
            acc = accuracy(pairs, _KCAL, _BIO, fat, sessions, steps, TODAY)
            accuracies.append(
                {
                    "body_fat_pct": fat,
                    "with_activity": bool(sessions),
                    "accuracy": None
                    if acc is None
                    else {**asdict(acc), "calibrated_ok": acc.calibrated_ok},
                    "calibrated": {
                        str(kg): calibrated_tdee(
                            acc,
                            Biometrics(
                                kg, _BIO.height_cm, _BIO.age_years, _BIO.is_male
                            ),
                        )
                        for kg in (68.6, 65.0)
                    },
                }
            )
    sparse = {day: kcal for day, kcal in _KCAL.items() if day >= "2026-11-30"}
    sparse_acc = accuracy(pairs, sparse, _BIO, None, (), {}, TODAY)
    return {
        "today": TODAY.isoformat(),
        "bio": asdict(_BIO),
        "kcal": _KCAL,
        "sessions": [_wire(s) for s in _SESSIONS],
        "steps": _STEPS,
        "cases": [_series_case(name, series) for name, series in _SERIES.items()],
        "weight_at": [
            [start, rate, days, weight_at(start, rate, days)]
            for start, rate, days in (
                (70.0, 0.05, 30.0),
                (70.0, 0.05, 700.0),
                (68.0, -0.02, 90.0),
            )
        ],
        "default_target_kg": [[asdict(bio), default_target_kg(bio)] for bio in _PEOPLE],
        "accuracies": accuracies,
        "sparse_accuracy": None
        if sparse_acc is None
        else {**asdict(sparse_acc), "calibrated_ok": sparse_acc.calibrated_ok},
        "empty_accuracy": accuracy(pairs, {}, _BIO, None, (), {}, TODAY),
    }


def main() -> None:
    """Write the fixture."""
    FIXTURE.write_text(json.dumps(build(), indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
