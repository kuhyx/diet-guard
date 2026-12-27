"""The rough-note rules, against the fixture the Dart half reads too."""

from __future__ import annotations

from datetime import date
import json
from pathlib import Path

from diet_guard import _averages, _daystatus, _foodbank, _rough
from diet_guard._budget_history import EPOCH_DAY, BudgetEntry, BudgetSchedule
from diet_guard._daystatus import DayStatus
from diet_guard._estimator import Nutrition
from diet_guard._foodbank_rebuild import rebuild_food_bank

FIXTURE = Path(__file__).resolve().parents[2] / "tests/fixtures/rough_rules.json"
RULES = json.loads(FIXTURE.read_text(encoding="utf-8"))

NOTHING = {"desc": "nothing", "kcal": 0, "source": "food bank"}
SKIPPED = {"desc": "nothing", "kcal": 0, "source": _rough.SKIPPED}
ROUGH = {"desc": "chicken", "kcal": 0, "source": _rough.ROUGH}
MEAL = {"desc": "Soup", "kcal": 1800, "source": "manual"}

SCHEDULE = BudgetSchedule(
    (BudgetEntry(EPOCH_DAY, 2000, "1970-01-01T00:00:00+00:00"),), default=2000
)


def test_nothing_words() -> None:
    assert [w for w in RULES["nothing_words"] if not _rough.is_nothing(w)] == []
    assert [w for w in RULES["food_words"] if _rough.is_nothing(w)] == []


def test_kinds() -> None:
    for case in RULES["kinds"]:
        assert _rough.entry_kind(case["entry"]) == case["kind"], case


def test_days() -> None:
    for case in RULES["days"]:
        entries = case["entries"]
        assert _rough.is_blank_day(entries) is case["blank"], case["name"]
        assert _rough.counts_in_average(entries) is case["averaged"], case["name"]


def test_ask() -> None:
    for case in RULES["ask"]:
        assert _rough.should_ask(case["recent"]) is case["ask"], case


def test_bankable() -> None:
    for case in RULES["bankable"]:
        got = _rough.is_bankable(case["desc"], case["source"])
        assert got is case["bankable"], case


def test_calendar_shows_a_nothing_day_as_not_logged() -> None:
    log = {"2026-12-20": [NOTHING, NOTHING], "2026-12-19": [NOTHING, MEAL]}
    assert _daystatus.status_map(log, schedule=SCHEDULE) == {
        "2026-12-20": DayStatus.NOT_LOGGED,
        "2026-12-19": DayStatus.GREEN,
    }


def test_a_blank_today_does_not_break_the_streak() -> None:
    status = {
        "2026-12-27": DayStatus.NOT_LOGGED,
        "2026-12-26": DayStatus.GREEN,
        "2026-12-25": DayStatus.NOT_LOGGED,
    }
    assert _daystatus.logging_streak(status, today=date(2026, 12, 27)) == 1


def test_averages_leave_unknown_days_out() -> None:
    log = {
        "2026-12-21": [MEAL],
        "2026-12-22": [NOTHING, NOTHING],
        "2026-12-23": [MEAL, ROUGH],
        "2026-12-24": [SKIPPED],
    }
    got = _averages.period_average(
        log, schedule=SCHEDULE, start=date(2026, 12, 21), end=date(2026, 12, 24)
    )
    assert (got.logged_days, got.avg_kcal) == (2, 900)


def test_the_bank_takes_no_nothing_and_no_rough_note() -> None:
    _foodbank.remember_food("nothing", Nutrition(0, 0, 0, 0, 0, "manual"))
    assert _foodbank.read_food_bank() == {}
    assert list(rebuild_food_bank({"2026-12-21": [NOTHING, ROUGH, MEAL]})) == ["soup"]
