"""The weight graph's overlay (trend, projection, band, marker) and its glyphs."""

from __future__ import annotations

from dataclasses import replace
from datetime import date

import pytest

from diet_guard import _gatelock_glyphs as g
from diet_guard._body_accuracy import Accuracy, FormulaCheck
from diet_guard._body_outlook import Outlook
from diet_guard._body_store import set_profile, set_weight
from diet_guard._body_trend import HORIZON_DAYS, Projection
from diet_guard._body_view import BodyView, build_view
from diet_guard._gatelock_body_glyphs_outlook import (
    TREND,
    accuracy_glyphs,
    outlook_glyphs,
)
from diet_guard._gatelock_body_graph import Axis, GraphBox, draw_weight_graph
from diet_guard._gatelock_body_projection import (
    FAR,
    OFF_TRACK,
    REACHED,
    TARGET,
    Overlay,
    build_overlay,
    draw_overlay,
)
from diet_guard.tests._tk_fakes import FakeCanvas

_TODAY = date(2026, 9, 28)
_TREND = (("2026-09-25", 71.0), ("2026-09-26", 70.5), ("2026-09-27", 70.0))


def _proj(**changes: object) -> Projection:
    base = Projection(
        start_day="2026-09-27",
        start_kg=70.0,
        rate=0.05,
        rate_slow=0.04,
        rate_fast=0.06,
        days=120.0,
        days_slow=160.0,
        days_fast=100.0,
        reached=False,
    )
    return replace(base, **changes)


def _outlook(proj: Projection | None, **changes: object) -> Outlook:
    base = Outlook(
        target_kg=65.0,
        target_default=True,
        trend=_TREND,
        projection=proj,
        reached=False,
        accuracy=None,
        range_days=90,
        fit_points=3,
    )
    return replace(base, **changes)


def _kinds(canvas: FakeCanvas) -> list[str]:
    return [kind for kind, _, _ in canvas.drawn]


def _texts(canvas: FakeCanvas) -> list[str]:
    return [str(kw.get("text")) for kind, _, kw in canvas.drawn if kind == "text"]


class TestBuildOverlay:
    def test_none_and_no_projection(self) -> None:
        assert build_overlay(None, "2026-09-01") is None
        bare = build_overlay(_outlook(None), "2026-09-26")
        assert bare is not None
        assert list(bare.trend) == ["2026-09-26", "2026-09-27"]
        assert bare.values() == [70.5, 70.0]  # target left off: nothing projected
        assert bare.end_after("2026-09-27") == 0.0

    def test_on_track_draws_to_the_date(self) -> None:
        overlay = build_overlay(_outlook(_proj()), "2026-09-25")
        assert overlay is not None
        assert overlay.marker == 120.0
        assert overlay.cue is None
        assert overlay.central[-1][0] == 120.0
        assert overlay.central[-1][1] == pytest.approx(65.0, abs=1.0)
        assert 65.0 in overlay.values()
        assert overlay.end_after("2026-09-27") == 120.0

    @pytest.mark.parametrize(
        ("proj", "cue"),
        [(_proj(reached=True), REACHED), (_proj(days=None), OFF_TRACK)],
    )
    def test_cues_without_a_line(self, proj: Projection, cue: str) -> None:
        overlay = build_overlay(_outlook(proj), "2026-09-25")
        assert overlay is not None
        assert overlay.cue == cue
        assert not overlay.central
        assert (65.0 in overlay.values()) == (cue == REACHED)

    def test_far_stops_at_two_years(self) -> None:
        overlay = build_overlay(_outlook(_proj(days=900.0)), "2026-09-25")
        assert overlay is not None
        assert overlay.cue == FAR
        assert overlay.marker is None
        assert overlay.central[-1][0] == HORIZON_DAYS


