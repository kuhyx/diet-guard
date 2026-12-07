"""The weight graph's prediction overlay: trend, projection, band, target.

Built from a view's :class:`~diet_guard._body_outlook.Outlook` (fitted on the
graph's selected range) by the pure :func:`build_overlay`, then drawn over
the weigh-ins by :func:`draw_overlay`:

* the smoothed trend as a solid line;
* the target weight as a dashed horizontal line;
* the projection from the last weigh-in as a dashed line, the 95 % band as a
  shaded area, and a marker with the predicted date (``dd.mm``);
* a cue instead when there is no date: target reached (``⊙ ✓``), not on
  track (``⊙ ∞``), or more than two years out (``> 2 y``, drawn to then).

.. note::
   Imports ``tkinter`` for types only; it never builds widgets, so it is not
   in ``_GATE_TK_MODULES``.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta
import math
from typing import TYPE_CHECKING

from diet_guard._body_trend import HORIZON_DAYS, weight_at
from diet_guard._gatelock_calendar_types import _ACCENT, _COLORS
from diet_guard._gatelock_glyphs import INFINITE, OK
from diet_guard._gatelock_typography import LABEL

if TYPE_CHECKING:
    import tkinter as tk

    from diet_guard._body_outlook import Outlook
    from diet_guard._gatelock_body_graph import Axis

__all__ = [
    "FAR",
    "OFF_TRACK",
    "REACHED",
    "TARGET",
    "Overlay",
    "build_overlay",
    "draw_overlay",
]

TARGET = "⊙"
REACHED = f"{TARGET} {OK}"
OFF_TRACK = f"{TARGET} {INFINITE}"
FAR = "> 2 y"
# Points per projected curve; the curves are smooth, so few are enough.
_SAMPLES = 48
_BAND_FILL = "#3b5683"
_TARGET_LINE = "#e0a33a"
_DASH = (6, 4)
_TREND_W = 3

Curve = tuple[tuple[float, float], ...]


@dataclass(frozen=True)
class Overlay:
    """What to draw over the weigh-ins.

    Attributes:
        trend: Smoothed trend per day, within the shown range.
        target: The target weight, or None.
        start_day: The projection's day 0 (the last weigh-in).
        central: ``(days after start_day, kg)`` along the central estimate;
            empty when nothing is projected.
        slow: Same along the band's slow edge.
        fast: Same along the band's fast edge.
        marker: Days after ``start_day`` the target is met, or None.
        cue: Text shown instead of (or next to) the projection, or None.
    """

    trend: dict[str, float]
    target: float | None
    start_day: str
    central: Curve = ()
    slow: Curve = ()
    fast: Curve = ()
    marker: float | None = None
    cue: str | None = None

    def values(self) -> list[float]:
        """Every kg the axis must hold (the target only when projected to)."""
        out = list(self.trend.values())
        for curve in (self.central, self.slow, self.fast):
            out.extend(kg for _, kg in curve)
        if self.target is not None and (self.central or self.cue == REACHED):
            out.append(self.target)
        return out

    def end_after(self, last_day: str) -> float:
        """Whole days the axis runs past ``last_day`` to fit the projection."""
        if not self.central:
            return 0.0
        lead = (date.fromisoformat(self.start_day) - date.fromisoformat(last_day)).days
        return float(max(math.ceil(lead + self.central[-1][0]), 0))


def _curve(start_kg: float, rate: float, end: float) -> Curve:
    return tuple(
        (end * i / _SAMPLES, weight_at(start_kg, rate, end * i / _SAMPLES))
        for i in range(_SAMPLES + 1)
    )


def build_overlay(outlook: Outlook | None, first_day: str) -> Overlay | None:
    """The overlay for a graph whose first shown weigh-in is ``first_day``."""
    if outlook is None:
        return None
    trend = {day: kg for day, kg in outlook.trend if day >= first_day}
    proj, target = outlook.projection, outlook.target_kg
    if proj is None or target is None:
        return Overlay(trend=trend, target=target, start_day=first_day)
    end, cue, marker = None, None, None
    if proj.reached:
        cue = REACHED
    elif proj.days is None:
        cue = OFF_TRACK
    elif proj.days > HORIZON_DAYS:
        end, cue = float(HORIZON_DAYS), FAR
    else:
        end = marker = proj.days
    if end is None:
        return Overlay(trend, target, proj.start_day, cue=cue)
    return Overlay(
        trend=trend,
        target=target,
        start_day=proj.start_day,
        central=_curve(proj.start_kg, proj.rate, end),
        slow=_curve(proj.start_kg, proj.rate_slow, end),
        fast=_curve(proj.start_kg, proj.rate_fast, end),
        marker=marker,
        cue=cue,
    )


def _points(axis: Axis, start: str, curve: Curve) -> list[float]:
    return [c for off, kg in curve for c in (axis.x(start, off), axis.y(kg))]


def _draw_target(canvas: tk.Canvas, axis: Axis, target: float) -> None:
    low, high = axis.span
    if not low <= target <= high:
        return
    y = axis.y(target)
    box = axis.box
    canvas.create_line(box.x(0), y, box.x(1), y, fill=_TARGET_LINE, dash=_DASH, width=1)


def _draw_marker(canvas: tk.Canvas, axis: Axis, overlay: Overlay) -> None:
    if overlay.marker is None or overlay.target is None:
        return
    x = axis.x(overlay.start_day, overlay.marker)
    y = axis.y(overlay.target)
    bottom = axis.box.y(0)
    canvas.create_line(x, y, x, bottom, fill=_TARGET_LINE, dash=_DASH)
    canvas.create_oval(x - 4, y - 4, x + 4, y + 4, fill=_TARGET_LINE, outline="")
    when = date.fromisoformat(overlay.start_day) + timedelta(
        days=math.ceil(overlay.marker)
    )
    canvas.create_text(
        x - 6,
        y - 6,
        text=when.strftime("%d.%m"),
        anchor="se",
        fill=_TARGET_LINE,
        font=(_COLORS.typography.font_family, LABEL, "bold"),
    )


def draw_overlay(canvas: tk.Canvas, axis: Axis, overlay: Overlay) -> None:
    """Band, target line, trend, dashed projection, date marker and cue."""
    start = overlay.start_day
    if overlay.fast:
        band = _points(axis, start, overlay.fast)
        band += _points(axis, start, overlay.slow[::-1])
        canvas.create_polygon(*band, fill=_BAND_FILL, outline="")
    if overlay.target is not None:
        _draw_target(canvas, axis, overlay.target)
    trend = sorted(overlay.trend.items())
    if len(trend) > 1:
        coords = [c for day, kg in trend for c in (axis.x(day), axis.y(kg))]
        canvas.create_line(*coords, fill=_ACCENT, width=_TREND_W)
    if overlay.central:
        canvas.create_line(
            *_points(axis, start, overlay.central),
            fill=_ACCENT,
            dash=_DASH,
            width=2,
        )
    _draw_marker(canvas, axis, overlay)
    if overlay.cue is not None:
        box = axis.box
        canvas.create_text(
            box.x(0) + 6,
            box.top + 4,
            text=overlay.cue,
            anchor="nw",
            fill=_TARGET_LINE,
            font=(_COLORS.typography.font_family, LABEL, "bold"),
        )
