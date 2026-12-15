# Cross-device sync (moved from CLAUDE.md, 2026-12-15)

Read this before touching anything that syncs. CLAUDE.md keeps only the summary.

A sync tick pulls every other device's log from `kuhyx/syncs` (`diet-guard-sync/`, dumb file storage
via the REST Contents API), merges (`_sync_merge.merge_logs`: union by `id`, tombstone wins, legacy
`(time, desc)` dedup), **re-signs every persisted entry**, rebuilds the food bank, pushes back.

**End-to-end encrypted** (since 2026-11-12, `_sync_e2e.py` / `app/lib/services/sync_e2e.dart`):
everything lives on `diet-guard-sync/devices-e2e` (revs `revs-e2e`, header `diet-guard-sync/e2e`),
fields sealed with a key from the shared passphrase (`~/.config/crdt-sync/password`; keystore + lock
icon in Settings on the phone). Record ids, tombstones and clocks stay clear, so the food banks' ids
(food names) are visible. The old plaintext `diet-guard-sync/devices` (and its `export_keys.json`
keyring) is copied over and never written or deleted. Locked = `SyncError` / `SyncLockedException`:
nothing is pulled or pushed. The PC keeps its derived key and copy memo in
`~/.local/share/diet_guard/e2e`. The wake-alarm weigh-ins come from `wake-alarm-sync/devices-e2e`
(own header).

**The phone's sync login survives an uninstall** (crdt_sync_flutter 0.10.0): the Firebase session,
account marker and E2E passphrase are mirrored to `/sdcard/kuhy-sync/login.json` (shared by the kuhy
apps; plaintext, kuhy accepted the trade-off). `main()` calls `restoreSyncLogin()`
(`app/lib/services/login_mirror_startup.dart`) before anything else; when the file is unreachable it
asks for All files access once (`MANAGE_EXTERNAL_STORAGE`) and retries. Grant by hand:
`adb shell appops set com.kuhy.diet_guard_app MANAGE_EXTERNAL_STORAGE allow`.
`firebase_backend.dart` writes through `mirrorLoginEntry` / `keystoreCredentialStore`.
`pubspec.yaml` overrides `material_ui` to 1.13.0 until sync_settings_ui is re-released off 1.12.0.

**On the PC, sync is event-driven — there is no periodic timer.** The old `diet-guard-sync.timer`
(~15 min) was deleted: it paid a network round-trip on every idle tick to approximate the two
moments state actually changes here.

- **Two moments only:** a *narrow* peer-log pull before a lock that is
  otherwise due (`_cli_gate._should_lock`), and `publish_after_log` after every
  meal write (from `cmd_gate` only after `MealGate.run()` returns; demo too).
  The details, and why `pull_shared_log()` is a full tick, are in
  [docs/DOCS-sync-events.md](docs/DOCS-sync-events.md) — read it before touching them.
- **Interactive paths must not block, and stale peers cost real time.** The
  threading rules, the interactive timeout, and `prune-peers` (including the
  `revs/` marker trap that made pruning *slower*) are in
  [docs/DOCS-sync-latency.md](docs/DOCS-sync-latency.md) — read it before touching
  `_sync_refresh.py`, the fetch button, or the publish paths.
- Every test that logs a meal would otherwise hit the network through these new
  call sites; `conftest._isolate_state` patches each one
  (listed in `tests/_state_redirects.py`: `_cli_log`, `_cli_gate`, `_mcp`,
  `_cli_body`, `_cli_kuchnia` publish sites and `_cli_gate.pull_peer_logs`) — not on
  `_sync_events`, so a direct test still exercises the real helper. A new
  network entry point missing from that list reaches the real remote.

- **Re-sign on every merge, not just phone-origin entries.** `_entry_is_valid()`
  drops unsigned entries once a machine has the HMAC key, and the phone never
  holds that key — skipping the re-sign loses every phone-logged meal on the
  next read.
- **The phone's periodic tick syncs unconditionally.** Do not re-gate it on
  `due.isNotEmpty` (`due_slot_check.dart`); logging promptly means nothing is
  ever due, so the phone never publishes and the PC nags for logged slots.
  Publish first, then compute due slots from the merged result.
- **WorkManager background isolates must call `initSyncDeviceId()` themselves.**
  A fresh isolate has its own static state; without it `currentSyncDeviceId`
  falls back to the compile-time role constant and publishes to
  `devices/phone/`. Guarded by `background_sync_service_test.dart`.
- **Catch `RemoteSyncError`, never `GitHubSyncError`.** `FirebaseSyncError`/
  `FirebaseAuthError` are siblings, not subclasses. `ConfigError` subclasses
  `Exception` directly and is covered by neither — `_client_for_run` translates
  it to `SyncError`.
- Needs **one** backend, not both: `~/.config/crdt-sync/` (Firebase, primary)
  or a PAT at `~/.config/diet_guard/sync_token`, mode 600. Neither → the tick
  logs `sync not configured` and no-ops.
- **Both halves of the food bank sync.** The derived bank (`food_bank.json`)
  merges by **`count`** (max-count-wins, idempotent — the right merge for a
  derived counter). The curated bank (`food_bank_manual.json`) is one CRDT
  record per normalized name, LWW by `editedAt`.
