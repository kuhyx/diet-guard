"""The gate Body tab's goal extras: auto + floor, @ weight, target, Calibrated.

Built on the in-memory Tk fakes (``fake_tk``), so no window ever opens.
"""

from __future__ import annotations

from datetime import date, timedelta
from typing import TYPE_CHECKING, cast
from unittest.mock import patch

import pytest

from diet_guard import _body_view, _gatelock_body
from diet_guard import _gatelock_glyphs as g
from diet_guard._body_energy import CALIBRATED, Goal, Target
from diet_guard._body_prefs import saved_goal, saved_target_kg
from diet_guard._body_store import set_profile, set_weight, weights
from diet_guard._gatelock_body import BodyTab, answer_text
from diet_guard._gatelock_body_goalrow import AUTO
from diet_guard._gatelock_body_projection import REACHED, TARGET
from diet_guard._state import now_local
from diet_guard.tests._gate_fixtures import fake_tk
from diet_guard.tests._tk_fakes import FakeNotebook

if TYPE_CHECKING:
    from collections.abc import Iterator

    from diet_guard.tests._tk_fakes import FakeCanvas, FakeOptionMenu


def _trending(days: int = 60) -> None:
    """A profile and a noisy daily weigh-in up to yesterday, slowing lately."""
    set_profile(birth="2000-05-22", height_cm=169.0, sex="m")
    today = now_local().date()
    kg = 78.0
    for back in range(days, 0, -1):
        kg -= 0.08 if back > 30 else 0.03
        noise = 0.3 if back % 2 else -0.3
        set_weight((today - timedelta(days=back)).isoformat(), round(kg + noise, 2))


def _food(today: date) -> dict[str, float]:
    return {(today - timedelta(days=back)).isoformat(): 2000.0 for back in range(1, 60)}


@pytest.fixture
def tab() -> Iterator[BodyTab]:
    _trending()
    food = _food(now_local().date())
    with (
        fake_tk(),
        patch.object(_gatelock_body, "publish_after_log_detached"),
        patch.object(_body_view, "kcal_by_day", return_value=food),
    ):
        yield BodyTab(FakeNotebook())


def _calibrated_state(tab: BodyTab) -> object:
    # The fake_tk patch puts a FakeOptionMenu where the type says tk.OptionMenu.
    menu = cast("FakeOptionMenu", tab._activity_menu)
    return menu["menu"].states[8]


class TestAnswer:
    def test_answer_text_cases(self) -> None:
        goal = Goal("lose", 0.5, "kg", "week", "moderate")
        assert answer_text(None, goal) == ""
        assert answer_text(Target(None, None, "x"), goal) == ""
        calibrated = Goal("lose", 0.5, "kg", "week", CALIBRATED)
        assert answer_text(Target(None, None, "x"), calibrated) == f"◈ {g.EMPTY}"
        reached = Target(2300, 2300.0, "x", maintained=True)
        assert answer_text(reached, goal) == f"{REACHED}  → 2300 kcal"
        auto = Goal("lose", 0.5, "kg", "week", "moderate", auto=True)
        assert answer_text(Target(2000, 2500.0, "x", 0.45), auto) == (
            f"{AUTO} 0.45  → 2000 kcal"
        )


class TestGoalExtras:
    def test_opens_at_the_newest_weight_with_calibrated_enabled(
        self, tab: BodyTab
    ) -> None:
        newest = weights()[max(weights())]
        assert tab.vars.goal.at_kg.get() == f"{newest:g}"
        assert tab.vars.goal.target.get() == ""
        assert tab.vars.goal.floor.get() == "2000"
        assert _calibrated_state(tab) == "normal"
        assert f"{TARGET} 65 kg {g.IDEAL}" in tab.vars.blocks["outlook"].get()
        assert "◈" in tab.vars.blocks["accuracy"].get()

    def test_auto_and_floor_are_saved(self, tab: BodyTab) -> None:
        tab.vars.goal.auto.set("1")
        tab.vars.goal.floor.set("2100")
        tab.goal_changed()
        assert saved_goal().auto
        assert saved_goal().floor == 2100
        assert tab.vars.goal.answer.get().startswith(AUTO)
        tab.vars.goal.floor.set("junk")  # unreadable: kept
        tab.goal_changed()
        assert saved_goal().floor == 2100
        tab.vars.goal.floor.set("50")  # out of range: the default
        tab.goal_changed()
        assert saved_goal().floor == 2000

    def test_at_weight_moves_the_answer_but_is_not_saved(self, tab: BodyTab) -> None:
        before = tab.vars.goal.answer.get()
        tab.vars.goal.at_kg.set("60")
        tab.refresh()
        assert tab.vars.goal.answer.get() != before
        tab.vars.goal.at_kg.set("nonsense")  # back to the newest weigh-in
        tab.refresh()
        assert tab.vars.goal.answer.get() == before

    def test_target_save_reject_and_clear(self, tab: BodyTab) -> None:
        tab.vars.goal.target.set("5")
        tab.save_target()
        assert tab.vars.status.get().startswith(g.ERROR)
        tab.vars.goal.target.set("80")
        tab.save_target()
        assert saved_target_kg() == 80.0
        assert tab.vars.status.get() == f"{g.OK} {TARGET} 80 kg"
        assert tab.vars.goal.answer.get().startswith(REACHED)
        tab.vars.goal.target.set(" ")
        tab.save_target()
        assert saved_target_kg() is None
        assert tab.vars.status.get() == f"{g.OK} {TARGET} {g.NO_VALUE}"

    def test_saving_the_newest_weight_moves_the_at_weight(self, tab: BodyTab) -> None:
        tab.vars.logs.weight.set("70")
        tab.vars.logs.weight_day.set("2020-01-01")  # an old day: no move
        tab.save_weight()
        assert tab.vars.goal.at_kg.get() != "70"
        tab.vars.logs.weight_day.set(now_local().date().isoformat())
        tab.save_weight()
        assert tab.vars.goal.at_kg.get() == "70"

    def test_ranges_refit_the_prediction(self, tab: BodyTab) -> None:
        tab.set_range(30)
        thirty = tab.vars.blocks["outlook"].get()
        tab.set_range(None)
        assert tab.vars.blocks["outlook"].get() != thirty
        # The fake_tk patch puts a FakeCanvas where the type says tk.Canvas.
        canvas = cast("FakeCanvas", tab._canvas)
        assert "polygon" in [kind for kind, _, _ in canvas.drawn]


def test_calibrated_disabled_without_data() -> None:
    set_profile(birth="2000-05-22", height_cm=169.0, sex="m")
    with fake_tk(), patch.object(_gatelock_body, "publish_after_log_detached"):
        body = BodyTab(FakeNotebook())
    assert _calibrated_state(body) == "disabled"
    assert body.vars.blocks["accuracy"].get() == f"{g.CLOCK} {g.EMPTY}"
