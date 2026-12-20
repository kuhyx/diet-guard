"""Meal plans: the store, the ``meal-plan`` command and the sync step."""

from __future__ import annotations

import json
from typing import TYPE_CHECKING, cast
from unittest.mock import patch

from crdt_sync import Hlc, Record
import pytest

from diet_guard import _meal_plans
from diet_guard._cli import main
from diet_guard._meal_plans import (
    delete_meal_plan,
    read_meal_plans,
    save_meal_plan,
    visible_plans,
)
from diet_guard._sync_meal_plans import sync_meal_plans
from diet_guard.sync_merge._meal_plans import (
    log_to_meal_plans,
    meal_plans_to_log,
    parse_remote_meal_plans,
)
from diet_guard.tests._sync_fakes import DictStore

if TYPE_CHECKING:
    from pathlib import Path

_PEER = "diet-guard-sync/devices-e2e/peer/meal_plans.json"


def _primary(store: DictStore) -> object:
    return patch(
        "diet_guard._sync_meal_plans._primary_only_text",
        lambda _client, path: store.get_file_text(path),
    )


def _save(plan_id: str = "2026-12-20", **kw: str) -> None:
    fields = {"title": "Delio", "from": "2026-12-20", "to": "2026-12-28"}
    save_meal_plan(plan_id, {**fields, "text": "# Delio\n| a |", "junk": 1, **kw})


def test_missing_corrupt_and_odd_files_read_empty() -> None:
    assert read_meal_plans() == {}
    _meal_plans.MEAL_PLANS_FILE.write_text("{not json")
    assert read_meal_plans() == {}
    _meal_plans.MEAL_PLANS_FILE.write_text("[1]")
    assert read_meal_plans() == {}
    _meal_plans.MEAL_PLANS_FILE.write_text('{"a": 1, "b": {"title": "x"}}')
    assert read_meal_plans() == {"b": {"title": "x"}}


def test_save_list_delete() -> None:
    _save()
    _save("2026-11-01", **{"from": "2026-11-01", "to": "2026-11-02"})
    assert [pid for pid, _ in visible_plans()] == ["2026-12-20", "2026-11-01"]
    assert read_meal_plans()["2026-12-20"]["t"]
    assert "junk" not in read_meal_plans()["2026-12-20"]
    assert delete_meal_plan("2026-12-20")
    assert not delete_meal_plan("2026-12-20")
    assert not delete_meal_plan("nope")
    assert [pid for pid, _ in visible_plans()] == ["2026-11-01"]


def test_wire_round_trip_keeps_plans_and_tombstones() -> None:
    _save()
    raw = json.loads(_meal_plans.MEAL_PLANS_FILE.read_text()) | {"x": {"deleted": True}}
    _meal_plans.MEAL_PLANS_FILE.write_text(json.dumps(raw | {"y": 3}))
    log = meal_plans_to_log({**read_meal_plans(), "y": 3})
    assert set(log) == {"2026-12-20", "x"}
    text = json.dumps({k: r.to_dict() for k, r in log.items()})
    back = log_to_meal_plans(parse_remote_meal_plans(text))
    assert back["2026-12-20"]["text"] == "# Delio\n| a |"
    assert back["x"]["deleted"] is True
    with pytest.raises(TypeError):
        parse_remote_meal_plans("[]")


def test_log_to_meal_plans_skips_crdt_tombstones_and_bad_bodies() -> None:
    hlc = Hlc.new_tick("d", wall_time_ms=1)
    log = {
        "a": Record(id="a", fields={"body": ({"title": "a"}, hlc)}, deleted=True),
        "b": Record(id="b", fields={"body": ("text", hlc)}),
        "c": Record(id="c", fields={}),
    }
    assert log_to_meal_plans(log) == {}
    fields = cast("dict[str, tuple[object, Hlc]]", {"body": ({"title": "d"}, None)})
    unstamped = {"d": Record(id="d", fields=fields)}
    assert log_to_meal_plans(unstamped) == {"d": {"title": "d"}}


