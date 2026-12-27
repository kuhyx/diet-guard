"""The gate that waited behind another locker, and the publish that failed."""

from __future__ import annotations

from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

from gatelock import QueueResult
import pytest

from diet_guard import _cli_gate, _gatelock_turn, _sync_events
from diet_guard._cli_gate import cmd_gate
from diet_guard._gatelock_support import NothingOwedError
from diet_guard._gatelock_turn import take_turn
from diet_guard._sync_events import publish_after_log, publish_pending

if TYPE_CHECKING:
    from pathlib import Path


def _wait(*blocked_by: str) -> object:
    result = QueueResult(waited_seconds=9.0, blocked_by=blocked_by, timed_out=False)
    return patch.object(_gatelock_turn, "wait_for_turn", return_value=result)


class TestTakeTurn:
    """What the gate owes is read after the wait, not before it."""

    def test_a_free_screen_is_taken_without_a_pull(self) -> None:
        """No wait means the pull before the lock is still fresh."""
        arbiter = MagicMock()
        with _wait(), patch.object(_gatelock_turn, "pull_peer_logs") as pull:
            assert take_turn(MagicMock(), arbiter, lambda: [480]) == [480]
        pull.assert_not_called()
        arbiter.acquire_holder.assert_called_once_with()

    def test_slots_logged_during_the_wait_are_dropped(self) -> None:
        """The pull may clear one slot and leave another."""
        owed = [480, 645]
        with (
            _wait("tutor_gate"),
            patch.object(
                _gatelock_turn, "pull_peer_logs", side_effect=lambda: owed.remove(480)
            ),
        ):
            assert take_turn(MagicMock(), MagicMock(), lambda: list(owed)) == [645]

    def test_nothing_owed_opens_nothing(self) -> None:
        """The claim and the root go, so nothing queues behind a ghost."""
        root, arbiter = MagicMock(), MagicMock()
        with _wait("tutor_gate"), pytest.raises(NothingOwedError):
            take_turn(root, arbiter, list)
        arbiter.release.assert_called_once_with()
        arbiter.acquire_holder.assert_not_called()
        root.destroy.assert_called_once_with()

    def test_a_failed_pull_keeps_the_lock(self) -> None:
        """Offline, the local log decides."""
        with (
            _wait("tutor_gate"),
            patch.object(_gatelock_turn, "pull_peer_logs", return_value="offline"),
        ):
            assert take_turn(MagicMock(), MagicMock(), lambda: [480]) == [480]

    def test_the_cli_reports_it_and_frees_the_lock(self) -> None:
        """No window is an ordinary end, not a crash."""
        lines: list[str] = []
        with (
            patch.object(_cli_gate, "gate_is_due", return_value=True),
            patch.object(_cli_gate, "MealGate", side_effect=NothingOwedError),
            patch.object(_cli_gate, "acquire_gate_lock", return_value=MagicMock()),
            patch.object(_cli_gate, "release_gate_lock") as release,
            patch.object(_cli_gate, "wait_for_display", return_value=True),
        ):
            assert cmd_gate(lines.append, check=False, demo=False) == 0
        release.assert_called_once()
        assert "another device" in lines[-1]


class TestPublishRetry:
    """A publish that did not complete is tried again by the next tick."""

    def test_a_failure_leaves_the_marker_and_success_removes_it(self) -> None:
        """The marker is what the next tick looks for."""
        with patch.object(_sync_events, "pull_shared_log", return_value="offline"):
            assert publish_after_log() == "offline"
        assert publish_pending()
        with patch.object(_sync_events, "pull_shared_log", return_value=None):
            assert publish_after_log() is None
        assert not publish_pending()

    def test_an_unwritable_marker_does_not_stop_the_publish(
        self, tmp_path: Path
    ) -> None:
        """The marker is a help, not a condition."""
        blocker = tmp_path / "file"
        blocker.write_text("")
        with (
            patch.object(_sync_events, "PUBLISH_PENDING_FILE", blocker / "x"),
            patch.object(_sync_events, "pull_shared_log", return_value=None) as pull,
        ):
            assert publish_after_log() is None
        pull.assert_called_once_with()

    @pytest.mark.parametrize(
        ("reason", "said"), [(None, "published"), ("offline", "offline")]
    )
    def test_the_not_due_tick_retries(self, reason: str | None, said: str) -> None:
        """Only with a marker: the usual tick stays off the network."""
        lines: list[str] = []
        with (
            patch.object(_cli_gate, "gate_is_due", return_value=False),
            patch.object(_cli_gate, "publish_after_log", return_value=reason) as again,
        ):
            cmd_gate(lines.append, check=False, demo=False)
            again.assert_not_called()
            _sync_events.PUBLISH_PENDING_FILE.touch()
            cmd_gate(lines.append, check=False, demo=False)
        again.assert_called_once_with()
        assert said in lines[1]