class TestDraw:
    def test_graph_with_overlay_draws_every_layer(self) -> None:
        canvas = FakeCanvas()
        box = GraphBox(700, 300)
        log = dict(_TREND)
        overlay = build_overlay(_outlook(_proj()), "2026-09-25")
        draw_weight_graph(canvas, log, box, (52.8, 71.1), overlay)
        kinds = _kinds(canvas)
        assert "polygon" in kinds
        dashed = [kw for kind, _, kw in canvas.drawn if "dash" in kw]
        assert len(dashed) == 3  # target, projection, marker
        texts = _texts(canvas)
        assert "25.01" in texts  # 2026-09-27 + 120 days
        assert texts[-1] == "2027-01-25"

    def test_cue_and_off_axis_target(self) -> None:
        canvas = FakeCanvas()
        box = GraphBox(700, 300)
        log = dict(_TREND)
        overlay = build_overlay(
            _outlook(_proj(days=None), target_kg=40.0), "2026-09-25"
        )
        draw_weight_graph(canvas, log, box, None, overlay)
        assert OFF_TRACK in _texts(canvas)
        assert not [kw for _, _, kw in canvas.drawn if "dash" in kw]

    def test_marker_needs_a_target(self) -> None:
        canvas = FakeCanvas()
        canvas.delete("all")
        axis = Axis(GraphBox(700, 300), date(2026, 9, 25), 10.0, (60.0, 75.0))
        overlay = Overlay(trend={}, target=None, start_day="2026-09-27", marker=3.0)
        draw_overlay(canvas, axis, overlay)
        assert canvas.drawn == []

    def test_one_point_without_overlay_is_centred(self) -> None:
        axis = Axis(GraphBox(700, 300), date(2026, 9, 25), 0.0, (60.0, 75.0))
        assert axis.x("2026-09-25") == GraphBox(700, 300).x(0.5)


@pytest.fixture
def view() -> BodyView:
    set_profile(birth="2000-05-22", height_cm=169.0, sex="m")
    set_weight("2026-09-27", 70.0)
    return build_view(_TODAY)


def _accuracy(weighed: int) -> Accuracy:
    return Accuracy(
        days=24,
        weighed_days=weighed,
        actual_kg=-1.2,
        implied_tdee=2257.4,
        mean_kg=70.5,
        checks=(FormulaCheck("light", 2251.0, -1.2),),
        closest="light",
    )


class TestGlyphs:
    def test_no_weigh_in(self) -> None:
        assert outlook_glyphs(build_view(_TODAY)) == [f"{TREND} {g.NO_VALUE} kg"]

    def test_outlook_cases(self, view: BodyView) -> None:
        assert outlook_glyphs(view) == [
            f"{TARGET} 65 kg {g.IDEAL}",
            f"{TREND} 70 kg",
            f"{g.AMOUNT} {g.TIMES}1 < 3",
        ]
        on_track = outlook_glyphs(replace(view, outlook=_outlook(_proj())))
        assert on_track[2] == f"-0.35 kg/{g.SPAN['week']}  (-0.42{g.DASH}-0.28)"
        assert on_track[3] == f"→ 25.01.2027  (05.01.2027{g.DASH}06.03.2027)"
        edges = _proj(days_slow=None, days_fast=800.0)
        assert outlook_glyphs(replace(view, outlook=_outlook(edges)))[3].endswith(
            f"({FAR}{g.DASH}{g.INFINITE})"
        )

    @pytest.mark.parametrize(
        ("proj", "last"),
        [
            (_proj(reached=True), REACHED),
            (_proj(days=None), OFF_TRACK),
            (_proj(days=800.0), f"→ {FAR}"),
        ],
    )
    def test_prediction_cues(self, view: BodyView, proj: Projection, last: str) -> None:
        assert outlook_glyphs(replace(view, outlook=_outlook(proj)))[-1] == last

    def test_typed_target_and_no_target(self, view: BodyView) -> None:
        typed = _outlook(_proj(), target_default=False)
        assert outlook_glyphs(replace(view, outlook=typed))[0].endswith(g.EDIT)
        none = _outlook(None, target_kg=None)
        assert outlook_glyphs(replace(view, outlook=none)) == [f"{TREND} 70 kg"]

    def test_accuracy_block(self, view: BodyView) -> None:
        assert accuracy_glyphs(view) == [f"{g.CLOCK} {g.EMPTY}"]
        assert view.numbers is not None
        shown = replace(
            view,
            outlook=_outlook(None, accuracy=_accuracy(20)),
            numbers=replace(view.numbers, calibrated=2233.4),
        )
        lines = accuracy_glyphs(shown)
        assert lines[0] == f"{g.CLOCK} 28  {g.FOOD} 24  {g.AMOUNT} 20"
        assert lines[1] == f"{TREND} -1.2 kg   = 2257 kcal"
        assert lines[2].endswith(f"-1.2 kg {g.OK}")
        assert lines[3] == "◈ 2233 kcal"
        few = replace(view, outlook=_outlook(None, accuracy=_accuracy(3)))
        assert accuracy_glyphs(few)[-1] == f"◈ {g.EMPTY}  3/14"
