"""The PC gate's glyph vocabulary: one shape per concept, no words.

kuhy's textgate rule (2026-11-08): nothing the gate paints carries a word.
Every Tk surface draws from this one table so a concept looks the same on the
Log Meal, History and Body tabs. Plain geometric BMP characters only, all in
DejaVu Sans: colour emoji can crash Tk 8.6 and the gate is the one window
that must never fail to draw. ``test_gate_no_words`` is the guard.

The macro shapes match the phone app's ``MacroKind`` (protein circle, carbs
triangle, fat square), so one vocabulary reads the same on both devices.
"""

from __future__ import annotations

from typing import Final

from diet_guard._rough import PHONE_CLAUDE, PHONE_MODEL

# Status cues: the status line shows one of these instead of a sentence.
OK: Final = "✓"
ERROR: Final = "✗"
BUSY: Final = "⋯"
EMPTY: Final = "∅"
DEMO_ONLY: Final = "⊘"
WARN: Final = "⚠"
UNSURE: Final = "?"

# Fields and concepts.
FOOD: Final = "✎"
AMOUNT: Final = "⚖"
PROTEIN: Final = "●"
CARBS: Final = "▲"
FAT: Final = "■"
MACRO_COLORS: Final = {"protein": "#6abf69", "carbs": "#e0a33a", "fat": "#8fb4f2"}
BUDGET: Final = "⚑"
CLOCK: Final = "◷"
AVERAGE: Final = "⌀"
BIRTH: Final = "✱"
RESTING: Final = "☾"
IDEAL: Final = "◎"
STEPS: Final = "⇶"
MEASURED: Final = "◉"
TIMES: Final = "\N{MULTIPLICATION SIGN}"
ITEMS: Final = TIMES
GRAMS: Final = "g"

# Actions.
SUBMIT: Final = "✓"
EDIT: Final = "✎"
SAVE: Final = "✓"
DELETE: Final = "⌫"
CLOSE: Final = "✕"
SYNC: Final = "⟳"
DELIVERY: Final = "▣"
FILL_ALL: Final = "⇊"
INFINITE: Final = "∞"
UNLOCKING: Final = "⇥"

# The Claude estimate button: idle, one frame per poll tick while working
# (the spinner), and the error state it rests in until the next click. Idle is
# the monochrome four-pointed star, not the sparkles emoji (U+2728): that one
# is only in FreeSerif and Noto Color Emoji here, and a colour-emoji fallback
# can crash Tk 8.6 -- the one window that must never fail to draw.
CLAUDE: Final = "✦"
CLAUDE_BUSY: Final = "◐◓◑◒"
CLAUDE_FAILED: Final = "⚠"

# Notebook tabs.
TAB_LOG: Final = "✚"
TAB_HISTORY: Final = "▦"
TAB_BODY: Final = "♙"

# Profile sex, goal direction and goal span.
MALE: Final = "♂"
FEMALE: Final = "♀"
DIRECTION: Final = {"lose": "↓", "maintain": "=", "gain": "↑"}
SPAN: Final = {"day": "◔", "week": "◑", "month": "◕", "year": "●"}

# Summaries: the year's tally, an empty value, and how an average compared
# with its budget (``AverageBand`` values; shape and fill grow with the excess).
YEAR_TOTAL: Final = "Σ"
DASH: Final = "\N{EN DASH}"
NO_VALUE: Final = DASH
BAND: Final = {"under": "✓", "slightly_over": "△", "very_over": "▲"}

# Weekday header: weekdays small, the weekend larger (no day names).
WEEKDAY: Final = "•"
WEEKEND: Final = "●"
WEEKDAY_DOTS: Final = (WEEKDAY,) * 5 + (WEEKEND,) * 2


def source_glyph(source: str) -> str:
    """Where a nutrition came from: food bank, staple, catering, typed, looked up."""
    head = source.split(":", 1)[0].strip()
    return {
        "food bank": "▤",
        "staple": "★",
        "catering": DELIVERY,
        "claude": CLAUDE,
        PHONE_CLAUDE: CLAUDE,
        PHONE_MODEL: "✧",
        "manual": FOOD,
        "rough": BUSY,
        "unsure": UNSURE,
        "skipped": EMPTY,
    }.get(head, "≈")
