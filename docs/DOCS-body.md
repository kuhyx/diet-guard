# Body: profile, weight log, BMI, ideal weight, calorie targets, week plan

The **Body** tab (PC gate, `_gatelock_body*.py`) and the **Body** screen
(phone, `app/lib/screens/body_screen.dart`) show the same numbers from the
same synced data. Everything here is **informational**: nothing on either
surface writes the daily budget. The budget stays the number the user edits
by hand.

## What is stored, and where

One local document per device, `~/.local/share/diet_guard/body.json`
(phone: document `body` in the app's `DocumentStore`):

```json
{"v": 1,
 "profile": {"birth":     {"v": "1995-03-01", "t": "<iso edit time>"},
             "height_cm": {"v": 180.0,        "t": "..."},
             "sex":       {"v": "m",          "t": "..."}},
 "weights":  {"2026-09-27": {"kg": 81.2, "src": "phone", "t": "..."}},
 "bodyfat":  {"2026-09-27": {"pct": 16.8, "t": "..."}},
 "steps":    {"2026-09-27": {"n": 8421, "t": "..."}},
 "activity": {"sessions": [<session>, ...], "t": "..."}}
```

- **Profile** fields are independent: each has its own edit time and merges
  last-writer-wins on its own, so editing height on the phone cannot revert a
  birth date edited on the PC. `sex` is `"m"` or `"f"` (the Mifflin constant).
  This **reverses** the old "biometrics are used once and discarded" rule --
  the user asked for BMI and ideal weight, which need them permanently.
- **Weights**: one entry per local date. `kg: null` is a tombstone (a deleted
  day). `src` is `phone` (wake-alarm weigh-in), `manual` (typed on either
  device) or `init`.
- **Profile** also carries `goal` (the remembered calorie goal, below).
- **Body fat**: a dated log like weights (`pct: null` deletes a day). The
  newest reading switches the goal's BMR to Katch-McArdle.
- **Activity** is written **only by the PC** (the workout sources live
  there); the phone relays and displays it.
- **Steps** are written **only by the phone** (Health Connect, foreground
  only): per day, the steps whose intervals do not overlap any published
  session's `start..end`, so a recorded walk is not also counted as steps.

## Wire format

Pushed as `diet-guard-sync/devices/<device-id>/body.json`, a `crdt_sync` Log:

| record id        | field      | value                                   |
|------------------|------------|-----------------------------------------|
| `profile`        | `birth`    | `"YYYY-MM-DD"`                          |
| `profile`        | `height_cm`| number                                  |
| `profile`        | `sex`      | `"m"` / `"f"`                           |
| `profile`        | `goal`     | `{"dir","amt","wu","tu","act","auto","fl"}` |
| `profile`        | `target_kg`| `number` / `null`                       |
| `w:<YYYY-MM-DD>` | `kg`       | `{"kg": number or null, "src": string}` |
| `bf:<YYYY-MM-DD>`| `pct`      | `{"pct": number or null}`               |
| `st:<YYYY-MM-DD>`| `n`        | `{"n": integer}`                        |
| `activity`       | `sessions` | list of session objects (below)         |

Every field's Hlc is `wall_time_ms` = its `t`, node = this device's sync id
(same determinism trick as `sync_merge/_budget.py`: an unchanged entry
re-derives the same clock, so re-syncing is a no-op). Unparsable `t` → epoch.
Malformed values are skipped on read, never raised.

Session object: `{"day": "YYYY-MM-DD", "kind": "strength|run|walk|cycle|other",
"min": 60.5, "km": 5.61 or null, "label": "...", "src": "runnerup|screen-locker",
"start": ISO or absent, "end": ISO or absent}`. Windows come from the TCX start
+ duration, a manual workout's `start_time`/`end_time`, or a verified
workout's log stamp (its end) minus its minutes.

## Phone weigh-ins (wake-alarm) → weights log

Both devices ingest on every sync tick, straight from Firebase:
`wake-alarm-sync/devices/*/alarm.json`, record `alarm`, fields
`[value, hlc]`:

- `latest_weight_kg` = `{"date", "kg"}` → entry `{kg, src: "phone"}` stamped
  with **that field's Hlc wall time** (a re-typed weigh-in is newer and wins).
- `morning_sessions` = list of sessions with `date` and `weight_kg` → entries
  stamped `<date>T00:00:00+00:00`: they only fill gaps. The list is
  republished every morning with a new Hlc, so using that Hlc would overwrite
  every manual correction daily.

A candidate replaces the local entry for its date only if the local entry is
missing or has an **older** `t`. Any manual edit is stamped "now", so it
outranks an ingested weigh-in of the same day. kg outside 20..400 is ignored.
`morning_sessions` keeps only the newest few mornings, so the backfill is
shallow -- history accumulates from here on.

The newest non-deleted weight also refreshes the budget record's `w` (the
protein target) on the PC, under the same rule `_phone_weight` always used:
only when its date is later than the budget's last edit day.

## Workouts → exercise kcal (PC, `_activity_sources.py`)

Sources, last 28 days, deduplicated so one workout counts once:

- **RunnerUp TCX** in `~/data/cloud/RunnerUp/` and `processed/`: sport,
  total seconds, distance. The files carry `<Calories>0</Calories>` and no
  heart rate, so energy must be estimated.
