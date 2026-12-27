# The phone's log screen

`app/lib/screens/log_meal_screen.dart` and its mixins. Approved design: kuhy,
2026-11-17, mockup variant 1A. **No painted words**: every control is an icon.

## Two modes

- **Due mode** (`missingSlots` is non-empty): no app bar, sync banner, date row,
  slot chips or Fill all; the Android status bar is hidden (immersive) and put
  back on exit and on `dispose`. `main.dart` sets no system-UI mode, so "back"
  means both bars visible. Only the food field, a fixed-height suggestion block,
  the macro fields (2 rows of 3) and the action row remain.
- `Normal mode`: you owe no slot. The app shows the old screen.
  It has no slot chips and no Fill all. It keeps the row of signs.

Until the first read of today's log the screen draws neither (no app-bar flash).
`logMealClock` (`log_meal_due_mixin.dart`) is the clock; the suite pins it to
07:00 in `flutter_test_config.dart`, and a test needing due mode calls
`pinLogMealClock`.

## Slot targeting

You pick no slot. The app finds the slot for you.

- If you owe a slot, the check and the spark fill the first one.
- If you owe none, `slotForMeal` finds the slot.
  It takes the last slot that passed. That slot may hold a meal by then.
  Then a meal in the last 60 min fills the next slot.
- A day to come has its own slot row. You owe no slot on that day.

## The check takes a meal with no kcal

- You can log a meal with no kcal. The app makes a rough note at once.
  The note fills the slot. The PC adds the kcal in the next 5 min.
- The food bank may know the name. Then the app takes the kcal from there.
- A typed 0 gives the meal a true 0.
- You may type "nothing" twice. The third time in a row, the app asks you.
  One sign means "I did not eat". The next sign means "I ate some food".
- `log_meal_rough.dart` holds the code.

## The phone asks you first

- The app sends a note up to 30 min before a slot. The note makes one sound.
  Its name has a `⏳` in front. You owe that slot no meal yet.
- Each note has a `📷` key. You can hold the app sign to get the same key.
  The app shows `Add tile` once. This puts `DietGuard` in the quick set of keys.
  `TileOffer.kt` shows it. It needs the right to send notes.
- The key brings up `IMAGE_CAPTURE`. You take one shot of the food.
  The app sends the shot to Claude at once. The new row lets you take it back.
- The phone may miss a sync. Then the PC may hold a meal the phone lacks.
  The phone waits 30 min. Then it says you owe the slot.
- `due_slot_check.dart` picks the notes. `capture_requests.dart` gets the taps.
  `log_meal_capture_mixin.dart` takes the shot.

## The action row (1A)

Photo (blue; tap = camera, long press = gallery; attached = tinted with a check
badge and a remove badge, **never a thumbnail**), Claude (gold sparkle), log
(green check). Sparkle and check are greyed until there is text (or, for the
sparkle, a photo). The sparkle shows a spinner while sending, an hourglass when
queued (PC offline), a lock when sync is locked, an error glyph on failure
(a tap retries).

A short line in this row tells you what you can do.
You can send the meal again if you see that line.
You can spot a guess that your phone made ([more](DOCS-claude-relay-phone.md#your-phone-can-guess-a-meal)).

The PC gets the meal in less than `1 s`, and the spin stops.
Then the gold one shows `hourglass_bottom` while the PC does the work.
You can still type a meal and log it in that time.

**The food field never moves.** Spinners, logged rows and cues go *below* the
action row. `log_meal_geometry_test.dart` asserts, on 1080x2400 at 2.625 with
the Pixel insets and a 320 dp keyboard, that the field's top is identical in
every state and `maxScrollExtent == 0`. Macro values of four digits must paint
whole at 16 sp or more (`macro_input_row_test.dart` measures the digits; a
`Row` of `Expanded` fields clips them without any exception).

## Date picker and the keyboard

- The "log for later" picker is the **leftmost app bar icon** (`Icons.edit_calendar`,
  `buildDateActions` in `log_meal_future_mixin.dart`); there is no date row above
  the field. A picked future date tints it gold (theme primary) with a small
  dot (`log-date-badge`) and adds a close icon back to today. No date text.
- **NO COVER BY KEYBOARD EVER** (kuhy): while `viewInsetsOf(context).bottom > 0`
  the today-progress card and the logged rows are not built; they return when
  the keyboard closes. Field, suggestions, macros and action row sit fully
  above the keyboard with `maxScrollExtent == 0`, in normal and due mode, for
  a 320 dp and a 400 dp keyboard (`log_meal_keyboard_test.dart`). Do not fix
  an overflow by scrolling content under the keyboard.

## Logged rows and undo

After a Claude, check or catering log, a row (origin glyph, name, kcal and macro
dots, a 48 dp round undo, no countdown) shows under the action row until the
next meal is logged. Undo is `deleteEntry(id)` plus `publishAfterLog`, a
tombstone by id (several rows can be on screen, so not `undoLastToday`).

## Claude and photos

The sparkle talks to `ClaudeRelayClient` (`services/claude_relay_client.dart`),
injectable; `FakeClaudeRelayClient` drives the tests and `RtdbClaudeRelay`
(`claude_relay_firebase.dart`, assigned in `main.dart`) is the real transport,
described in [DOCS-claude-relay-phone.md](DOCS-claude-relay-phone.md). The request
id is a ULID and the logged entry's id is `uuid5` of it. A check-mark log while
a request is waiting withdraws it (`cancel`). A photo is **transient input**: `image_picker` scales it to
1024 px JPEG, the bytes are read into memory and the plugin's cache file is
deleted at once (`meal_photo_cleanup_io.dart`). It is never stored, put on a
`FoodEntry`, or synced; `repo_invariants_test.dart` asserts it structurally. The
camera runtime permission is requested before the camera opens.

Catering auto-log: [DOCS-kuchnia-wikinga-phone.md](DOCS-kuchnia-wikinga-phone.md).
