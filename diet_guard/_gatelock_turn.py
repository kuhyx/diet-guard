"""Waiting for the screen, then asking again which slots are still owed.

Another locker (tutor_gate, the workout lock) can hold the screen for hours, and
the gate waits behind it with no window. What it owed when it started waiting is
old by then: a meal logged on the phone or the laptop meanwhile would be asked
for a second time. So after a real wait the peers are pulled once more and the
slots are read again, and a gate that owes nothing never opens.
"""

from __future__ import annotations

import logging
from typing import TYPE_CHECKING

from gatelock import wait_for_turn

from diet_guard._gatelock_support import NothingOwedError
from diet_guard._sync_refresh import pull_peer_logs

if TYPE_CHECKING:
    from collections.abc import Callable
    from tkinter import Misc

    from gatelock import Arbiter

_logger = logging.getLogger(__name__)


def take_turn(root: Misc, arbiter: Arbiter, owed: Callable[[], list[int]]) -> list[int]:
    """Wait behind stronger lockers, take the screen, return the owed slots.

    Args:
        root: The gate's Tk root, destroyed when no window is needed.
        arbiter: The gate's published claim, released when no window is needed.
        owed: Reads the slots the gate must collect, from the local log.

    Returns:
        The slots to collect, ascending.

    Raises:
        NothingOwedError: Everything was logged while the gate waited.
    """
    if wait_for_turn(arbiter).blocked_by:
        reason = pull_peer_logs()
        if reason is not None:
            _logger.warning("pull after the wait failed, using local log: %s", reason)
        if not owed():
            arbiter.release()
            root.destroy()
            raise NothingOwedError
    arbiter.acquire_holder()
    return owed()
