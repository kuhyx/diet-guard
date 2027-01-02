"""WCAG 2.2 AAA of the Tk lock, measured on real widgets on an X server of its own.

Text contrast (1.4.6), 44 px targets (2.5.5), every control a tab stop (2.1.1)
and a focus ring that can be seen (2.4.13).
"""

from __future__ import annotations

import os
import tkinter as tk
from tkinter import ttk
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

import pytest

from diet_guard._gatelock_access import TARGET_PX
from diet_guard._gatelock_body_parts import Cycle
from diet_guard._gatelock_body_vars import BodyCallbacks, BodyVars
from diet_guard._gatelock_body_widgets import build_body_frame
from diet_guard._gatelock_calendar_types import (
    _COLORS,
    CalendarCallbacks,
    make_calendar_vars,
)
from diet_guard._gatelock_calendar_ui import _style_notebook
from diet_guard._gatelock_calendar_widgets import build_calendar_frame
from diet_guard._gatelock_layout import build_layout
from diet_guard.tests._gate_layout_probe import _make_vars

if TYPE_CHECKING:
    from collections.abc import Iterator

    from pytest_xvfb import Xvfb

# The width of the smallest panel the lock runs on.
_SCREEN_PX = 1366
_CONTROLS = ("Button", "Checkbutton", "Radiobutton", "Entry", "Text", "Listbox")


def _luminance(root: tk.Misc, colour: str) -> float:
    parts = [channel / 65535 for channel in root.winfo_rgb(colour)]
    linear = [
        c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in parts
    ]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def _contrast(root: tk.Misc, one: str, two: str) -> float:
    low, high = sorted((_luminance(root, one), _luminance(root, two)))
    return (high + 0.05) / (low + 0.05)


def _tree(widget: tk.Misc) -> Iterator[tk.Misc]:
    yield widget
    for child in widget.winfo_children():
        yield from _tree(child)


@pytest.fixture
def lock(xvfb: Xvfb | None) -> Iterator[tk.Tk]:
    """All three tabs of the lock, built as the lock builds them."""
    # The guard of test_gatelock_logo: no Xvfb means no test, not a window on :0.
    if xvfb is None:
        pytest.skip("no Xvfb")
    assert os.environ["DISPLAY"] == f":{xvfb.display}"
    root = tk.Tk()
    try:
        _style_notebook(root)
        notebook = ttk.Notebook(root)
        notebook.pack()
        nothing = MagicMock()
        calls = BodyCallbacks(*[nothing] * 9)
        tabs = (
            build_layout(
                notebook, _make_vars(populated=True), nothing, demo_mode=True
            ).frame,
            build_calendar_frame(
                notebook, make_calendar_vars(root), CalendarCallbacks(*[nothing] * 4)
            ).frame,
            build_body_frame(notebook, BodyVars(), calls, profile_first=True).frame,
        )
        for frame in tabs:
            notebook.add(frame, text="x")
        root.update_idletasks()
        yield root
    finally:
        root.destroy()


def _controls(root: tk.Misc) -> list[tk.Widget]:
    return [w for w in _tree(root) if w.winfo_class() in _CONTROLS]


def test_every_control_is_44_px(lock: tk.Tk) -> None:
    small = []
    for widget in _controls(lock):
        height = widget.winfo_reqheight()
        if isinstance(widget, tk.Listbox):
            # Its targets are the rows.
            widget.insert("end", "x")
            widget.update_idletasks()
            box = widget.bbox(0)
            border = int(str(widget.cget("selectborderwidth")))
            height = (box[3] if box else 0) + 2 * border
        if min(height, widget.winfo_reqwidth()) < TARGET_PX:
            small.append((str(widget), height, widget.winfo_reqwidth()))
    assert not small


def test_every_control_is_a_tab_stop_with_a_ring(lock: tk.Tk) -> None:
    bad = []
    for widget in _controls(lock):
        ring = str(widget.cget("highlightcolor"))
        if str(widget.cget("takefocus")) == "0":
            bad.append((str(widget), "no tab stop"))
        if int(str(widget.cget("highlightthickness"))) < 2:
            bad.append((str(widget), "no ring"))
        if _contrast(lock, ring, _COLORS.palette.bg) < 3:
            bad.append((str(widget), "faint ring", ring))
    assert not bad
    assert not [w for w in _tree(lock) if w.winfo_class() == "Menubutton"]


def test_ttk_spinboxes_and_tabs_are_44_px(lock: tk.Tk) -> None:
    spins = [w for w in _tree(lock) if w.winfo_class() == "TSpinbox"]
    assert spins
    assert min(w.winfo_reqheight() for w in spins) >= TARGET_PX
    notebook = next(w for w in _tree(lock) if w.winfo_class() == "TNotebook")
    notebook.update()
    # The strip is what the notebook adds above its highest page.
    pages = max(lock.nametowidget(t).winfo_reqheight() for t in notebook.tabs())
    assert notebook.winfo_reqheight() - pages >= TARGET_PX


def test_no_tab_is_wider_than_the_screen(lock: tk.Tk) -> None:
    notebook = next(w for w in _tree(lock) if w.winfo_class() == "TNotebook")
    for tab in notebook.tabs():
        assert lock.nametowidget(tab).winfo_reqwidth() <= _SCREEN_PX


def test_text_has_7_to_1(lock: tk.Tk) -> None:
    faint = []
    for widget in _tree(lock):
        keys = widget.keys()
        if "fg" not in keys or "bg" not in keys:
            continue
        pairs = [("fg", "bg")]
        if "readonlybackground" in keys and str(widget.cget("state")) == "readonly":
            pairs = [("fg", "readonlybackground")]
        if "activeforeground" in keys:
            pairs.append(("activeforeground", "activebackground"))
        if "selectforeground" in keys:
            pairs.append(("selectforeground", "selectbackground"))
        for fg, bg in pairs:
            ratio = _contrast(lock, str(widget.cget(fg)), str(widget.cget(bg)))
            if ratio < 7:
                faint.append(
                    (
                        str(widget),
                        fg,
                        str(widget.cget(fg)),
                        str(widget.cget(bg)),
                        str(widget.cget("text")) if "text" in keys else "",
                        round(ratio, 2),
                    )
                )
    style = ttk.Style(lock)
    for state in (["selected"], ["!selected"]):
        fg = style.lookup("TNotebook.Tab", "foreground", state)
        bg = style.lookup("TNotebook.Tab", "background", state)
        assert _contrast(lock, str(fg), str(bg)) >= 7
    assert _contrast(lock, _COLORS.palette.muted, _COLORS.palette.bg) >= 7
    assert not faint


def test_cycle_takes_the_next_offered_choice(lock: tk.Tk) -> None:
    changed = MagicMock()
    var = tk.StringVar(lock, value="?")
    cycle = Cycle(lock, var, ["a", "b", "c"], MagicMock(goal_changed=changed))
    cycle.advance()
    assert var.get() == "a"
    cycle.enable(1, enabled=False)
    cycle.button.invoke()
    assert var.get() == "c"
    cycle.enable(1, enabled=True)
    cycle.advance()
    cycle.advance()
    assert var.get() == "b"
    assert changed.call_count == 4
    cycle.disabled.update(cycle.values)
    cycle.advance()
    assert var.get() == "b"
