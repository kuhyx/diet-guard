#!/usr/bin/env python3
"""Print the live relay credentials the phone-side send check needs.

Signs in and unlocks exactly as the PC worker does (``_claude_connect``), then
prints ``DB``, ``TOKEN`` and ``KEY`` (the E2E master key, hex) as shell
assignments for ``scripts/verify_claude_send.sh``. Nothing is written.
"""

from __future__ import annotations

import asyncio
import sys

from crdt_sync import FirebaseConfig, FirebaseTokenProvider, credential_store_for
from rtdb_relay.unlock import unlock

from diet_guard import _claude_connect, _sync_e2e
from diet_guard._claude_layout import E2E_LAYOUT


async def _main() -> None:
    rtdb = _claude_connect.connect()
    try:
        key = await unlock(
            rtdb, _claude_connect.passphrase(), E2E_LAYOUT, _sync_e2e.ARGON2_PARAMS
        )
    finally:
        await rtdb.aclose()
    config = FirebaseConfig.load()
    provider = FirebaseTokenProvider(
        config.api_key, credential_store_for(_claude_connect.APP)
    )
    token = await _claude_connect.token_source(provider)()
    sys.stdout.write(
        f"DB={config.database_url}\nTOKEN={token}\nKEY={key.master.hex()}\n"
    )


if __name__ == "__main__":
    asyncio.run(_main())
