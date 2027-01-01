# Text kept on purpose (textgate keep list)

kuhy's rule: nothing he sees carries text unless he asked. `textgate scan`
still lists the rows below; each is documented here, and
`diet_guard/tests/test_textgate_scan_clean.py` fails on any hit this file
does not name by path. The per-surface guards are `test_gate_no_words.py`
and `test_gate_no_words_static.py` (Tk gate), `app/test/no_words_*_test.dart`
(phone and web screens) and `app/test/desktop/desktop_wrapper_no_text_test.dart`
(pages served into the Chrome window).

## Exempt

- `docs/explanations/*.html`: documentation pages, read in a browser on
  purpose. Not app UI. The scan lists them; the guard ignores that prefix.

## Proper nouns (OS-level app name)

| Where | Text | Why |
|---|---|---|
| `app/lib/main.dart` | `Diet Guard` | `MaterialApp.title`: task switcher and tab name |
| `app/web/index.html` | `Diet Guard` | `<title>` and iOS web-app title: tab name |
| `app/web/manifest.json` | `Diet Guard` | `name`, `short_name`: installed web-app name |
| `diet_guard/_gatelock.py` | `Diet Gate` | window title, an identifier under override-redirect |
| `app/android/app/src/main/AndroidManifest.xml` | `DietGuard` | `android:label`: launcher name |
| `app/desktop/install_desktop_entry.sh` | `DietGuard`, `Diet logging and budget companion` | `.desktop` Name and Comment: app-menu entry |
| `packaging/aur/PKGBUILD` | `DietGuard`, `Diet logging and budget companion` | `.desktop` Name and Comment in the AUR package |

The launcher label and notification channel (`DietGuard`) live in
`AndroidManifest.xml` and `notification_backend_io.dart`; a due-slot
notification shows only the slot clock time and has no body.

## Spoken only (never painted)

| Where | Text | Evidence |
|---|---|---|
| `app/lib/services/kuchnia_fill_flow.dart` | delivery and logged sentences | `FillOutcome.message`, same route; `no_words_kuchnia_test.dart` proves the snackbar paints a glyph and a number |

## Read by Claude, not by kuhy

MCP tool titles in `diet_guard/_mcp.py` and `diet_guard/_mcp_read.py`, and the
commit text in `diet_guard/_prune_peers.py`: tool metadata and a CLI commit
message.

The Dart twins keep the same text:

| Where | Text | Why |
|---|---|---|
| `packages/diet_guard_pc/lib/src/mcp/meal_server.dart` | `Log` | MCP tool title |
| `packages/diet_guard_pc/lib/src/sync/device_files.dart` | `diet_guard sync` | commit text |
| `packages/diet_guard_pc/lib/src/sync/diet_sync.dart` | `diet_guard sync` | commit text |
| `packages/diet_guard_pc/lib/src/sync/old_devices.dart` | `diet_guard: prune stale device` | commit text |
| `packages/diet_guard_gate/lib/src/history_tab.dart` | `kcal` | unit by the budget field |
| `packages/diet_guard_pc/lib/src/workout_sources.dart` | `km` | unit in a workout label |

## Terminal output (settled: keeps its text)

All `print`/stdout/stderr and `--help` of the Python CLI, `app/bin/` and the
stderr lines of `app/lib/desktop/wrapper_server.dart`. Pages served into the
Chrome window answer errors with a status code and an empty body.

## DOUBT rows (kuhy to confirm or file a task)

- `MET` next to kcal figures (activity rows), and unit symbols `kcal kg lb st cm km min`: bare identifiers beside a number.
  - The `Body` target and goal views paint them too.
    `app/lib/widgets/body/goal_amount_dialog.dart` paints the `kcal` floor.
    `app/lib/widgets/body/goal_card.dart` paints `@ n kg`.
    `app/lib/widgets/body/kg_dialog.dart` paints `kg`.
    `app/lib/widgets/body/weight_chart_projection.dart` paints the target `kg`.
- Formula proper names painted outside the activity sheet: `app/lib/widgets/body/body_stats_cards.dart`, `goal_card.dart` (BMI Prime, Trefethen, ideal-weight and resting-burn formula names). The Tk gate dropped them.
- Workout names (`session.label`, `session.kind`) are PC-published content.
- The PC adds each meal plan with `meal-plan add FILE.json`.
  The plan tab shows its meal names, one row per day: `app/lib/screens/meal_plans_screen.dart`.
  A plain text plan shows its text: `app/lib/widgets/meal_plan_text.dart`.
  He wants the tab: see the 2026-12-20 ask.

## Framework pickers (replaced 2026-11-10)

`showDatePicker`, `showDateRangePicker` and `showTimePicker` painted Select
date, Cancel, OK, Save. All five call sites now use the icon-only
`app/lib/widgets/pickers/` (numerals, check and close icons), guarded by
`app/test/pickers/no_words_pickers_test.dart` and a `repo_invariants_test`
ban. Lost on purpose: the weekday header (Monday-first layout plus a weekend
dot instead), month names (numerals 1-12) and both text-entry modes.
