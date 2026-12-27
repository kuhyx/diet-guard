"""``ate`` a little before a checkpoint counts for that checkpoint.

The rule itself is pinned minute by minute by the ``early`` section of the
shared fixture (``test_meal_schedule_vectors.py``); this is the wiring.
"""

from __future__ import annotations

from datetime import UTC, datetime
from unittest.mock import patch

import pytest

from diet_guard import _cli_log
from diet_guard._cli_log import Portion
from diet_guard._meal_schedule import DEFAULT_SCHEDULE


@pytest.mark.parametrize(("logged", "slot"), [({480, 720}, 960), ({480}, 720)])
def test_ate_reads_what_is_already_logged(logged: set[int], slot: int) -> None:
    """At 15:10 the 16:00 slot is next, but an open 12:00 one goes first."""
    portion = Portion(grams=None, count=None, per_grams=None)
    now = datetime(2026, 1, 1, 15, 10, tzinfo=UTC)
    with (
        patch.object(_cli_log, "now_local", return_value=now),
        patch.object(_cli_log, "logged_slots_today", return_value=logged),
    ):
        assert _cli_log._resolve_target(portion, DEFAULT_SCHEDULE) == (None, slot)
