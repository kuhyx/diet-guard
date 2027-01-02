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
    "Cycle",
    "block",
    "button",
    "entry",
    "font",
    "label",
    "row",
]

MONO = ("Courier", LABEL)
_SECONDARY = ButtonStyle(variant="secondary", bold=False)
TOGGLE = {
    "bg": BG,
    "fg": FG,
    "selectcolor": _FIELD_BG,
    "activebackground": BG,
    "activeforeground": FG,
}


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


class Cycle:
    """A button that holds one choice and takes the next one on each press.

    Not a ``tk.OptionMenu``: that one is no tab stop, its entries are 20 px
    high, and its posted menu steals the grab of the lock.
    """

    def __init__(
        self,
        parent: tk.Misc,
        var: tk.StringVar,
        values: list[str],
        cb: BodyCallbacks,
    ) -> None:
        """Pack the button, which shows ``var``, to the left."""
        self.values = values
        self.disabled: set[str] = set()
        self._var = var
        self._changed = cb.goal_changed
        self.button = make_button(parent, _COLORS, "", self.advance, _SECONDARY)
        self.button.config(textvariable=var)
        self.button.pack(side="left", padx=(0, XS))

    def advance(self) -> None:
        """Take the next choice that is not disabled."""
        now = self._var.get()
        start = self.values.index(now) if now in self.values else -1
        for step in range(1, len(self.values) + 1):
            value = self.values[(start + step) % len(self.values)]
            if value not in self.disabled:
                self._var.set(value)
                self._changed()
                return

    def enable(self, index: int, *, enabled: bool) -> None:
        """Offer or withhold the choice at ``index``."""
        if enabled:
            self.disabled.discard(self.values[index])
        else:
            self.disabled.add(self.values[index])
