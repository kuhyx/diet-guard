"""The gate's question after repeated "nothing": not eaten, or not known?

Two buttons under the form on every monitor, there only while asked: standing
buttons would make unlocking a single click. Focus starts on "not known", the
likelier truth (:mod:`._rough` has the numbers).
"""

from __future__ import annotations

import tkinter as tk
from typing import TYPE_CHECKING

from gatelock import ButtonStyle, LockConfig, make_button

from diet_guard import _gatelock_glyphs as g
from diet_guard._estimator import Nutrition
from diet_guard._gatelock_ui import BG
from diet_guard._rough import SKIPPED, UNSURE

if TYPE_CHECKING:  # pragma: no cover - typing only
    from collections.abc import Callable

    from diet_guard._gatelock_groups import GateWidgetsGroup

__all__ = ["NothingChoice", "unknown_amount"]


def unknown_amount(source: str, grams: float = 0.0) -> Nutrition:
    """A zero-calorie :class:`Nutrition` whose ``source`` says what it means."""
    return Nutrition(
        kcal=0.0, protein_g=0.0, carbs_g=0.0, fat_g=0.0, grams=grams, source=source
    )


class NothingChoice:
    """The two buttons, on every monitor, while the question is open."""

    def __init__(
        self,
        widgets: GateWidgetsGroup,
        record: Callable[[str, Nutrition], None],
        get_desc: Callable[[], str],
    ) -> None:
        """Bind to the gate's widgets, its log step and the typed text."""
        self._widgets = widgets
        self._record = record
        self._get_desc = get_desc
        self._rows: list[tk.Frame] = []

    def show(self) -> None:
        """Ask, on every monitor; asking again redraws the question."""
        self.hide()
        for bundle in self._widgets.bundles:
            row = tk.Frame(bundle.status_label.master, bg=BG)
            row.pack()
            self._rows.append(row)
            style = ButtonStyle(variant="secondary", bold=False)
            for source in (SKIPPED, UNSURE):
                button = make_button(
                    row,
                    LockConfig(),
                    g.source_glyph(source),
                    lambda picked=source: self.pick(picked),
                    style,
                )
                button.pack(side="left")
            button.focus_set()

    def hide(self) -> None:
        """Take the question away."""
        for row in self._rows:
            row.destroy()
        self._rows = []

    def pick(self, source: str) -> None:
        """Log the answer for the current slot."""
        description = self._get_desc() or g.source_glyph(source)
        self.hide()
        self._record(description, unknown_amount(source))
