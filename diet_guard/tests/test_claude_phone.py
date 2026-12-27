"""The phone's copy of the meal prompt, message and checks matches this PC's."""

from __future__ import annotations

import importlib.util
import json
from pathlib import Path
from typing import TYPE_CHECKING

from diet_guard._claude_phone import local_text, phone_prompt
from diet_guard._estimator import Nutrition
from diet_guard._foodbank import remember_food
from diet_guard._foodbank_search import search_foods
from diet_guard._gatelock_glyphs import source_glyph
from diet_guard._rough import PHONE_MODEL

if TYPE_CHECKING:
    from types import ModuleType

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "build_phone_meal_prompt.py"
HINT = "run scripts/build_phone_meal_prompt.py"


def _script() -> ModuleType:
    spec = importlib.util.spec_from_file_location("build_phone_meal_prompt", SCRIPT)
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_the_app_ships_this_prompt_and_schema() -> None:
    """A changed skill or schema must reach the phone."""
    shipped = json.loads(_script().PROMPT_FILE.read_text(encoding="utf-8"))
    assert shipped == phone_prompt(), HINT


def test_the_shared_cases_are_what_this_pc_does() -> None:
    """The Dart test reads these cases; here they are checked against the code."""
    script = _script()
    shared = json.loads(script.CASES_FILE.read_text(encoding="utf-8"))
    assert shared == script.cases(), HINT
    assert any(case["estimate"] for case in shared["answers"])
    assert any(case["estimate"] is None for case in shared["answers"])


def test_the_small_models_prompt_is_short_and_carries_the_rules() -> None:
    """It reads 20 to 40 tokens a second: the prompt stays under 2000 letters."""
    text = local_text()
    assert len(text) < 2000
    assert "Never invent a meal" in text
    assert all(key in text for key in phone_prompt()["schema"]["required"])


def test_a_small_models_meal_is_no_food_to_suggest() -> None:
    """Less sure than Claude: its numbers must not feed later estimates."""
    meal = Nutrition(100, 1, 2, 3, 50, PHONE_MODEL)
    remember_food("pierogi", meal)
    assert search_foods("pierogi") == []
    assert source_glyph(PHONE_MODEL) != source_glyph("claude")
    assert source_glyph(PHONE_MODEL) != source_glyph("something else")
