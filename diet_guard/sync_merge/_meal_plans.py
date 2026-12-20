"""Meal plans <-> ``crdt_sync.Record`` adapters.

One record per plan id carrying the whole plan as an opaque ``body`` field,
its Hlc taken from the plan's ``t`` edit stamp -- the curated bank's shape
(:mod:`._banks`). A deletion is a newer ``{"deleted": true}`` body rather
than a crdt tombstone: a tombstone wins forever, and a plan id (the day it
was made) can legitimately be written again later.
Mirrors `app/lib/services/sync_merge_meal_plans.dart`.
"""

from __future__ import annotations

from datetime import UTC, datetime
import json
from typing import TYPE_CHECKING

from crdt_sync import Hlc, Record

from diet_guard._device import device_id
from diet_guard._meal_plans import plan_edit_time
from diet_guard.sync_merge._clock import _wall_time_ms

if TYPE_CHECKING:
    from collections.abc import Mapping

    from crdt_sync import Log


def meal_plans_to_log(plans: Mapping[str, object]) -> Log:
    """Convert the stored plans into a ``crdt_sync.Log``."""
    log: Log = {}
    for plan_id, plan in plans.items():
        if not isinstance(plan, dict):
            continue
        hlc = Hlc.new_tick(
            device_id(), wall_time_ms=_wall_time_ms(plan_edit_time(plan))
        )
        body = {key: value for key, value in plan.items() if key != "t"}
        log[plan_id] = Record(id=plan_id, fields={"body": (body, hlc)})
    return log


def log_to_meal_plans(log: Log) -> dict[str, dict[str, object]]:
    """Convert a merged ``Log`` back into the on-disk shape, ``t`` rebuilt."""
    plans: dict[str, dict[str, object]] = {}
    for plan_id, record in log.items():
        field = record.fields.get("body")
        if record.deleted or field is None or not isinstance(field[0], dict):
            continue
        body, hlc = field
        stored = dict(body)
        if hlc is not None:
            winning = datetime.fromtimestamp(hlc.wall_time_ms / 1000, tz=UTC)
            stored["t"] = winning.astimezone().isoformat(timespec="seconds")
        plans[plan_id] = stored
    return plans


def parse_remote_meal_plans(text: str) -> Log:
    """Parse one device's pushed ``meal_plans.json`` into a ``crdt_sync.Log``.

    Raises:
        TypeError: If the top-level JSON isn't an object.
        KeyError: Via ``Record.from_dict``, on a record missing a key.
        ValueError: Via ``json.loads``/``Hlc.from_str`` on malformed input.
    """
    raw = json.loads(text)
    if not isinstance(raw, dict):
        msg = f"top-level meal-plans payload is not a JSON object: {raw!r}"
        raise TypeError(msg)
    return {record_id: Record.from_dict(data) for record_id, data in raw.items()}
