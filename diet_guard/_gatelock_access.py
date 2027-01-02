"""WCAG 2.2 AAA defaults of the Tk lock: 44 px targets and a visible focus ring.

Tk draws a black focus ring (unseen on the dark lock) and makes fields and
toggles 20 to 30 px high. The option database sets both for every widget built
after :func:`hold_access`; an explicit argument of a widget still wins.
``tests/test_gate_wcag.py`` measures the built widgets.
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from diet_guard._gatelock_calendar_types import _COLORS

if TYPE_CHECKING:
    import tkinter as tk

__all__ = ["TARGET_PX", "hold_access"]

# WCAG 2.5.5, Target Size (Enhanced).
TARGET_PX = 44
# An Entry has no height option: its border is what makes it 44 px high.
_ENTRY_BORDER = 14
_TOGGLE_PAD = 14
_TEXT_BORDER = 7
# A Listbox row is the line height plus twice this.
_ROW_BORDER = 16


def hold_access(root: tk.Misc) -> None:
    """Set the target sizes and the focus ring for widgets built from now on."""
    # Names of the option database, where capitals count.
    ring = {
        "highlightColor": _COLORS.palette.focus_ring,
        "highlightBackground": _COLORS.palette.bg,
        "highlightThickness": _COLORS.spacing.focus_thickness,
    }
    for cls in ("Button", "Checkbutton", "Radiobutton", "Entry", "Text", "Listbox"):
        for name, value in ring.items():
            root.option_add(f"*{cls}.{name}", value)
    root.option_add("*Entry.borderWidth", _ENTRY_BORDER)
    root.option_add("*Entry.relief", "flat")
    root.option_add("*Text.borderWidth", _TEXT_BORDER)
    root.option_add("*Text.relief", "flat")
    root.option_add("*Checkbutton.padY", _TOGGLE_PAD)
    root.option_add("*Radiobutton.padY", _TOGGLE_PAD)
    root.option_add("*Radiobutton.padX", _TOGGLE_PAD)
    root.option_add("*Checkbutton.padX", _TOGGLE_PAD)
    root.option_add("*Listbox.selectBorderWidth", _ROW_BORDER)
