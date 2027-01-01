# CLAUDE.md — diet_guard

A log-to-unlock gate. Every ~15 min `diet-guard-gate.timer` checks whether a meal slot (08:00,
12:00, 16:00, 20:00 by default — the schedule is user-configurable, see below) elapsed unlogged; if
so it opens a fullscreen Tk window that blocks the desktop until the user logs what they ate. It
also tracks a daily calorie/macro budget, seeded from biometrics at `init` and freely editable
afterward on either device. A History tab (`_gatelock_calendar.py`) and the phone's Calendar screen
show adherence, streaks, a YTD tally and weekly/monthly averages, all derived from `_daystatus.py` /
`day_status_service.dart` and `_averages.py` / `average_service.dart`.

`docs/DOCS-design.md` holds the original spec (slot timing, the Tue/Wed/Thu catch-up rule).

## Commands

- One sync tick: `diet_guard sync`
- Make the phone sync now, nothing opens there: `adb shell am broadcast -n com.kuhy.diet_guard_app/.SyncNowReceiver` ([when it syncs by itself](docs/DOCS-sync-events.md))
- Averages: `diet_guard averages`; Body: `body`, `weight KG`, `profile`, `plan-week`
- Prune dead sync peers (dry run): `diet_guard prune-peers`
- "Send to Claude" worker: `diet_guard claude-worker` ([relay](docs/DOCS-claude-relay.md), [screen](docs/DOCS-log-screen.md))
- Install: `bash install.sh` (production); app: `cd app && bash install_arch.sh`; run app: `bash run.sh`; phone: `flutter build apk --release`
- run: `diet_guard gate --demo`
- tk stall check: `xvfb-run -a -s "-screen 0 1600x1200x24" python scripts/verify_gate_grab.py` (34 s; writes the longest Tk loop gap, must be under 1 s; `--no-xlib` / `--no-vt-guard` reproduce the two `perf.slow tk.mainloop` causes: a held X grab without python-xlib, and gatelock's 30 s `setxkbmap` re-assert on the Tk thread, moved to a worker by `_vt_guard.py`; `--vt-switch`, 20 s, freezes X as a terminal switch does: logged, not reported)
- claude send check: `bash scripts/verify_claude_send.sh` (~4 s; live RTDB, times the "Ask Claude" spinner from tap to request stored, must be under 1 s; `perf.slow claude.estimate`)
- build-time: `flutter build apk --release` 41 s arm64 with a new build number (87 s until 2026-12-25), `flutter build web --release` 42 s. `app/android/flutter_worker.gradle` compiles the Dart code beside R8 and stops the 23 plugins from packing AARs that no one uses; `lint { checkReleaseBuilds = false }` drops the release lint chain. R8 (15-20 s) runs again for each new build number. A cold Gradle cache itself costs 80-190 s on a loaded box and only a warm `~/.gradle/caches` fixes that. The build wrapper sets the JVM flags (`GRADLE_OPTS`), so those in `android/gradle.properties` are inert.
- test: `python -m pytest -n auto -p no:sugar -q` (python, 100% branch bar from pyproject) then `cd app && flutter test --reporter=compact` (161 files, 50 s: `app/dart_test.yaml` asks the build shim for one compile, which then runs 4 parts side by side; without it 87 s and 4x the CPU. A test must await the writes its screen starts. Shards in ci_mirror.sh keep 2 for the 2 GiB cap)
- test (packages): `dart test` in `packages/diet_guard` (shared with the app) and in `packages/diet_guard_pc` (the PC side; it runs the Python code on the same files and compares the bytes)
- nightly: `scripts/nightly.sh`
- test-changed: `scripts/test_changed.sh` (maps py and app/ dart changes to their tests, no coverage)
- lint: n/a: dropped (kuhy, 2026-11-27)
- coverage: `.venv/bin/python -m pytest -n auto -p no:sugar -q --cov --cov-branch --cov-report=lcov:coverage.lcov`
- deploy: `bash scripts/deploy.sh` (pull ~/src/diet-guard, the Dart program into `~/.local/lib/diet_guard`, the Python way back, desktop app; health-checked)
- coverage-gaps: `coverage-gaps coverage.lcov`

## Scheduling

`diet-guard-gate.timer` is wall-clock (`OnCalendar=*-*-* *:00/15:00`, `Persistent=true`), not
boot-relative — a boot-relative timer collided with fullscreen games grabbing input.
`diet-guard-gate.service` is `Type=oneshot` and exits 0 at once when no lock is due (free/sick day:
[docs/DOCS-sick-days.md](docs/DOCS-sick-days.md)). Needs `DISPLAY`/`XAUTHORITY`; see the unit file
and `waitForXServer()`.

## Cross-device sync

Every device's log goes through `kuhyx/syncs`, end-to-end encrypted, merged by `id` (tombstone wins)
and **re-signed on every merge**. On the PC, sync is event-driven (no timer). The rules, the traps and
what the tests patch are in [docs/CLAUDE-sync.md](docs/CLAUDE-sync.md): read it before touching sync,
the phone's tick, the food banks or any new network entry point.

## The PC side is Dart, Python is the way back

The units run `~/.local/lib/diet_guard/diet_guard` (AOT, built by `scripts/build_pc.sh`): the commands, the
gate check, the Claude worker and the MCP server are in `packages/diet_guard_pc`, the lock window is
`packages/diet_guard_gate`. Both versions use the same files, so they can run side by side.

- **Way back**: `bash scripts/pc_side.sh python` (drop-ins for the three units), `dart` to return, `status`.
- `diet_guard/` stays until nobody needs the way back: change both, the twin tests in
  `packages/diet_guard_pc/test` compare them (words, exit codes, bytes of the files).
- The Python one runs from `/usr/bin/python`, **not** a venv: a new dependency goes into the user
  site-packages (`/usr/bin/python3 -m pip install --user --break-system-packages -e .`, as `deploy.sh` does).
  Installing only into `.venv` caused a 3-day outage (2026-06-19).
- After a change to the gate: `packages/diet_guard_gate/scripts/verify_nested.sh` (25 s, 16 cases: lock,
  unlock, crash, stop, broken log, hold, on hidden X servers; never on the real screen).
- After a change to its runner or to Flutter: `packages/diet_guard_gate/scripts/verify_dark_monitors.sh` (15 s, in a
  headless gamescope, never on `:0`): no frame may wait for a sleeping monitor (`perf.slow lock.frame`). `--old` shows the fault.
  Then on Xvfb: X may not flip the lock. A lock that draws without waiting (`vblank_mode=0`) must be redirected by
  Composite (`linux/runner/no_wait.h`): a flip of it hung nouveau (Xid 56, 2027-01-01) and the session was lost.
  Exit code 4 of the lock program means that the X server ended; the next tick locks again.

Run `install.sh` from a **durable** clone (`~/src/diet-guard`), never a scratch dir.

## Operational gotchas

- **The budget is a plain, freely-editable synced file.** No seal, no signing —
  this deliberately replaced a `chattr +i` mechanism so the value is editable
  from either device. Do not reintroduce the seal as a "fix"; the removal is
  the feature. Every write stamps an edit timestamp; `budget.json` resolves
  concurrent edits LWW.
- **Past days are judged against the budget that applied then.**
  `_budget_history.py` / `budget_schedule.dart` is a forward-only list of
  `(effective_from, kcal)`. `write_budget` / `saveDailyKcalGoal` must seed the
  pre-write value to `1970-01-01` **before** recording today's — reversing that
  makes every past day adopt the new budget. Covered by
  `test_budget_history.py`; it syncs as `hist:<YYYY-MM-DD>` fields on the
  existing `budget` record, so devices predating the feature relay them
  untouched.
- **Offline first**: save locally before any network call; store fetched data on disk (`kuchnia_delivery.json`, both devices).
- **Body data persists and syncs** (profile, weight log, PC workouts) as
  `body.json`; its tables are informational. [docs/DOCS-body.md](docs/DOCS-body.md).
- **PC and phone share one source of truth for everything**: food log, budget,
  budget history, body weight (`w`), Body doc, curated food bank. If you add a stored
  field, sync it or comment why it physically cannot be.
- **State lives entirely under `~/.local/share/diet_guard/`** — no cross-repo
  file coupling. Exceptions: sync (`kuhyx/syncs`, `~/.config/diet_guard/`) and
  read-only workout sources (RunnerUp drop, screen-locker: `_activity_sources`).
- **Every device pushes under a persisted per-install uuid**, not a role
  constant. `_device.py` / `sync_device_id.dart` (`crdt.nodeId`). The old role
  constant survives as the legacy id so `devices/<legacy>/` is skipped as this
  device's own — dropping it makes every tick re-merge our own pre-migration
  log. The app resolves it asynchronously in `main.dart` before
  `LogStorageService.init()`; don't move that call later. Tests must redirect
  `_device.SYNC_DEVICE_ID_FILE` (conftest does).

## The companion app's desktop target is a web build

`app/` builds for **Android** and **web** only. There is no `app/linux/` — Flutter's GTK embedder
manages ~20fps at 3840x2160 where the same Dart in Chrome sustains ~144fps
(`~/src/todo/docs/DOCS-desktop-performance-findings.md`). The desktop app is the web build served by
`bin/diet_guard_desktop.dart` in a Chrome `--app` window. `--no-browser` binds, fetches `/` and exits in ~1 s (a timed check); add `--serve` to keep serving headlessly for 30 s (`--serve-seconds N`, `0` = until killed; an endless serve held a build slot past 60 s).

Enforced by `app/test/repo_invariants_test.dart`: no `app/linux/`, `dart:io` only in `*_io.dart`
seams and `lib/desktop/`, port 8732 and the `diet-guard-desktop` Chrome profile pinned (IndexedDB is
keyed by origin, so changing either hides the entire local food log).

- Branch on `kIsWeb` *before* any `Platform.is…`, which itself throws on web.
  `dart:io` does not fail a web compile — it throws at runtime, so the symptom
  is a blank white window, not a build error.
- The wrapper holds the GitHub token, not the browser, and proxies
  `api.github.com` plus the CORS-less device flow (`lib/desktop/github_proxy.dart`).
- Desktop reminders only exist while the window is open; the PC's real backstop
  is `diet-guard-gate.timer`.
- Never run `flutter create --platforms linux` in `app/`.

## The meal schedule

Slots are **minutes of day**: a first meal and a last meal (any `HH:MM`) and how many meals fall
between them; interior slots round to the 15-min grid. Default `(480, 1200, 4)` is the old hardcoded
08/12/16/20. The load-bearing rules (integer-only arithmetic, the additive `slot`+`slot_min` /
`f`/`l`/`n`+`fm`/`lm` wire, the count clamp, the `last + 120 min` cutoff, one-to-one
slot satisfaction, the mid-day-edit waiver), the forward-only history, and the two edit surfaces are in
[docs/DOCS-meal-schedule.md](docs/DOCS-meal-schedule.md) — read it before touching `_slots.py` /
`_slot_wire.py` / `slot.dart`.

## Averages (`_averages.py` / `average_service.dart`)

Three load-bearing rules; changing any silently changes what "under budget" means:

- **Denominator is logged days, not elapsed days.** An unlogged day is not a
  zero-kcal day.
- **The yardstick is the mean of the per-day budgets over those same logged
  days**, resolved through `BudgetSchedule` — never `daily_budget()`.
- **Today is excluded**; every period ends at `last_complete_day()`. "This
  week" is empty on a Monday, and reports `no logged days yet` rather than a
  fake average.

Band boundaries reuse `_daystatus.OVER_BUDGET_YELLOW_CEILING` / `kOverBudgetYellowCeiling` **by
import, not by copy**. The MCP `get_averages` tool drops `avg_budget` (budget secrecy on the network
only); the CLI, gate and phone show both.

## Do NOT

- Don't relax the meal-slot logic without re-reading `docs/DOCS-design.md`. The
  off-hours clamp in `slot_for_log`/`slotForLog` (before the first slot → the
  first slot, after the enforcement window → the last slot) must stay
  byte-identical across Python and Dart; do NOT widen `elapsed_slots`, which
  would make every slot fall due at the end of the day.
  `slot_for_meal`/`slotForMeal` (`_slot_early.py`, `slot_early.dart`) sit on top:
  a meal in the hour before a slot counts for it once the last slot is covered.
- Don't reintroduce floating point into the slot derivation. Python's `round`
  is banker's (`round(2.5) == 2`), Dart's is half-away-from-zero
  (`2.5.round() == 3`), so a float path silently desyncs the two devices —
  and a slot one device offers while the other does not is a checkpoint that
  can never be satisfied, i.e. a permanent lock. Integer `//` and `~/` only.
- Don't re-add the meal builder, "repeat last meal" or the reward prompt
  (removed deliberately, `app/test/repo_invariants_test.dart`). A meal photo is
  transient input to Claude only (2026-11-17): never stored, on a `FoodEntry`
  or synced; the invariants test asserts no image bytes reach a record.
- Don't strip the `components` field: nothing writes it, but historical
  composite entries and the food bank read it, and it is part of the sync wire
  format.
- Catering logs itself since 2026-11-17 (kuhy overrode "delivered ≠ eaten":
  "LOG EVEN WITHOUT TAP"): v5 ids `kuchnia:<date>:<dishId>`, undo tombstones.
  Don't let its Python and Dart halves drift (shared fixtures) or make the
  synced password machine-local. [docs](docs/DOCS-kuchnia-wikinga.md),
  [phone](docs/DOCS-kuchnia-wikinga-phone.md).
- Don't add a dependency without the production install-path check above.
- Don't reintroduce a seal/`chattr +i` on the budget file.
- Don't re-add a Linux embedder target, and don't change the wrapper's port or
  Chrome profile path.
- Don't exceed **250 lines** in any file. Enforced by the `file-length`
  pre-commit hook; the cap and its
  exemptions live in `~/src/utils/file_length/config.py`.

## Flutter/Dart AI rules

[docs/DOCS-flutter-rules.md](docs/DOCS-flutter-rules.md): condensed (under
15 KB, kuhy's ask 2026-12-16) from
[flutter/flutter docs/rules/rules.md](https://github.com/flutter/flutter/blob/main/docs/rules/rules.md),
with kuhy's design-system overrides. The same file lives in ~/src/todo; keep
both identical.
