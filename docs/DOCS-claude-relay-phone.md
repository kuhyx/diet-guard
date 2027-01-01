# The phone's side of the Claude relay

Code in `app/lib/services/claude_relay_*.dart`; the other half of [the contract](DOCS-claude-relay.md).


`RtdbClaudeRelay` implements the screen's `ClaudeRelayClient`; the wire is
`claude_relay_wire.dart`, gated by the fixture
(`app/test/services/claude_relay_contract_test.dart`). The fixture's
`key_hex` is the cipher key itself, which is what `E2eKey.cipher()` hands out
on both devices; the phone gets it through `openDietGuardCipher`, the same
keystore passphrase and header as the log sync (locked = `SyncLockedException`
= the lock glyph on the sparkle).

- `rid` is a ULID made on the phone (`newRequestId`); the entry id is
  `uuid5(entry_id_namespace, rid)` (`claudeEntryId`), computed before any
  answer. A result whose `entry_id` differs is refused, so undo (a tombstone on
  that id) and the logged row always address the entry the PC wrote.
- The phone PUTs `requests/<rid>/req` with `created = {".sv": "timestamp"}`,
  then lists the node's child keys (shallow: the photo is never re-read) every
  1 s, every 5 s after 30 s. No `claim` within 3 s: queued (hourglass), the
  same stream keeps waiting, up to 15 min. A `result` is opened, the node
  `requests/<rid>` is deleted, and the event is shown.
- `ClaudeRelaySent` stops the spin once the `PUT` lands.
  Then the PC does the slow part, and the phone shows `hourglass_bottom`.
- `RtdbClaudeRelay` gets the key and the `session` once, then keeps both.
  `warmUp` gets them while you type, so a tap just seals and sends.
  A send that fails drops them, so the next send gets them fresh.
  The check `scripts/verify_claude_send.sh` tests the spin with a live send.
  The spin must take less than `1 s`.
- Fail closed, visibly (error glyph): a body that breaks section 2 (checked
  first, nothing is sent), a failed PUT, three failed polls in a row, a result
  that does not open or is malformed, an entry id mismatch, the node vanishing.
- **Withdrawing.** A local check-mark log while a request is in flight or queued
  calls `cancel(rid)`: one read with `X-Firebase-ETag`, then a `DELETE` with
  `if-match`. A claim written in between changes the ETag and turns the delete
  into a 412, so "unclaimed" is decided atomically. If it was claimed the PC
  *will* log the meal; that race is accepted. The phone keeps the stream open so
  the second meal still shows as a row with an undo instead of arriving unseen.

## Your phone can guess a meal

On your phone, `PhoneFallbackRelay` guards each meal you send.
It asks the PC first, then Claude on the phone.
It asks the small model on your phone last.
The Claude app gives us both, through the `phone_claude` code.
You find our code in `app/lib/services/phone_*.dart`.

It asks the phone just when the PC can't log the meal:

- The PC got no request, since you had no key or net.
- The PC sent you `estimate_failed` or `estimate_timeout`.
- You have not typed your sync key yet.
- No PC took the request, and the phone took it back.

If the phone can't take it back, it skips the guess.

The phone does not log its own guess.
It puts the guess in the form for you to check.
You tap `Log meal` to save it.
One meal keeps one `rid`, if you tap send twice.
So the log holds that meal just once.
Once you log it by hand, the phone drops the job.
The PC gate counts it like any meal from your phone.

The phone gives each guess the same test.
The `source` field tells you who made the guess.
It reads `claude`, `phone claude`, or `phone model`.
You can trust the small `phone model` less.
The row tells you this too, and sync sends it to the PC.
The app never saves or sends your shot to sync.

If the phone fails, it gives the meal to the PC.
The app keeps a note with your text on disk.
The app makes no row from this note.
You may close the screen or kill the app.
At the next start, the app puts your text back in the form.
It does this just on the same day.
You tap `Log meal` to save it.
At each start, the app also stops the old phone job.
The PC keeps a shot that waits for it.
We give the PC and the phone the same rules.
We build `app/assets/phone_meal_prompt.json` in `packages/diet_guard_pc` with `dart run tool/phone_meal_prompt.dart`.
