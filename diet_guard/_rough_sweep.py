"""The Claude worker turns rough notes into estimates, a few minutes later.

A rough note (:mod:`diet_guard._rough`) is only text: it took its slot and
opened the lock at once, on whichever device it was written. This loop, inside
``claude-worker``, pulls the peers' logs every :data:`INTERVAL_S`, estimates
each note and replaces it.

An entry is immutable once synced (its clock comes from its ``time``), so the
note is not edited: it is tombstoned, and an estimate with the same time and
slot is written next to it. The estimate's id is derived from the note's, so two
PCs that answer the same note end up with one entry.

An answer that names no food ("ate something") is tried :data:`TRIES` times and
then becomes ``unsure``: known to be eaten, never known what. An outage or a
timeout changes nothing and is tried again at the next round.
"""

from __future__ import annotations

import asyncio
from collections import Counter
from dataclasses import replace
import logging
from typing import TYPE_CHECKING, Final
import uuid

from diet_guard import _claude_sync
from diet_guard._claude_estimate import INVALID, EstimateError, estimate_meal_async
from diet_guard._claude_log import SOURCE
from diet_guard._claude_schema import Estimate
from diet_guard._rough import ROUGH, UNSURE
from diet_guard._state import load_log
from diet_guard._state_sync import read_raw_log, resign_entry, write_raw_log

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable

    type Estimator = Callable[[str | None, bytes | None], Awaitable[Estimate]]

INTERVAL_S: Final = 300.0
TRIES: Final = 3

#: A fixed namespace: the same note always maps to the same estimate id.
_NAMESPACE: Final = uuid.UUID("8f0b7b52-0c1d-5a53-8f0e-2f6f7c9a1d34")
#: What the estimate takes over from the note.
_KEPT: Final = ("time", "slot", "slot_min")
#: The numbers of an ``unsure`` entry; its words are the note's own.
_NO_FOOD: Final = Estimate(
    desc="", grams=0.0, kcal=0.0, protein_g=0.0, carbs_g=0.0, fat_g=0.0
)
_logger = logging.getLogger(__name__)


def filled_id(rough_id: str) -> str:
    """The id of the entry that replaces note ``rough_id``."""
    return str(uuid.uuid5(_NAMESPACE, rough_id))


def rough_entries() -> list[dict[str, object]]:
    """Every note still waiting for an estimate, oldest day first."""
    log = load_log()
    return [e for day in sorted(log) for e in log[day] if e.get("source") == ROUGH]


def replace_rough(rough_id: str, estimate: Estimate, source: str) -> bool:
    """Tombstone the note and put ``estimate`` in its place, in one write.

    Returns:
        False when the note is gone: undone, or answered by the other PC.
    """
    log = read_raw_log()
    for entries in log.values():
        for index, note in enumerate(entries):
            if note.get("id") != rough_id or note.get("deleted"):
                continue
            entries[index] = resign_entry({**note, "deleted": True})
            filled: dict[str, object] = {
                "id": filled_id(rough_id),
                **{key: note[key] for key in _KEPT if key in note},
                "desc": estimate.desc,
                "grams": estimate.grams,
                "kcal": estimate.kcal,
                "protein_g": estimate.protein_g,
                "carbs_g": estimate.carbs_g,
                "fat_g": estimate.fat_g,
                "source": source,
            }
            if estimate.components:
                filled["components"] = [dict(item) for item in estimate.components]
            if all(entry.get("id") != filled["id"] for entry in entries):
                entries.append(resign_entry(filled))
            write_raw_log(log)
            return True
    return False


class RoughSweeper:
    """The loop: pull, estimate each note, write, publish."""

    def __init__(
        self,
        log_lock: asyncio.Lock,
        estimate: Estimator = estimate_meal_async,
    ) -> None:
        """Share ``log_lock`` with the request handler: one log writer at a time."""
        self._log_lock = log_lock
        self._estimate = estimate
        self._refused: Counter[str] = Counter()

    async def run(
        self, sleep: Callable[[float], Awaitable[None]] = asyncio.sleep
    ) -> None:
        """Sweep now and then every :data:`INTERVAL_S`, until cancelled."""
        while True:
            try:
                await self.sweep()
            except Exception:
                _logger.exception("rough notes: this round failed")
            await sleep(INTERVAL_S)

    async def sweep(self) -> int:
        """One round; the number of notes replaced."""
        async with self._log_lock:
            reason = await asyncio.to_thread(_claude_sync.pull_peers)
        if reason is not None:
            _logger.info("rough notes wait, no fresh log: %s", reason)
            return 0
        done = 0
        for note in await asyncio.to_thread(rough_entries):
            try:
                done += await self._answer(str(note["id"]), str(note["desc"]))
            except EstimateError as err:
                _logger.warning("rough notes wait, Claude is out: %s", err)
                break
        if done:
            async with self._log_lock:
                reason = await asyncio.to_thread(_claude_sync.publish)
            _logger.info("rough notes answered: %d (publish: %s)", done, reason or "ok")
        return done

    async def _answer(self, rough_id: str, text: str) -> bool:
        """Replace one note; False when it stays for a later round."""
        source = SOURCE
        try:
            estimate = await self._estimate(text, None)
        except EstimateError as err:
            if err.code != INVALID:
                raise
            self._refused[rough_id] += 1
            if self._refused[rough_id] < TRIES:
                return False
            source, estimate = UNSURE, replace(_NO_FOOD, desc=text)
        async with self._log_lock:
            return await asyncio.to_thread(replace_rough, rough_id, estimate, source)
