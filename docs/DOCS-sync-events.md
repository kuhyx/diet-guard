# PC sync events (`_sync_events.py` / `_sync_refresh.py`)

_Split out of `CLAUDE.md` to keep it under the repo's 15000-byte file cap._

On the PC, sync is event-driven — there is no periodic timer. These are the
two moments it runs, and the rules around them.

- **Before a lock** — `_cli_gate._should_lock` runs the cheap local
  `gate_is_due()` first and pulls *only* when a lock is otherwise due, so a
  meal just logged on the phone clears the lock and a not-due tick never
  touches the network. That pull is the **narrow** one
  (`_sync_refresh.pull_peer_logs`): peer logs only — no budget, no banks, no
  push. Only they answer "has a peer logged this slot?". ~84ms vs ~27s for a
  full tick, which must never sit in front of a fullscreen lock.
- **After a meal is logged** — `_sync_events.publish_after_log`, called from
  all three write paths (`_cli`, `_cli_gate`, `_mcp`). This is what stops the
  *phone* nagging for a slot already logged on the PC.
- The gate's publish lives in `cmd_gate` **after `MealGate.run()` returns**,
  never in the unlock handler: that runs on the Tk thread with the window up,
  so a hanging call would keep the user locked in behind a successful log. It
  also covers the "Synced from another device" unlock.
- **`gate --demo` publishes too** (the call sits after the `finally`). "Safe,
  closeable" means it cannot trap you at the keyboard, not that it is offline:
  demo already writes real entries through `log_meal` (only the *slot* is
  synthetic).
- `pull_shared_log()` is misnamed: it runs a *full* tick (pull, merge, re-sign,
  persist, **push**, budget, both food banks, the Body doc via `_sync_body`,
  and last the newest logged weight into `w` via `_phone_weight`).
  `_sync_refresh.pull_peer_logs()` is for anything a user waits on. What must
  follow every tick goes in `run_sync`, not `cmd_sync` (the PC never runs it).
- The PC tries a failed push again. `publish_after_log` makes the file
  `.publish_pending` first. A good push drops the file.
  The next gate tick finds the file and does the push again.
- The gate may wait its turn. Then `take_turn` pulls the logs.
  It reads the slots again. If you owe no slot, it shows no window.
- Claude's loop on the PC pulls the logs each 5 min too.
- Accepted trade: a PC neither logging nor locking does not pull.

## Four things start a phone sync

The phone runs a full sync (`runSync`) at four times.

- You start the app, or you leave it (`autoSync`).
- You log a meal (`syncPushTaskName`).
- You tap the sync sign on the `MealPlansScreen` page (`SyncButton`).
- The PC asks the phone to sync. It does not start the app's screen:

  `adb shell am broadcast -n com.kuhy.diet_guard_app/.SyncNowReceiver`

  Just `adb` can send this, since `SyncNowReceiver` asks for `android.permission.DUMP`.

The job that runs each 15 minutes does not sync the phone.
It just finds the meals you owe.
So a new meal plan on the PC needs one of the four.
