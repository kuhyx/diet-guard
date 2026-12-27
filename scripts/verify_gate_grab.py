#!/usr/bin/env python3
"""Live check: the gate's Tk loop never stalls for a second.

perf.slow "slow wait: tk.mainloop" (c890f31a21), two causes:

* Tk's ``grab -global`` blocks the event loop about 1 s each time another X
  client holds the grab, and the lock retries every 200 ms. gatelock asks X
  first, but only with python-xlib installed (``gatelock[randr]``).
* gatelock re-runs ``setxkbmap`` on the Tk thread every 30th second, and again
  on close; the X server takes 1-2 s to rebuild the keymap
  (``diet_guard._vt_guard`` moves both to a worker).
  Here a ``setxkbmap`` stand-in sleeps 1.5 s to make it happen.

This runs the real ``MealGate`` (hard mode, the production global grab) on a
private X server with a foreign client holding the global grab, and writes the
longest Tk loop gap in seconds, over 34 s (one re-assert falls in it), and the
close that restores VT switching.

    xvfb-run -a -s "-screen 0 1600x1200x24" python scripts/verify_gate_grab.py
    xvfb-run -a -s "-screen 0 1600x1200x24" python scripts/verify_gate_grab.py --no-xlib

    xvfb-run -a -s "-screen 0 1600x1200x24" python scripts/verify_gate_grab.py --vt-switch

``--vt-switch`` is the third cause (2026-12-23, 32.7 s): the night lockdown moved
the PC to tty1 and X stood still until the graphics driver had switched. It
freezes the gate for 3 s four times:

1. X stopped, with a terminal switch: only logged (gatelock 0.18.2).
2. X stopped, the window on the monitor: a ``pc.overload``, not the gate's
   (gatelock 0.18.5). On 2026-12-27 nouveau held X for up to 27 minutes at a
   time; gatelock 0.18.4 reports this one as the gate's ``perf.slow``.
3. The PC stood still (a made-up pressure file): a ``pc.overload`` too (0.18.3).
4. The gate's own Tk thread blocks: ``perf.slow``, with the call it stood in.

When the graphics card hangs, Xvfb hangs with it: add ``-extension GLX`` to its
options, and it leaves the card alone.

``--no-xlib`` hides python-xlib and ``--no-vt-guard`` skips the worker: each
reproduces its stall. Exit 0 only when the longest gap is under 1 s (the flags
are expected to fail). Refuses ":0".
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import threading
import time
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from diet_guard._gatelock import MealGate

# Test this checkout, not a diet_guard installed elsewhere on the path.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

LIMIT_S = 1.0
RUN_S = 34
TICK_MS = 100
FREEZE_S = 3

_HOLDER = """
import sys, tkinter as tk
r = tk.Tk(); r.geometry("200x100+0+0"); r.update(); r.grab_set_global()
print("held", flush=True)
r.after(int(sys.argv[1]) * 1000, r.destroy); r.mainloop()
"""


def _sandbox_gate() -> None:
    """Cut the gate off: no network, no real log, no credit self-close."""
    import diet_guard._gatelock as gatelock

    gatelock._pending_slots = lambda *, demo_mode: [480]
    gatelock.arm_credit_watch = lambda *_a, **_k: None
    gatelock.arm_peer_pull = lambda *_a, **_k: None
    gatelock.MealGate._autoload_delivery = lambda _self: None


def _vt_switch(tmp: Path) -> bool:
    """Freeze the gate four times: a VT switch, X's stall, the PC's, its own."""
    os.environ["XDG_STATE_HOME"] = str(tmp)
    from gatelock import error_report

    from diet_guard import _errors
    from diet_guard._gatelock import MealGate

    _sandbox_gate()
    active = tmp / "active"
    active.write_text("tty7\n", encoding="ascii")
    error_report.ACTIVE_VT = active
    group = tmp / "group"
    group.mkdir()

    def pressure(seconds: float) -> None:
        for name in ("cpu", "memory", "io"):
            total = round(seconds * 1e6) if name == "memory" else 0
            (group / f"{name}.pressure").write_text(
                f"full avg10=0 avg60=0 avg300=0 total={total}\n", encoding="ascii"
            )

    pressure(0)
    error_report._groups = lambda: [group]
    spool = tmp / "app-errors-spool" / f"{_errors.APP}.jsonl"
    display = os.environ["DISPLAY"].partition(":")[2].partition(".")[0]
    server = int(Path(f"/tmp/.X{display}-lock").read_text(encoding="ascii"))
    _errors.install()
    gate = MealGate(demo_mode=False)
    reports: list[list[dict[str, object]]] = []

    def stop_x(terminal: str) -> None:
        os.kill(server, signal.SIGSTOP)
        try:
            time.sleep(FREEZE_S)
            active.write_text(f"{terminal}\n", encoding="ascii")
        finally:
            os.kill(server, signal.SIGCONT)

    def block(stalled: float) -> None:
        def on_tk() -> None:
            time.sleep(FREEZE_S)
            pressure(stalled)

        gate.root.after(0, on_tk)
        time.sleep(FREEZE_S)

    def seen() -> None:
        time.sleep(2)
        lines = spool.read_text(encoding="utf-8") if spool.exists() else ""
        reports.append([json.loads(line) for line in lines.splitlines()])

    def all_four() -> None:
        time.sleep(2)
        stop_x("tty1")
        seen()
        stop_x("tty1")
        seen()
        block(FREEZE_S)
        seen()
        block(FREEZE_S)  # the total stands: the PC did not
        seen()

    worker = threading.Thread(target=all_four)
    gate.root.after(0, worker.start)
    gate.root.after(500, lambda: _close_after(gate, worker))
    gate.run()
    last = reports[-1]
    kinds = [report["kind"] for report in last]
    counts = [len(found) for found in reports]
    want = ([0, 1, 2, 3], ["pc.overload", "pc.overload", "perf.slow"])
    ok = (counts, kinds) == want and bool(last[-1].get("stack"))
    sys.stdout.write(
        f"freeze_s={FREEZE_S} reports after a VT switch, X's freeze, the PC's, the"
        f" gate's own: {counts} {kinds} ok={ok}\n"
    )
    for report in last:
        what = report.get("error") or f"{report.get('operation')} {report.get('stack')}"
        sys.stdout.write(f"{report['kind']}: {what}\n")
    return ok


def _close_after(gate: MealGate, worker: threading.Thread) -> None:
    """Close the gate once the worker is done (polled on the Tk thread)."""
    if worker.is_alive():
        gate.root.after(500, lambda: _close_after(gate, worker))
    else:
        gate.close()


def _measure(*, no_xlib: bool, no_vt_guard: bool) -> float:
    """Run the gate under the foreign grab; return its longest loop gap, s."""
    if no_xlib:
        sys.modules.update({"Xlib": None, "Xlib.display": None})
    import diet_guard._gatelock as gatelock

    if no_vt_guard:
        gatelock._vt_guard.install = lambda: None
    _sandbox_gate()

    holder = subprocess.Popen(
        [sys.executable, "-c", _HOLDER, str(RUN_S + 8)],
        stdout=subprocess.PIPE,
        text=True,
    )
    try:
        assert holder.stdout is not None
        holder.stdout.readline()
        gate = gatelock.MealGate(demo_mode=False)
        last = [time.monotonic()]
        worst = [0.0]

        def tick() -> None:
            now = time.monotonic()
            worst[0] = max(worst[0], now - last[0] - TICK_MS / 1000)
            last[0] = now
            gate.root.after(TICK_MS, tick)

        gate.root.after(TICK_MS, tick)

        def close_timed() -> None:
            # Closing restores VT switching (setxkbmap) inside a Tk callback.
            began = time.monotonic()
            gate.close()
            worst[0] = max(worst[0], time.monotonic() - began)

        gate.root.after(RUN_S * 1000, close_timed)
        gate.run()
        return worst[0]
    finally:
        holder.kill()


def main() -> int:
    """Run the check and write the seconds."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-xlib", action="store_true", help="reproduce grab stall")
    parser.add_argument(
        "--no-vt-guard", action="store_true", help="reproduce setxkbmap stall"
    )
    parser.add_argument(
        "--vt-switch", action="store_true", help="freeze X, as a terminal switch does"
    )
    args = parser.parse_args()
    if os.environ.get("DISPLAY", ":0") == ":0":
        sys.stderr.write("refusing to run on DISPLAY :0; use xvfb-run\n")
        return 2
    tmp = Path(tempfile.mkdtemp(prefix="diet-guard-grab-"))
    os.environ["HOME"] = str(tmp)
    # Its own claims: with the PC's, it waits behind a real lock that is open.
    os.environ["GATELOCK_RUNTIME_DIR"] = str(tmp / "gatelock")
    fake = tmp / "bin"
    fake.mkdir()
    (fake / "setxkbmap").write_text("#!/bin/sh\nsleep 1.5\n", encoding="utf-8")
    (fake / "setxkbmap").chmod(0o755)
    os.environ["PATH"] = f"{fake}{os.pathsep}{os.environ['PATH']}"
    if args.vt_switch:
        return 0 if _vt_switch(tmp) else 1
    worst = _measure(no_xlib=args.no_xlib, no_vt_guard=args.no_vt_guard)
    ok = worst < LIMIT_S
    sys.stdout.write(
        f"worst_gap_s={worst:.3f} xlib={not args.no_xlib} "
        f"vt_guard={not args.no_vt_guard} ok={ok}\n"
    )
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
