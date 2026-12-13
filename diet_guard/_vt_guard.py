"""Keep gatelock's periodic VT re-assert off the Tk thread.

gatelock's recovery loop re-runs ``setxkbmap -option srvrkeys:none`` on the Tk
thread every 30th one-second tick, with no timeout. The X server rebuilds the
whole keymap for it, which takes 1-2 s on a busy PC, and the fullscreen gate
froze for that long: ``perf.slow: slow wait: tk.mainloop`` (c890f31a21). The
timer fires the gate on the quarter hour, when other timers load the box.

This module sends that one call to a worker thread. Nothing is weakened:

* VT switching stays disabled for the whole lock. The first disable (at
  arming, before ``mainloop``) is untouched and still runs inline.
* The re-assert still runs on gatelock's schedule. Only the wait moves.
* Restore waits for a re-assert in flight and bars any later one, so a late
  worker can never turn VT switching back off after the lock closed. It runs
  on a non-daemon worker, which the interpreter joins before exit.

Installed once, in production mode, before the lock window is built.
"""

from __future__ import annotations

import importlib
import logging
import shutil
import subprocess
import threading
from typing import Final

from gatelock._vt import restore_vt_switching

__all__ = ["install", "reassert_in_background", "restore_after_reassert"]

_logger: Final = logging.getLogger(__name__)

#: A hung ``setxkbmap`` must not pin the worker, or the restore, forever.
_TIMEOUT_SECONDS: Final = 10

#: Held by the one worker in flight. A second request while it runs is dropped:
#: the next 30 s tick asks again, and one pass already covers it.
_IN_FLIGHT: Final = threading.Lock()


class _State:
    """Whether VT switching was restored (the lock is over), and by whom."""

    restored = False
    restorer: threading.Thread | None = None


def _disable_now() -> None:
    """Run ``setxkbmap -option srvrkeys:none``; hold ``_IN_FLIGHT`` already."""
    try:
        if _State.restored:
            return
        setxkbmap = shutil.which("setxkbmap")
        if setxkbmap is None:
            _logger.warning("setxkbmap not found; VT switching stays enabled")
            return
        try:
            subprocess.run(
                [setxkbmap, "-option", "srvrkeys:none"],
                check=False,
                timeout=_TIMEOUT_SECONDS,
            )
        except (subprocess.TimeoutExpired, OSError) as exc:
            _logger.warning("VT re-assert did not finish; next tick retries: %s", exc)
    finally:
        _IN_FLIGHT.release()


def reassert_in_background() -> bool:
    """Re-disable VT switching on a worker thread; never block the caller.

    Returns:
        True once the re-assert is running or one already is.
    """
    if not _IN_FLIGHT.acquire(blocking=False):
        return True
    thread = threading.Thread(target=_disable_now, name="vt-reassert", daemon=True)
    try:
        thread.start()
    except RuntimeError:
        _IN_FLIGHT.release()
        raise
    return True


def _restore_now() -> None:
    """Wait for a re-assert in flight, then re-enable VT switching."""
    with _IN_FLIGHT:
        restore_vt_switching()


def restore_after_reassert() -> None:
    """Re-enable VT switching once any re-assert in flight is done.

    The flag is set first, so no worker can disable VT after this. The restore
    itself (a 1-2 s ``setxkbmap``) runs on a non-daemon worker: Python joins it
    before the process exits, so VT switching is back whatever happens, and the
    Tk close callback does not stall. A repeat call (gatelock also registers
    this for ``atexit``) has nothing left to do. With no thread to be had (the
    interpreter is already shutting down) it restores inline.
    """
    _State.restored = True
    if _State.restorer is not None:
        return
    thread = threading.Thread(target=_restore_now, name="vt-restore", daemon=False)
    try:
        thread.start()
    except RuntimeError:
        _restore_now()
        return
    _State.restorer = thread


def install() -> None:
    """Route gatelock's periodic re-assert and its restore through this module."""
    _State.restored = False
    _State.restorer = None
    recovery = importlib.import_module("gatelock._recovery")
    window = importlib.import_module("gatelock._window")
    recovery.disable_vt_switching = reassert_in_background
    window.restore_vt_switching = restore_after_reassert
