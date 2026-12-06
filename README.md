# `diet_guard` locks the desk until you log a meal

This gate locks the desktop until you log a meal.
The day has four meal slots: `08:00`, `12:00`, `16:00`, and `20:00`.
A slot that ends with no meal turns the lock on.
It also tracks a sealed budget of calories and macros for each day.

## This script sets it up

```bash
bash install.sh
```

The script puts the package and the code it needs in `site-packages`.
It picks the user `site-packages` of the main Python on the PC.
The `systemd` job calls `/usr/bin/python` straight and skips the `venv` (see `CLAUDE.md`).
The script also sets up the `systemd` user timer.
It seals your budget for each day.
Then it locks the budget file, so no one can change it.

## These calls run the app

```bash
python -m diet_guard init          # it runs once: it works out the budget for this day and seals it
python -m diet_guard gate --demo   # it tests the lock window, and you can shut it with no harm
python -m diet_guard averages      # it shows the mean kcal of each week and month next to the budget
```

### `averages` shows the mean of each week and month

`averages` prints the mean kcal per day for four spans of time.
It shows the mean for this week, last week, this month, and last month.
It gives each one a tag: **`under`**, **`slightly over`**, or **`very over`**.

Three rules keep that count true.
The phone app and the History tab of the gate use all three too:

- The mean counts **the days you logged, and no more**.
  The mean does not count an empty day as a day with no food.
  Else each gap in the log would give the tag "`well under budget`".
- The yard stick takes **the mean of the budgets of those same days**.
  It does not take the budget of this day.
  So a new budget never puts a past week in a new band.
  The same thing makes the chart of days use `.budget_history`.
- **The mean skips the day of the run.**
  Each span takes the day before this one as its last day.
  You may have logged just half of this day.
  That day would drag the mean far, and it could flip the band.
  So on a Monday, "this week" shows no logged days yet.
  It does not show a count that looks too good.

The bands share their bounds with the chart of days.
The first band holds a day at or `under` the budget.
The next band holds days up to `20%` more.
The last band holds more than `20%` more.
So a span and the cells of its days use one sense of "`over`".

The timer runs the gate on its own, each `~15` minutes.
Once you install it, you need not run it by hand.

## The MCP server lets an agent log your meals

The app ships an optional [MCP](https://modelcontextprotocol.io) server.
It lets an MCP client ask what you ate this day.
Claude Code and its sub agents can play that role.
That client can also log meals through typed tools.
It does not need to call the CLI through a shell.
The server has its own `venv` (`~/.venvs/diet-guard-mcp`).
The CLI calls the main Python of the PC.
That Python needs few other kits.
So the `mcp` kit can't change that lean Python path.

The server gives these tools:

- `get_status` shows the kcal and macros you ate this day.
  It shows the *band* of the day: `on track`, `approaching limit`, or `OVER BUDGET`.
  It shows no band when no one has sealed a budget.
  It also lists the meal slots that are due, logged, and on now.
- `list_today` lists the meals you logged this day.
  For each meal it gives the text, the kcal, and the macros.
  It also gives the source and the slot of each meal.
- `get_slots` gives the fixed meal slots of the day.
  It also names the slot that is on now.
- `get_averages` gives the mean kcal per day for four spans.
  It gives the mean for this week, last week, this month, and last month.
  It gives each one its band (`under` / `slightly_over` / `very_over`).
  It gives back just the kcal you ate and the band.
  It never gives back the mean *budget* of the span.
- `log_meal(description, grams=, kcal=, protein=, carbs=, fat=, slot=, confirm=False)` holds a **gate on each write**.
  With `confirm=False`, it shows the food facts and the slot that it would use.
  In that mode it does not change a thing.
  Just `confirm=True` adds the entry.
  The tool code holds the gate.
  No one should put this tool on the list that needs no ask.
  Else the client could skip your yes in its "yes to all" mode.

The read tools never show the raw budget of each day, by design.
They show just the band.
They also hide the sealed `.budget` file and the shared HMAC key.
They hide the sync key too.
The design keeps the budget out of sight.

This script sets up the server:

```bash
bash scripts/setup_mcp.sh   # it makes the `venv` and installs `diet_guard[mcp]`
```

Then you start Claude Code once more in this repo.
You then give your yes to the MCP server.
The `.mcp.json` file holds that server for the repo.

## The app sends each error to one shared queue

The app sends these errors to the shared `app-errors` queue as app `diet-guard-gate`:

- It sends each error that no code has caught.
- It sends each error in a thread.
- It sends each error in a `Tk` call back.
- It sends each freeze of the gate window that lasts more than `1 s`.

It sends them through `gatelock.error_report` (`diet_guard/_errors.py`).
The CLI installs that hook.
The `app-errors` timer on the PC reads each one.
It turns each one into a task on the `todoImplementer` board.
The `DOCS-app-errors.md` file in `kuhyx/utils` tells you more.
The app shows none of this on the screen.
The Flutter app sends its own errors, as `diet-guard`.

## These steps build and test the app

```bash
python -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/pre-commit install && .venv/bin/pre-commit install --hook-type pre-push
.venv/bin/python -m pytest diet_guard/tests/ --cov=diet_guard --cov-branch --cov-fail-under=100
```

`CLAUDE.md` holds the facts on the time plan.
It also lists the traps of a live deploy.
`docs/DOCS-design.md` holds the first plan of what the app should do.
