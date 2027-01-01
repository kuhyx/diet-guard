#!/bin/bash
# The gate must not stand still while the monitors sleep (perf.slow "slow wait:
# lock.frame", 32e8bb61). Runs the demo for 15 s as if they were dark, on a
# headless gamescope: nothing shows on the real screen. Xvfb cannot do this: it
# draws without the graphics card, and then no frame waits.
# Usage: verify_dark_monitors.sh [--old] [GATE_PROGRAM]
#   --old   wait for the monitor as before the fix: shows the fault
# Then checks on Xvfb that X can only copy the lock, never flip it.
# Needs gamescope, Xvfb, gcc and a graphics card. Ends with 2 when it cannot tell.
set -euo pipefail
tool="$(cd "$(dirname "${BASH_SOURCE[0]}")/../tool" && pwd)"
mode="A=1"
if [[ "${1:-}" == --old ]]; then
  mode="vblank_mode=2"
  shift
fi
gate="$(readlink -f "${1:-$HOME/.local/lib/diet_guard/gate/diet_guard_gate}")"
[[ -x "$gate" ]] || { echo "no gate at $gate" >&2; exit 2; }
for needed in gamescope gcc Xvfb; do
  command -v "$needed" >/dev/null || { echo "$needed is not installed" >&2; exit 2; }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -m 700 "$work/home" "$work/run"
gcc -shared -fPIC -o "$work/dark.so" "$tool/dark_monitors.c" \
  -Wl,--unresolved-symbols=ignore-all
cat >"$work/inside.sh" <<'INSIDE'
# The real screen: gamescope did not give one of its own.
[[ -n "$DISPLAY" && "$DISPLAY" != "$real_screen" ]] || exit 1
# Its own way to the screen leaves X out, and with X the wait.
unset WAYLAND_DISPLAY GAMESCOPE_WAYLAND_DISPLAY ENABLE_GAMESCOPE_WSI
export DISABLE_GAMESCOPE_WSI=1
env LD_PRELOAD="$work/dark.so" "$mode" \
  timeout -k 5 15 "$gate" --demo >"$work/log" 2>&1
INSIDE
export work gate mode real_screen="${DISPLAY:-none}"
env -u DISPLAY -u WAYLAND_DISPLAY -u XAUTHORITY -u I3SOCK \
  -u DBUS_SESSION_BUS_ADDRESS -u XDG_DATA_HOME -u XDG_CONFIG_HOME \
  -u XDG_STATE_HOME -u XDG_CACHE_HOME \
  HOME="$work/home" XDG_RUNTIME_DIR="$work/run" GATELOCK_RUNTIME_DIR="$work/run" \
  timeout -k 5 60 gamescope --backend headless -W 1280 -H 1024 -- \
  bash "$work/inside.sh" >"$work/gamescope.log" 2>&1 || true

touch "$work/log"
sent="$(grep -c '^PRESENT' "$work/log" || true)"
waits="$(grep -c '^PRESENT at a tick' "$work/log" || true)"
stalls="$(grep -c 'stood still' "$work/log" || true)"
longest="$(sed -n 's/^FRAME \([0-9]*\) ms$/\1/p' "$work/log" | sort -n | tail -n 1)"
echo "$sent frames sent to X, $waits waited for the monitor," \
  "$stalls stalls, longest frame ${longest:-?} ms"
if ((sent < 3)); then
  echo 'too few frames: this PC cannot show the fault' >&2
  tail -n 5 "$work/gamescope.log" "$work/log" >&2
  exit 2
fi
((waits == 0 && stalls == 0 && longest < 1000)) || exit 1

# A lock that does not wait must never be flipped onto the monitor (no_wait.h).
# gamescope redirects every window itself, so this needs a plain X server.
gcc -o "$work/may_flip" "$tool/may_flip.c" -lX11 -lXcomposite
Xvfb -displayfd 3 -screen 0 1280x1024x24 3>"$work/display" 2>/dev/null &
server=$!
trap 'kill "$server" 2>/dev/null; rm -rf "$work"' EXIT
for ((i = 0; i < 100; i++)); do [[ -s "$work/display" ]] && break; sleep 0.1; done
screen=":$(cat "$work/display")"
[[ "$screen" != : && "$screen" != "$real_screen" ]] || exit 2
rm -rf "$work/home" "$work/run"
mkdir -m 700 "$work/home" "$work/run"
env -u WAYLAND_DISPLAY -u XAUTHORITY -u I3SOCK -u DBUS_SESSION_BUS_ADDRESS \
  -u XDG_DATA_HOME -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u XDG_CACHE_HOME \
  HOME="$work/home" XDG_RUNTIME_DIR="$work/run" GATELOCK_RUNTIME_DIR="$work/run" \
  DISPLAY="$screen" timeout -k 5 30 "$gate" --demo >"$work/flip.log" 2>&1 &
lock=$!
code=2
for ((i = 0; i < 200 && code == 2; i++)); do
  sleep 0.1
  code=0
  said="$(DISPLAY="$screen" "$work/may_flip")" || code=$?
done
kill "$lock" 2>/dev/null || true
wait "$lock" 2>/dev/null || true
echo "$said"
exit "$code"
