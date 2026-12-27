"""The meal prompt the phone uses when it asks a model itself.

The phone falls back to Claude on the phone, then to a small model there, when
this PC does not answer (``docs/DOCS-claude-relay-phone.md``). Both read the
same rules as the PC: ``skills/diet-food/SKILL.md`` for Claude, the short
``LOCAL.md`` for the small model, and :data:`SCHEMA`. This module is their one
source: ``scripts/build_phone_meal_prompt.py`` writes :func:`phone_prompt` into
the app, and ``test_claude_phone.py`` fails when the two differ.
"""

from __future__ import annotations

from typing import Any

from diet_guard._claude_sandbox import SKILL_DIR, skill_text
from diet_guard._claude_schema import SCHEMA


def local_text() -> str:
    """The small model's system prompt."""
    return SKILL_DIR.joinpath("LOCAL.md").read_text(encoding="utf-8").strip()


def phone_prompt() -> dict[str, Any]:
    """What the app ships: both system prompts and the answer's schema."""
    return {"system": skill_text(), "local_system": local_text(), "schema": SCHEMA}
