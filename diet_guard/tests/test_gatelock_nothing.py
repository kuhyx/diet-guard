"""Enter without calories: rough notes, and the question after "nothing"."""

from __future__ import annotations

from typing import TYPE_CHECKING

from diet_guard import _gatelock_glyphs as g
from diet_guard._foodbank import read_food_bank
from diet_guard._state_today import today_entries

if TYPE_CHECKING:
    from diet_guard._gatelock import MealGate


def _enter(gate: MealGate, text: str) -> None:
    """Type ``text`` for a fresh slot and press Enter."""
    gate._pending = [480, 720]
    gate._set_desc(text)
    gate._on_submit()


def _sources() -> list[object]:
    return [entry["source"] for entry in today_entries()]


def test_a_note_is_logged_at_once(gate: MealGate) -> None:
    _enter(gate, "some chicken and potatoes")
    assert _sources() == ["rough"]
    assert gate._pending == [720]
    assert "0 kcal" not in gate._vars.status.get()
    assert g.BUSY in gate._vars.dashboard.get()
    assert read_food_bank() == {}


def test_a_known_food_still_fills_the_form(gate: MealGate) -> None:
    _enter(gate, "apple")
    assert today_entries() == []
    assert gate._vars.status.get() == g.BUSY


def test_the_third_nothing_in_a_row_is_asked_about(gate: MealGate) -> None:
    for _ in range(3):
        _enter(gate, "nothing")
    assert _sources() == ["manual", "manual"]
    assert g.UNSURE in gate._vars.status.get()
    assert gate._nothing is not None
    gate._nothing.pick("unsure")
    assert _sources() == ["manual", "manual", "unsure"]
    assert gate._pending == [720]


def test_asking_again_reuses_the_same_question(gate: MealGate) -> None:
    for _ in range(3):
        _enter(gate, "nothing")
    first = gate._nothing
    _enter(gate, "nothing")
    assert gate._nothing is first
    assert _sources() == ["manual", "manual"]