def test_sync_merges_a_peer_plan_and_pushes() -> None:
    peer_log = meal_plans_to_log(
        {"p1": {"title": "peer", "from": "2027-01-01", "to": "2027-01-02", "text": "t"}}
    )
    store = DictStore(
        {_PEER: json.dumps({k: r.to_dict() for k, r in peer_log.items()})}
    )
    _save()
    with _primary(store):
        sync_meal_plans(store, ["peer"])
    assert set(read_meal_plans()) == {"2026-12-20", "p1"}
    pushed = [p for p in store.files if p.endswith("meal_plans.json") and p != _PEER]
    assert len(pushed) == 1


def test_sync_skips_bad_peers_and_does_nothing_when_empty() -> None:
    store = DictStore({_PEER: "{broken"})
    with _primary(store):
        sync_meal_plans(store, ["peer", "absent"])
    assert list(store.files) == [_PEER]
    assert not _meal_plans.MEAL_PLANS_FILE.exists()


def test_sync_skips_own_device_and_leaves_unchanged_file(tmp_path: Path) -> None:
    _save()
    before = _meal_plans.MEAL_PLANS_FILE.read_text()
    store = DictStore()
    with (
        _primary(store),
        patch("diet_guard._sync_meal_plans.write_meal_plans") as write,
    ):
        sync_meal_plans(store, [])
    write.assert_not_called()
    assert _meal_plans.MEAL_PLANS_FILE.read_text() == before
    assert tmp_path.exists()


def test_cli_add_show_list_delete(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    plan = tmp_path / "2026-12-20.md"
    plan.write_text("# Delio 20.12\n| day | kcal |\n")
    assert main(["meal-plan"]) == 0
    assert "no meal plans yet" in capsys.readouterr().out
    assert main(["meal-plan", "add", str(plan), "--to", "2026-12-28"]) == 0
    assert "Delio 20.12" in capsys.readouterr().out
    assert main(["meal-plan", "list"]) == 0
    assert "2026-12-20 .. 2026-12-28" in capsys.readouterr().out
    assert main(["meal-plan", "show", "2026-12-20"]) == 0
    assert "| day | kcal |" in capsys.readouterr().out
    assert main(["meal-plan", "delete", "2026-12-20"]) == 0
    assert main(["meal-plan", "show", "2026-12-20"]) == 1


def test_cli_add_errors_and_title_fallback(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    assert main(["meal-plan", "add"]) == 1
    assert main(["meal-plan", "add", str(tmp_path / "missing.md")]) == 1
    loose = tmp_path / "loose.md"
    loose.write_text("no heading")
    assert main(["meal-plan", "add", str(loose)]) == 1
    assert (
        main(
            [
                "meal-plan",
                "add",
                str(loose),
                "--from",
                "2026-12-02",
                "--to",
                "2026-12-01",
            ]
        )
        == 1
    )
    assert main(["meal-plan", "add", str(loose), "--from", "2026-12-01"]) == 0
    assert read_meal_plans()["loose"]["title"] == "loose"
    capsys.readouterr()


def test_cli_add_reports_an_unpublished_plan(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    plan = tmp_path / "2026-12-20.md"
    plan.write_text("# x\n")
    with patch("diet_guard._cli_meal_plans.publish_after_log", return_value="offline"):
        assert main(["meal-plan", "add", str(plan)]) == 0
    assert "not yet published (offline)" in capsys.readouterr().out


def test_cli_add_json_plan_keeps_days(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    days = [{"day": "2026-12-20", "meals": [{"name": "Skyr", "kcal": 96}]}]
    plan = tmp_path / "2026-12-20.json"
    plan.write_text(
        json.dumps(
            {"title": "Delio", "from": "2026-12-20", "to": "2026-12-30", "days": days}
        )
    )
    assert main(["meal-plan", "add", str(plan)]) == 0
    stored = read_meal_plans()["2026-12-20"]
    assert (stored["title"], stored["to"], stored["days"]) == (
        "Delio",
        "2026-12-30",
        days,
    )
    assert "text" not in stored
    bare = tmp_path / "bare.json"
    bare.write_text(json.dumps({"days": []}))
    assert main(["meal-plan", "add", str(bare), "--from", "2026-12-01"]) == 0
    assert read_meal_plans()["bare"]["title"] == "bare"
    for bad in ("{not json", "[1]", '{"days": 1}'):
        plan.write_text(bad)
        assert main(["meal-plan", "add", str(plan)]) == 1
    assert "is not a plan" in capsys.readouterr().out
