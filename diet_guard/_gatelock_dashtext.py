"""The gate's detail panel text: recent meals, macros and the protein target.

Split out of :mod:`._gatelock_mealflow` (250-line limit).
"""

from __future__ import annotations

from diet_guard import _gatelock_glyphs as g
from diet_guard._budget_derived import protein_target_g
from diet_guard._rough import FOOD, NOTHING, entry_kind
from diet_guard._state import entry_kcal
from diet_guard._state_today import today_entries, today_total_macros

__all__ = ["dashboard_text"]

# How many recent meals the dashboard lists.
_DASHBOARD_ROWS = 5
# ISO timestamp "YYYY-MM-DDTHH:MM:SS": HH:MM is characters 11..16.
_TIME_SLICE = slice(11, 16)
# Width a meal description is truncated to in the dashboard.
_DASH_DESC_WIDTH = 22


def _amount(entry: dict[str, object]) -> str:
    """The entry's calories, or its state's glyph: an unknown is not a zero."""
    kind = entry_kind(entry)
    if kind in {FOOD, NOTHING}:
        return f"{entry_kcal(entry):>5.0f} kcal"
    return f"{g.source_glyph(kind):>5}"


def dashboard_text() -> str:
    """Build the detail panel: recent meals, then macros and protein."""
    lines = ["────────────────────────────────────────"]
    entries = today_entries()
    if entries:
        for entry in entries[-_DASHBOARD_ROWS:]:
            clock = str(entry.get("time", ""))[_TIME_SLICE]
            desc = str(entry.get("desc", "?"))[:_DASH_DESC_WIDTH]
            lines.append(
                f"  {clock:>5}  {desc:<{_DASH_DESC_WIDTH}}  {_amount(entry)}",
            )
    else:
        lines.append(f"  {g.EMPTY}")
    protein, carbs, fat = today_total_macros()
    lines.append(f"  {g.PROTEIN} {protein:g}  {g.CARBS} {carbs:g}  {g.FAT} {fat:g}  g")
    target = protein_target_g()
    if target is not None:
        left = round(target - protein, 1)
        lines.append(f"  {g.PROTEIN} {protein:g} / {target:g} g  {g.BUDGET} {left:g} g")
    return "\n".join(lines)
