"""Small widget builders shared by the Body tab's rows.

Split from :mod:`diet_guard._gatelock_body_widgets` for the 250-line cap, so
the goal row (:mod:`diet_guard._gatelock_body_goalrow`) and the rest of the
tab build their labels, entries and buttons the same way.

.. note::
   Builds ``tkinter`` widgets, so it **must** appear in
   ``diet_guard.tests._gate_fixtures._GATE_TK_MODULES``.
"""

from __future__ import annotations

import tkinter as tk
from typing import TYPE_CHECKING

from gatelock import ButtonStyle, make_button

from diet_guard._gatelock_calendar_types import _ACCENT, _COLORS, _FIELD_BG
from diet_guard._gatelock_spacing import SM, XS
from diet_guard._gatelock_typography import BODY, LABEL, SUBTITLE
from diet_guard._gatelock_ui import BG, FG

if TYPE_CHECKING:
    from collections.abc import Callable

    from diet_guard._gatelock_body_vars import BodyCallbacks

__all__ = [
    "MONO",
    "TOGGLE",
    "block",
    "button",
    "entry",
    "font",
    "label",
    "menu",
    "row",
]

MONO = ("Courier", LABEL)
_SECONDARY = ButtonStyle(variant="secondary", bold=False)
TOGGLE = {"bg": BG, "fg": FG, "selectcolor": _FIELD_BG, "activebackground": BG}


def font(size: int = LABEL) -> tuple[str, int]:
    """The gate's font family at ``size``."""
    return (_COLORS.typography.font_family, size)


def label(parent: tk.Misc, text: str, size: int = LABEL) -> None:
    """A plain label packed left."""
    tk.Label(parent, text=text, font=font(size), bg=BG, fg=FG).pack(
        side="left", padx=(0, XS)
    )


def entry(parent: tk.Misc, var: tk.StringVar, width: int, size: int = BODY) -> None:
    """A text entry bound to ``var``, packed left."""
    tk.Entry(
        parent,
        textvariable=var,
        width=width,
        font=font(size),
        bg=_FIELD_BG,
        fg=FG,
        insertbackground=FG,
    ).pack(side="left", padx=(0, SM))


def row(parent: tk.Misc) -> tk.Frame:
    """A left-aligned horizontal row."""
    frame = tk.Frame(parent, bg=BG)
    frame.pack(anchor="w", pady=(XS, XS))
    return frame


def block(parent: tk.Misc, var: tk.StringVar) -> None:
    """A monospace read-only text panel showing ``var``."""
    tk.Label(
        parent, textvariable=var, font=MONO, bg=BG, fg=FG, justify="left", anchor="w"
    ).pack(anchor="w", pady=(SM, 0))


def button(parent: tk.Misc, text: str, command: Callable[[], None]) -> None:
    """A secondary button packed left."""
    make_button(parent, _COLORS, text, command, _SECONDARY).pack(
        side="left", padx=(0, SM)
    )


def menu(
    parent: tk.Misc, var: tk.StringVar, values: list[str], cb: BodyCallbacks
) -> tk.OptionMenu:
    """A drop-down that re-answers the goal whenever a value is picked."""
    widget = tk.OptionMenu(parent, var, *values, command=lambda _v: cb.goal_changed())
    widget.config(font=font(SUBTITLE), bg=_FIELD_BG, fg=_ACCENT, highlightthickness=0)
    widget.pack(side="left", padx=(0, XS))
    return widget
