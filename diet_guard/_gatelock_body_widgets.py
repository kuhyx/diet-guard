"""Widget builders for the gate's Body tab.

Split from :mod:`diet_guard._gatelock_body` (the controller) for the 250-line
cap. Everything here only builds and packs; every value lives in
:class:`~diet_guard._gatelock_body_vars.BodyVars` and every action is a
callback.

Layout, top to bottom: the goal rows (:mod:`._gatelock_body_goalrow`), then
weight with the graph and its prediction beside BMI, ideal weight, resting
burn and the accuracy check, then workouts and the week plan, then the
profile (set up once -- first instead while incomplete) and last the
body-fat log.

.. note::
   Builds ``tkinter`` widgets, so it **must** appear in
   ``diet_guard.tests._gate_fixtures._GATE_TK_MODULES``.
"""

from __future__ import annotations

import tkinter as tk
from typing import TYPE_CHECKING

from diet_guard import _gatelock_glyphs as g
from diet_guard._gatelock_body_goalrow import build_goal
from diet_guard._gatelock_body_graph import GRAPH_RANGES
from diet_guard._gatelock_body_parts import (
    TOGGLE,
    block,
    button,
    entry,
    font,
    label,
    row,
)
from diet_guard._gatelock_body_vars import BodyWidgets
from diet_guard._gatelock_calendar_types import _MUTED
from diet_guard._gatelock_spacing import MD, SM
from diet_guard._gatelock_ui import BG

if TYPE_CHECKING:
    from collections.abc import Callable

    from diet_guard._gatelock_body_vars import BodyCallbacks, BodyVars

__all__ = ["GRAPH_H", "GRAPH_W", "build_body_frame"]

GRAPH_W = 720
GRAPH_H = 300


def _build_profile(parent: tk.Misc, vars_: BodyVars, cb: BodyCallbacks) -> None:
    line = row(parent)
    label(line, g.BIRTH)
    entry(line, vars_.profile.birth, 11)
    label(line, "cm")
    entry(line, vars_.profile.height, 6)
    sex = vars_.profile.sex
    for value, text in (("m", g.MALE), ("f", g.FEMALE)):
        tk.Radiobutton(line, text=text, value=value, variable=sex, **TOGGLE).pack(
            side="left"
        )
    button(line, g.SAVE, cb.save_profile)
    block(parent, vars_.blocks["summary"])


def _dated_row(
    parent: tk.Misc,
    caption: str,
    vars_pair: tuple[tk.StringVar, tk.StringVar],
    actions: tuple[Callable[[], None], Callable[[], None]],
) -> None:
    line = row(parent)
    label(line, caption)
    entry(line, vars_pair[0], 6)
    label(line, g.CLOCK)
    entry(line, vars_pair[1], 11)
    button(line, g.SAVE, actions[0])
    button(line, g.DELETE, actions[1])


def _build_left(col: tk.Misc, vars_: BodyVars, cb: BodyCallbacks) -> tk.Canvas:
    logs = vars_.logs
    pair = (logs.weight, logs.weight_day)
    _dated_row(col, f"{g.AMOUNT} kg", pair, (cb.save_weight, cb.delete_weight))
    line = row(col)
    for value, text in (("weight", g.AMOUNT), ("fat", "%")):
        tk.Radiobutton(
            line,
            text=text,
            value=value,
            variable=logs.graph,
            command=cb.recalc,
            **TOGGLE,
        ).pack(side="left")
    for text, days in GRAPH_RANGES:
        button(line, text, lambda d=days: cb.set_range(d))
    canvas = tk.Canvas(col, width=GRAPH_W, height=GRAPH_H, bg=BG, highlightthickness=0)
    canvas.pack(anchor="w", pady=(SM, 0))
    tk.Label(col, textvariable=vars_.status, font=font(), bg=BG, fg=_MUTED).pack(
        anchor="w"
    )
    block(col, vars_.blocks["outlook"])
    block(col, vars_.blocks["workouts"])
    return canvas


def _build_right(col: tk.Misc, vars_: BodyVars, cb: BodyCallbacks) -> None:
    for name in ("bmi", "ideal", "bmr", "accuracy"):
        block(col, vars_.blocks[name])
    line = row(col)
    label(line, f"{g.AVERAGE} kcal")
    entry(line, vars_.plan.target, 6)
    # Seven day boxes under dots, the weekend pair larger (no day names).
    for day, (dot, var) in enumerate(zip(g.WEEKDAY_DOTS, vars_.plan.days, strict=True)):
        # Four days a line: one line of seven fields is wider than the screen.
        if day % 4 == 0:
            line = row(col)
        label(line, dot)
        entry(line, var, 5)
    button(line, g.OK, cb.recalc)
    block(col, vars_.blocks["plan"])


def build_body_frame(
    parent: tk.Misc, vars_: BodyVars, cb: BodyCallbacks, *, profile_first: bool
) -> BodyWidgets:
    """Build the whole tab into ``parent``; return what the controller needs."""
    frame = tk.Frame(parent, bg=BG)
    inner = tk.Frame(frame, bg=BG)
    inner.pack(fill="both", expand=True, padx=MD)
    if profile_first:
        _build_profile(inner, vars_, cb)
    activity = build_goal(inner, vars_, cb)
    columns = tk.Frame(inner, bg=BG)
    columns.pack(anchor="w", pady=(MD, 0))
    left = tk.Frame(columns, bg=BG)
    left.pack(side="left", anchor="n", padx=(0, MD))
    right = tk.Frame(columns, bg=BG)
    right.pack(side="left", anchor="n")
    canvas = _build_left(left, vars_, cb)
    _build_right(right, vars_, cb)
    if not profile_first:
        _build_profile(inner, vars_, cb)
    logs = vars_.logs
    pair = (logs.body_fat, logs.fat_day)
    _dated_row(inner, "%", pair, (cb.save_body_fat, cb.delete_body_fat))
    block(inner, vars_.blocks["bodyfat"])
    return BodyWidgets(frame=frame, canvas=canvas, activity_menu=activity)
