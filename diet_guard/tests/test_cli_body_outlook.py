"""CLI ``body``: target weight, auto rate + floor, the @ weight, new blocks.

State is redirected by conftest; ``_cli_body.publish_after_log`` is patched
there too, so no command here reaches the network.
"""

from __future__ import annotations

import pytest

from diet_guard._body_prefs import saved_goal, saved_target_kg
from diet_guard._body_store import set_profile
from diet_guard._cli import main


def _run(capsys: pytest.CaptureFixture[str], *argv: str) -> tuple[int, str]:
    code = main(list(argv))
    return code, capsys.readouterr().out


@pytest.fixture(autouse=True)
def _person(capsys: pytest.CaptureFixture[str]) -> None:
    set_profile(birth="2000-05-22", height_cm=169.0, sex="m")
    _run(capsys, "weight", "72.6")


class TestBodyOutlook:
    def test_blocks_follow_the_goal(self, capsys: pytest.CaptureFixture[str]) -> None:
        _, out = _run(capsys, "body")
        assert "Target weight: 65 kg (default" in out
        assert "Trend weight: 72.6 kg" in out
        assert "Accuracy (last 28 days)" in out
        assert out.index("eat") < out.index("Target weight") < out.index("BMI ")

    def test_target_kg_saves_rejects_and_clears(
        self, capsys: pytest.CaptureFixture[str]
    ) -> None:
        code, out = _run(capsys, "body", "--target-kg", "5")
        assert code == 1
        assert out.startswith("target must be between 20 and 400 kg")
        code, out = _run(capsys, "body", "--target-kg", "75")
        assert code == 0
        assert out.startswith("target saved.")
        assert saved_target_kg() == 75.0
        assert "Target weight reached: to maintain" in out
        _run(capsys, "body", "--target-kg", "0")
        assert saved_target_kg() is None

    def test_auto_floor_and_at(self, capsys: pytest.CaptureFixture[str]) -> None:
        _, out = _run(
            capsys, "body", "--auto", "--floor", "1900", "--at", "65", "--save"
        )
        assert "(auto, floor 1900 kcal)" in out
        assert "Computed at 65 kg (not saved)." in out
        assert saved_goal().auto
        assert saved_goal().floor == 1900
        _run(capsys, "body", "--no-auto", "--floor", "99", "--save")
        assert not saved_goal().auto
        assert saved_goal().floor == 2000  # out of range: the default
