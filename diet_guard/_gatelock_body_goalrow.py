"""The Body tab's goal rows: the goal sentence and its extras.

Split from :mod:`diet_guard._gatelock_body_widgets` for the 250-line cap.

* ``[↓] [0.5][v] [kg] / [◑] [▄]  → 2019 kcal [✓]`` -- every choice a glyph;
* ``[⚙] ≥ [2000] kcal   @ [68.6] kg   ⊙ [  ] kg [✓]`` -- the auto rate and
  its floor (saved in the goal), the @ weight the target is computed at
  (never saved), and the typed target weight (empty = the ideal default).

.. note::
   Builds ``tkinter`` widgets, so it **must** appear in
   ``diet_guard.tests._gate_fixtures._GATE_TK_MODULES``.
"""

from __future__ import annotations

import tkinter as tk
from typing import TYPE_CHECKING

from diet_guard import _gatelock_glyphs as g
from diet_guard._body_energy import (
    ACTIVITY_CHOICES,
    DIRECTIONS,
    PRESET_AMOUNTS,
    TIME_UNITS,
    WEIGHT_UNITS,
)
from diet_guard._gatelock_body_glyphs import ACTIVITY
from diet_guard._gatelock_body_parts import (
    TOGGLE,
    Cycle,
    block,
    button,
    entry,
    font,
    label,
    row,
)
from diet_guard._gatelock_body_projection import TARGET
from diet_guard._gatelock_calendar_types import _ACCENT
from diet_guard._gatelock_spacing import MD
from diet_guard._gatelock_typography import SUBTITLE, TITLE
from diet_guard._gatelock_ui import BG

if TYPE_CHECKING:
    from diet_guard._gatelock_body_vars import BodyCallbacks, BodyVars

__all__ = ["AUTO", "build_goal"]

# The auto rate: the largest loss that keeps the target at or above the floor.
AUTO = "⚙"


def _extras(parent: tk.Misc, vars_: BodyVars, cb: BodyCallbacks) -> None:
    goal = vars_.goal
    line = row(parent)
    tk.Checkbutton(
        line,
        text=AUTO,
        variable=goal.auto,
        onvalue="1",
        offvalue="0",
        command=cb.goal_changed,
        font=font(SUBTITLE),
        **TOGGLE,
    ).pack(side="left")
    label(line, "≥")
    entry(line, goal.floor, 5)
    label(line, "kcal")
    label(line, "@")
    entry(line, goal.at_kg, 6)
    label(line, "kg")
    button(line, g.OK, cb.goal_changed)
    # A second line: with 44 px fields one line is wider than the screen.
    line = row(parent)
    label(line, TARGET, SUBTITLE)
    entry(line, goal.target, 6)
    label(line, "kg")
    button(line, g.SAVE, cb.save_target)


def build_goal(parent: tk.Misc, vars_: BodyVars, cb: BodyCallbacks) -> Cycle:
    """Build both goal rows and the maintenance block; return the activity menu."""
    goal = vars_.goal
    line = row(parent)
    Cycle(line, goal.direction, [g.DIRECTION[d] for d in DIRECTIONS], cb)
    entry(line, goal.amount, 5, SUBTITLE)
    Cycle(line, goal.amount, [f"{a:g}" for a in PRESET_AMOUNTS], cb)
    Cycle(line, goal.weight_unit, list(WEIGHT_UNITS), cb)
    label(line, "/", SUBTITLE)
    Cycle(line, goal.time_unit, [g.SPAN[t] for t in TIME_UNITS], cb)
    activity = Cycle(line, goal.activity, [ACTIVITY[k] for k in ACTIVITY_CHOICES], cb)
    tk.Label(
        line, textvariable=goal.answer, font=(*font(TITLE), "bold"), bg=BG, fg=_ACCENT
    ).pack(side="left", padx=(MD, 0))
    button(line, g.OK, cb.goal_changed)
    _extras(parent, vars_, cb)
    block(parent, vars_.blocks["table"])
    return activity
