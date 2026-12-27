"""The worker's sweep: a rough note becomes an estimate, or stays unknown."""

from __future__ import annotations

import asyncio
from unittest.mock import AsyncMock, patch

import pytest

from diet_guard import _claude_sync, _rough_sweep
from diet_guard._claude_estimate import INVALID, TIMEOUT, EstimateError
from diet_guard._claude_schema import Estimate
from diet_guard._estimator import Nutrition
from diet_guard._rough import ROUGH, UNSURE
from diet_guard._rough_sweep import RoughSweeper, filled_id, replace_rough
from diet_guard._state import load_log, log_meal
from diet_guard._state_sync import read_raw_log, undo_last_today

PLATE = Estimate(
    desc="chicken with potatoes",
    grams=450,
    kcal=620,
    protein_g=45,
    carbs_g=60,
    fat_g=20,
    components=({"name": "chicken", "grams": 180.0},),
)
_UNKNOWN = Nutrition(kcal=0, protein_g=0, carbs_g=0, fat_g=0, grams=0, source=ROUGH)


class _StopError(Exception):
    """Ends the endless loop in a test."""


def _note(text: str = "some chicken and potatoes") -> dict[str, object]:
    return log_meal(text, _UNKNOWN, 645)


def _entries() -> list[dict[str, object]]:
    return [entry for day in load_log().values() for entry in day]


def _sweep(estimate: AsyncMock, rounds: int = 1) -> list[int]:
    async def go() -> list[int]:
        sweeper = RoughSweeper(asyncio.Lock(), estimate)
        return [await sweeper.sweep() for _ in range(rounds)]

    return asyncio.run(go())


def test_a_note_becomes_one_estimate_in_the_same_slot() -> None:
    """Same time and slot, new id, and the note stays as a tombstone."""
    note = _note()
    with patch.object(_claude_sync, "publish", return_value=None) as publish:
        assert _sweep(AsyncMock(return_value=PLATE), rounds=2) == [1, 0]
    publish.assert_called_once_with()
    (entry,) = _entries()
    assert entry["id"] == filled_id(str(note["id"]))
    assert [entry[key] for key in ("time", "slot", "slot_min")] == [
        note[key] for key in ("time", "slot", "slot_min")
    ]
    assert (entry["desc"], entry["kcal"], entry["source"]) == (
        PLATE.desc,
        620,
        "claude",
    )
    assert entry["components"] == [{"name": "chicken", "grams": 180.0}]
    (raw,) = read_raw_log().values()
    assert [bool(item.get("deleted")) for item in raw] == [True, False]


def test_a_note_undone_meanwhile_is_left_alone() -> None:
    """The user's undo wins over an estimate that was under way."""
    note = _note()
    undo_last_today()
    assert not replace_rough(str(note["id"]), PLATE, "claude")
    assert _entries() == []


def test_the_other_pcs_estimate_is_not_doubled() -> None:
    """Its entry arrived but the note is still live: only the note goes."""
    note = _note()
    raw = read_raw_log()
    (day,) = raw
    raw[day].append({**note, "id": filled_id(str(note["id"])), "source": "claude"})
    _rough_sweep.write_raw_log(raw)
    assert replace_rough(str(note["id"]), PLATE, "claude")
    assert len(read_raw_log()[day]) == 2


def test_no_fresh_log_means_no_model_call() -> None:
    """The other PC may have answered already."""
    _note()
    estimate = AsyncMock(return_value=PLATE)
    with patch.object(_claude_sync, "pull_peers", return_value="offline"):
        assert _sweep(estimate) == [0]
    estimate.assert_not_awaited()


def test_an_outage_ends_the_round_and_changes_nothing() -> None:
    """The second note is not tried against a model that is out."""
    _note()
    _note("soup")
    estimate = AsyncMock(side_effect=EstimateError(TIMEOUT, "slow"))
    with patch.object(_claude_sync, "publish") as publish:
        assert _sweep(estimate, rounds=4) == [0] * 4
    publish.assert_not_called()
    assert estimate.await_count == 4
    assert {entry["source"] for entry in _entries()} == {ROUGH}


def test_words_that_name_no_food_become_unsure_after_three_tries() -> None:
    """One bad answer may be the model's; three are the note's."""
    _note("ate something")
    estimate = AsyncMock(side_effect=EstimateError(INVALID, "grams 0"))
    assert _sweep(estimate, rounds=4) == [0, 0, 1, 0]
    (entry,) = _entries()
    assert (entry["desc"], entry["source"]) == ("ate something", UNSURE)


def test_the_loop_survives_a_failed_round() -> None:
    """A bug in one round must not end the sweep for good."""
    sweeper = RoughSweeper(asyncio.Lock())
    sleep = AsyncMock(side_effect=[None, _StopError])
    with (
        patch.object(sweeper, "sweep", AsyncMock(side_effect=[OSError("disk"), 0])),
        pytest.raises(_StopError),
    ):
        asyncio.run(sweeper.run(sleep))
    assert sleep.await_count == 2
