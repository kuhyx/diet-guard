"""Pull/merge/push for the meal plans (``meal_plans.json``).

Its own module because :mod:`diet_guard._sync_banks` is at the 250-line cap.
Same shape as the curated bank's step: union across devices, last writer wins
per plan id by its ``t`` edit stamp, read from the primary backend only.
"""

from __future__ import annotations

import json
import logging
from typing import TYPE_CHECKING

from crdt_sync import merge_logs

from diet_guard._device import device_identity
from diet_guard._meal_plans import read_meal_plans, write_meal_plans
from diet_guard._sync_banks import _primary_only_text
from diet_guard._sync_paths import _device_meal_plans_path
from diet_guard.sync_merge._meal_plans import (
    log_to_meal_plans,
    meal_plans_to_log,
    parse_remote_meal_plans,
)

if TYPE_CHECKING:  # pragma: no cover - typing only
    from collections.abc import Sequence

    from crdt_sync import GitHubSyncClient

_logger = logging.getLogger(__name__)


def sync_meal_plans(client: GitHubSyncClient, device_ids: Sequence[str]) -> None:
    """Pull peers' meal plans, merge, persist when changed, push this device's."""
    identity = device_identity()
    local = read_meal_plans()
    merged = meal_plans_to_log(local)
    for peer in device_ids:
        if identity.is_own(peer):
            continue
        text = _primary_only_text(client, _device_meal_plans_path(peer))
        if text is None:
            continue
        try:
            merged = merge_logs(merged, parse_remote_meal_plans(text))
        except TypeError, KeyError, ValueError, json.JSONDecodeError:
            _logger.warning("Unparsable meal plans pushed by device %r, skipping", peer)

    if not merged:
        # Nobody has a plan: pushing an empty object every tick would be churn.
        return
    plans = log_to_meal_plans(merged)
    if plans != local:
        write_meal_plans(plans)
    client.put_file_text(
        _device_meal_plans_path(identity.device_id),
        json.dumps(
            {record_id: record.to_dict() for record_id, record in merged.items()},
            indent=2,
            ensure_ascii=False,
        ),
        message="diet_guard sync",
    )