- **screen-locker** `log.json` via lazy `import screen_locker` (never raises;
  missing package → no strength sessions):
  `pc_workout_verified` (StrongLifts, `duration_minutes`) → strength;
  `phone_verified` only on a day with no `pc_workout_verified` (it is the same
  session reported from the phone; minutes parsed from `(86 min`);
  `manual_workout` → kind from `activity_type`/`sport`, else from the words
  walk/run/jog/hike in any text field, with a distance ("5 km", "3500 m")
  read from that text (`_manual_workout_parse.py`);
  `runnerup_verified` only on a day with no TCX (same run, TCX is richer);
  `relaxed_day_skip` → nothing.

Formulas (`_activity_kcal.py`), all **net** of resting burn: MET (Compendium
2011, speed-interpolated for runs/walks; lifting 5.0), ACSM run/walk
equations from speed, and Per-km (0.9 / 0.5 kcal/kg/km). Steps above 4000/day
(`_body_steps.py`: stride = height × 0.415 m, 0.5 kcal/kg/km) are added to
every formula's daily total. Heart-rate input was dropped at the user's call.

## Calculations (`_body_calc.py`, `_body_energy.py`, `_week_plan.py`)

- **BMI** kg/m², BMI Prime, Trefethen; WHO bands, not applied under 20.
- **Ideal weight**: Devine, Robinson, Miller (undefined < 152.4 cm), Peterson;
  Broca, modified Broca, Lorentz, Creff and Hamwi were dropped (unvalidated);
  then their average and min-max "ideal range". The BMI 18.5-24.9 healthy
  range sits with BMI.
- **BMR**: Mifflin-St Jeor, Harris-Benedict (1984), and with a body fat
  Katch-McArdle and Cunningham (lean mass). The goal uses Katch-McArdle when
  body fat exists, else Mifflin.
- **Goal** (`_body_energy.py`, the top line): "To lose 0.5 kg / week on
  Moderate eat N kcal". Direction lose/maintain/gain; any amount; weight unit
  kg/lb/g/st; time unit day/week/month (30.436875 d)/year (365.2425 d);
  activity = one of 5 factors (1.2 / 1.375 / 1.55 / 1.725 / 1.9) or Measured
  (MET/ACSM/Per-km) = BMR × 1.2 + mean daily net exercise over the 14 full
  days before today. Target = TDEE − kg/day × 7700. Under 1200 is flagged,
  never clamped. Saved (synced) on every change.
- **Week plan**: Monday-Sunday; typed days and logged past days are known,
  the rest share `(target×7 − known) / remaining`. A past day with no log is
  `unlogged` and planned like a remaining day.

Rounding is `half_up` on both sides, never `round`.

## The trend line tells you when you reach the target

`_body_trend.py`, `_body_accuracy.py` and `_body_outlook.py` hold the code.
The phone keeps the same code in `body_trend.dart` and `body_accuracy.dart`.
Both sides share one test file, `tests/fixtures/body_trend.json`.

- The trend line smooths the weigh-ins on the graph.
  Each day, it moves 10 % of the way to that day's weight.
  A straight line fills the days with no weigh-in.
  So one meal with lots of salt does not shift it much.
- We fit a straight line to the weigh-ins in the range you pick.
  The graph lets you pick 30, 90, or 365 days, or all of them.
  It picks 90 days at first.
  The CLI fits the line on 90 days each time.
  Each range button fits the line once more.
- The old rule says that each 1 kg of loss takes 7700 kcal.
  So that rule sees too much loss in the long run (Thomas and others, 2013).
  We use the model of Hall and others instead (2011, *Lancet* 378:826).
  Each kg you lose cuts your burn by about 24 kcal a day.
  So you lose less each week, and the curve nears a floor.
  We give the date when that curve meets the target.
- The rate we fit has an error.
  Its 95 % range gives a slow curve and a fast curve.
  The graph shades the band between them.
  The two curves also give the range of dates.
- `not on track` means that the curve never meets the target.
  Two things can cause it.
  You gain weight, or the floor sits above the target.
  If the date lies past 2 years, the text reads `> 2 y`.
  We cut the line there too.
  `Target reached` means that the trend sits at or below the target.

The `target_kg` field holds the target weight.
An empty field (`null`) means the default.
The default takes the mean of the ideal weights and rounds it up.
It gives 65 kg, say.
You set it in the ⊙ field on the gate, or with `body --target-kg 66`.
`--target-kg 0` clears it.

The goal keeps two more fields: `auto` and `fl`.
With `auto` on, a lose goal picks the top rate the floor lets pass.
The floor keeps the day's kcal at 2000 or more by default.
The rate drops in steps of 0.05 till the day's kcal meets the floor.
`amt` keeps the last rate you typed.

The goal row shows `@ n kg`, your last weigh-in.
You can type a new weight there to see its kcal.
The app does not save it.

Once the trend hits the target, the app treats a lose goal as `maintain`.
The app drops this once the trend tops the target plus 1 kg.
This does not change the saved goal.

A check tests each activity choice on your past days.
It reads the last 28 full days.
It counts only the days with food in the log.
A day with no log tells us nothing.
For each activity choice, it adds up burn less food on those days.
Each 7700 kcal of that sum makes 1 kg of the guessed loss.
It sets that guess next to how much the trend moved.
From your food and the trend, it works out your true burn.
The code calls it `implied_tdee`.
A mark shows the choice that fits best.

The `Calibrated` choice takes that true burn and moves it to your weight now.
The move adds the change in Mifflin BMR, times 1.2.
It needs 14 days in the check with both food and a weigh-in.
Till then it shows `not enough data`, and the gate locks the choice.

## Parity

`tests/fixtures/body_calc.json` (from `scripts/build_body_fixture.py`) is
asserted by `diet_guard/tests/test_body_parity.py` and
`app/test/services/body_parity_test.dart`. Change a formula → regenerate →
read the diff → both suites must pass.
