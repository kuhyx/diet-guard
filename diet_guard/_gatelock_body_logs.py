"""The Body tab's weight and body-fat handlers (save, reject, delete).

Split from :mod:`diet_guard._gatelock_body` for the 250-line cap: a mixin
over the tab's ``vars`` and its ``_saved`` hook (store, publish, redraw).
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from diet_guard import _gatelock_glyphs as g
from diet_guard._body_fat_store import MAX_BODY_FAT, MIN_BODY_FAT, set_body_fat
from diet_guard._body_store import MAX_KG, MIN_KG, newest_weight, set_weight
from diet_guard._gatelock_body_input import parse_day, parse_float
from diet_guard._phone_weight import update_weight

if TYPE_CHECKING:
    from diet_guard._gatelock_body_vars import BodyVars

__all__ = ["DAY_SHAPE", "BodyLogActions"]

# The day field's expected shape, shown when it does not parse.
DAY_SHAPE = "0000-00-00"
_DAY_HINT = f"{g.ERROR} {g.DELETE} {DAY_SHAPE}"


class BodyLogActions:
    """Weigh-in and body-fat buttons; the host provides ``vars``/``_saved``."""

    vars: BodyVars

    def _saved(self, message: str) -> None:
        raise NotImplementedError

    def save_weight(self) -> None:
        """Validate and store the typed weigh-in."""
        kg = parse_float(self.vars.logs.weight.get())
        day = parse_day(self.vars.logs.weight_day.get())
        if kg is None or day is None or not MIN_KG <= kg <= MAX_KG:
            self.vars.status.set(
                f"{g.ERROR} {MIN_KG:g}{g.DASH}{MAX_KG:g} kg  {DAY_SHAPE}"
            )
            return
        self._store_weight(day, kg)
        # A new newest weigh-in moves the @ weight, as on a fresh open.
        newest = newest_weight()
        if newest is not None and newest[0] == day:
            self.vars.goal.at_kg.set(f"{kg:g}")
        self._saved(f"{g.OK} {kg:g} kg  {day}")

    def delete_weight(self) -> None:
        """Delete the weigh-in for the typed day."""
        day = parse_day(self.vars.logs.weight_day.get())
        if day is None:
            self.vars.status.set(_DAY_HINT)
            return
        self._store_weight(day, None)
        self._saved(f"{g.DELETE} {day}")

    @staticmethod
    def _store_weight(day: str, kg: float | None) -> None:
        set_weight(day, kg)
        newest = newest_weight()
        if newest is not None and day >= newest[0]:
            update_weight(newest[1])

    def save_body_fat(self) -> None:
        """Validate and store the typed body-fat reading."""
        pct = parse_float(self.vars.logs.body_fat.get())
        day = parse_day(self.vars.logs.fat_day.get())
        if pct is None or day is None or not MIN_BODY_FAT <= pct <= MAX_BODY_FAT:
            limits = f"{MIN_BODY_FAT:g}{g.DASH}{MAX_BODY_FAT:g}%"
            self.vars.status.set(f"{g.ERROR} {limits}  {DAY_SHAPE}")
            return
        set_body_fat(day, pct)
        self._saved(f"{g.OK} {pct:g}%  {day}")

    def delete_body_fat(self) -> None:
        """Delete the body-fat reading for the typed day."""
        day = parse_day(self.vars.logs.fat_day.get())
        if day is None:
            self.vars.status.set(_DAY_HINT)
            return
        set_body_fat(day, None)
        self._saved(f"{g.DELETE} {day}")
