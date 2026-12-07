"""The gate's Body tab: calorie goal, weight/body-fat logs + graph, BMI.

A self-contained component, not another link in ``MealGate``'s class chain:
that chain sits at pylint's max-parents cap (see the ``_gatelock_calendar``
notes), and the tab shares no state with the meal form. ``_build_tabs``
constructs one :class:`BodyTab` per monitor; it keeps itself alive through
the Tk callbacks it registers.

Everything shown is informational -- no button here writes the budget. Saving
a weight, body fat, the profile or the goal writes the Body document
(and ``w``, when the weight is the newest), then publishes on a background
thread so a slow network can never freeze a lock screen.
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from gatelock import ScrollableSurface

from diet_guard import _gatelock_glyphs as g
from diet_guard._body_energy import ACTIVITY_CHOICES, CALIBRATED
from diet_guard._body_outlook import DEFAULT_RANGE_DAYS
from diet_guard._body_prefs import (
    saved_goal,
    saved_target_kg,
    set_goal,
    set_target_kg,
)
from diet_guard._body_store import MAX_KG, MIN_KG, set_profile
from diet_guard._body_view import BodyView, budget_or_default, build_view
from diet_guard._daystatus import day_total_kcal
from diet_guard._gatelock_body_glyphs import (
    CALIBRATED_GLYPH,
    activity_glyphs,
    bmi_glyphs,
    bmr_glyphs,
    bodyfat_glyphs,
    ideal_glyphs,
    plan_glyphs,
    profile_glyphs,
    target_glyphs,
)
from diet_guard._gatelock_body_glyphs_outlook import accuracy_glyphs, outlook_glyphs
from diet_guard._gatelock_body_goalrow import AUTO
from diet_guard._gatelock_body_graph import GraphBox, draw_weight_graph, in_range
from diet_guard._gatelock_body_input import (
    HEIGHT_CM,
    at_weight,
    goal_choice,
    load_goal,
    parse_day,
    parse_float,
    parse_kg,
)
from diet_guard._gatelock_body_logs import BodyLogActions
from diet_guard._gatelock_body_projection import REACHED, TARGET, build_overlay
from diet_guard._gatelock_body_vars import BodyCallbacks, BodyVars
from diet_guard._gatelock_body_widgets import GRAPH_H, GRAPH_W, build_body_frame
from diet_guard._gatelock_calendar_types import _COLORS
from diet_guard._state import load_log, now_local
from diet_guard._sync_events import publish_after_log_detached
from diet_guard._week_plan import plan_week

if TYPE_CHECKING:
    from datetime import date
    import tkinter as tk

    from diet_guard._body_energy import Goal, Target
    from diet_guard._week_plan import WeekPlan

__all__ = ["BodyTab", "answer_text"]

_CALIBRATED_INDEX = ACTIVITY_CHOICES.index(CALIBRATED)


def answer_text(target: Target | None, goal: Goal) -> str:
    """``→ 2019 kcal``, led by the target-reached cue or the auto rate."""
    if target is None or target.kcal is None:
        return f"{CALIBRATED_GLYPH} {g.EMPTY}" if goal.activity == CALIBRATED else ""
    lead = ""
    if target.maintained:
        lead = f"{REACHED}  "
    elif goal.auto and goal.direction == "lose":
        lead = f"{AUTO} {target.amount:g}  "
    return f"{lead}→ {target.kcal} kcal"


class BodyTab(BodyLogActions):
    """One monitor's Body tab."""

    def __init__(self, notebook: tk.Misc) -> None:
        """Build the tab into ``notebook`` and render it once."""
        self._budget = budget_or_default()
        self._days: int | None = DEFAULT_RANGE_DAYS
        self._goal = saved_goal()
        self.vars = BodyVars()
        callbacks = BodyCallbacks(
            save_profile=self.save_profile,
            save_weight=self.save_weight,
            delete_weight=self.delete_weight,
            save_body_fat=self.save_body_fat,
            delete_body_fat=self.delete_body_fat,
            goal_changed=self.goal_changed,
            save_target=self.save_target,
            set_range=self.set_range,
            recalc=self.refresh,
        )
        view = build_view(now_local().date())
        surface = ScrollableSurface(notebook, _COLORS)
        widgets = build_body_frame(
            surface.content,
            self.vars,
            callbacks,
            profile_first=not view.profile.complete,
        )
        widgets.frame.pack(fill="both", expand=True)
        surface.finalize()
        self.container = surface.container
        self._canvas = widgets.canvas
        self._activity_menu = widgets.activity_menu
        self._load_inputs(view)
        self.refresh()

    def _load_inputs(self, view: BodyView) -> None:
        """Seed the input fields and table choice from what is stored."""
        prof, logs = self.vars.profile, self.vars.logs
        prof.birth.set(view.profile.birth or "")
        height = view.profile.height_cm
        prof.height.set(f"{height:g}" if height else "")
        prof.sex.set(view.profile.sex or "")
        today = now_local().date().isoformat()
        logs.weight_day.set(today)
        logs.fat_day.set(today)
        self.vars.plan.target.set(str(self._budget))
        load_goal(self.vars.goal, self._goal)
        # The @ weight starts at the newest weigh-in on every open (not saved).
        self.vars.goal.at_kg.set("" if view.weight is None else f"{view.weight:g}")
        typed = saved_target_kg()
        self.vars.goal.target.set("" if typed is None else f"{typed:g}")

    def refresh(self) -> None:
        """Recompute every block and redraw the graph from local state."""
        today = now_local().date()
        at_kg = at_weight(self.vars.goal)
        view = build_view(today, self._goal, at_kg=at_kg, days=self._days)
        target = None if view.numbers is None else view.numbers.target
        self.vars.goal.answer.set(answer_text(target, self._goal))
        acc = None if view.outlook is None else view.outlook.accuracy
        state = "normal" if acc is not None and acc.calibrated_ok else "disabled"
        self._activity_menu["menu"].entryconfigure(_CALIBRATED_INDEX, state=state)
        texts = {
            "summary": profile_glyphs(view, today),
            "table": target_glyphs(view),
            "bodyfat": bodyfat_glyphs(view),
            "bmi": bmi_glyphs(view),
            "ideal": ideal_glyphs(view),
            "bmr": bmr_glyphs(view),
            "workouts": activity_glyphs(view),
            "plan": plan_glyphs(self._plan(today)),
            "outlook": outlook_glyphs(view),
            "accuracy": accuracy_glyphs(view),
        }
        for name, lines in texts.items():
            self.vars.blocks[name].set("\n".join(lines))
        self._draw(view, today)

    def _plan(self, today: date) -> WeekPlan:
        log = load_log()
        typed = {
            index: int(value)
            for index, var in enumerate(self.vars.plan.days)
            if (value := parse_float(var.get())) is not None
        }
        target = parse_float(self.vars.plan.target.get())
        return plan_week(
            today,
            int(target) if target else self._budget,
            {day: day_total_kcal(log, day) for day in log},
            typed,
        )

    def _draw(self, view: BodyView, today: date) -> None:
        fat = self.vars.logs.graph.get() == "fat"
        values = view.body_fats if fat else view.weights
        healthy = None if fat or view.numbers is None else view.numbers.healthy
        shown = in_range(values, today, self._days)
        overlay = None
        if not fat and shown:
            overlay = build_overlay(view.outlook, min(shown))
        box = GraphBox(GRAPH_W, GRAPH_H)
        draw_weight_graph(self._canvas, shown, box, healthy, overlay)

    def set_range(self, days: int | None) -> None:
        """Show the last ``days`` days of the graph (None = all)."""
        self._days = days
        self.refresh()

    def _saved(self, message: str) -> None:
        self.vars.status.set(message)
        # Saved here, but the publish failed: the reason goes to the log only.
        publish_after_log_detached(
            lambda _why: self.vars.status.set(f"{g.OK}   {g.ERROR} {g.SYNC}")
        )
        self.refresh()

    def goal_changed(self) -> None:
        """Re-answer and remember (synced) the goal the pickers now show."""
        self._goal = goal_choice(self.vars.goal, self._goal)
        load_goal(self.vars.goal, self._goal)
        set_goal(self._goal)
        self._saved(g.OK)

    def save_target(self) -> None:
        """Store (synced) the typed target weight; empty = the ideal default."""
        text = self.vars.goal.target.get().strip()
        kg = parse_kg(text)
        if text and kg is None:
            self.vars.status.set(f"{g.ERROR} {MIN_KG:g}{g.DASH}{MAX_KG:g} kg")
            return
        set_target_kg(kg)
        self._saved(f"{g.OK} {TARGET} {g.NO_VALUE if kg is None else f'{kg:g} kg'}")

    def save_profile(self) -> None:
        """Validate and store birth date, height and sex."""
        prof = self.vars.profile
        birth, height = parse_day(prof.birth.get()), parse_float(prof.height.get())
        sex = prof.sex.get()
        if (
            birth is None
            or height is None
            or not HEIGHT_CM[0] <= height <= HEIGHT_CM[1]
            or sex not in {"m", "f"}
        ):
            self.vars.status.set(f"{g.ERROR} {g.BIRTH}  cm  {g.MALE}{g.FEMALE}")
            return
        set_profile(birth=birth, height_cm=height, sex=sex)
        self._saved(g.OK)
