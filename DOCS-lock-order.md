# Lock order

Two or more locks can claim the screen at once.
Then `gatelock` shows the lock with the top rank first.
Each lock below it waits, and it shows no window.
It shows its window once you clear each lock above it.
`kuhy` set this list on 2026-11-21.
He put `cs2` last on 2026-12-14.

| Order | Lock | gatelock app | Rank | Repo |
|---|---|---|---|---|
| 1 | workout | screen_locker | 200 | screen-locker |
| 2 | book | book_guard | 175 | book-guard |
| 3 | tutor | tutor_gate | 150 | tutor |
| 4 | diet | diet_guard | 130 | diet-guard |
| 5 | focus | focus_guard | 128 | focus-guard |
| 6 | leetcode | leetcode_guard | 125 | leetcode-guard |
| 7 | cs2 | cs2_guard | 120 | cs2-coach |

The `cs2` lock takes the last place, right after the `leetcode` lock.
He calls it "the last one to do in the queue".
Each repo sets its rank in its own code, not in `gatelock`.
So a new rank needs no new `gatelock` tag.
Each repo keeps a copy of this file.
Its tests catch a rank that does not match its row here.
A rank change must fix this table and all the copies too.

Not in the table:

- The wake alarm (300) outranks everything.
- The evening chain (`gatelock.evening_chain`) runs its rungs one at a time,
  in the order book, tutor, LeetCode. Its book rung locks at 150, which ties
  the tutor. Ranks only order locks that are due at the same moment.
- `tutor/gate.py --day` shows the `tutor` lock by day too.
  It starts one minute before the `cs2` lock, so the `cs2` lock waits.
  It has no end button. The day's `tutor` time clears it.
- All of these lock with a global grab and VT switching disabled, so no
  higher rank is ever a weaker lock. `gatelock/scripts/verify_all_lockers.py`
  checks this order on a private X server.
