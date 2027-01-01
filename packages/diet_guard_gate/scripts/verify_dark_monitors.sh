#!/bin/bash
# The gate must not stand still while the monitors sleep (perf.slow "slow wait:
# lock.frame", 32e8bb61). Runs the demo for 15 s as if they were dark; nothing
# is seen on the screen. It needs an X server with a GPU and DRI3, as :0 is: a
# hidden one draws without waiting. --old shows the fault.
# Usage: verify_dark_monitors.sh [--old] [GATE_PROGRAM]
set -euo pipefail
tool="$(cd "$(dirname "${BASH_SOURCE[0]}")/../tool" && pwd)"
mode=()
if [[ "${1:-}" == --old ]]; then
  mode=(vblank_mode=2)
  shift
fi
gate="${1:-$HOME/.local/lib/diet_guard/gate/diet_guard_gate}"
# GTK finds the cookie of the X server by HOME, which is another one here.
cookie="${XAUTHORITY:-$HOME/.Xauthority}"
home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
gcc -shared -fPIC -o "$home/dark.so" "$tool/dark_monitors.c" \
  -Wl,--unresolved-symbols=ignore-all
env HOME="$home" XDG_CACHE_HOME="$home/cache" XDG_STATE_HOME="$home/state" \
  XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" \
  GATELOCK_RUNTIME_DIR="$home" XAUTHORITY="$cookie" \
  LD_PRELOAD="$home/dark.so" "${mode[@]}" \
  timeout -k 5 15 "$gate" --demo >"$home/log" 2>&1 || true
frames="$(grep -c '^FRAME' "$home/log" || true)"
sent="$(grep -c '^PRESENT' "$home/log" || true)"
waits="$(grep -c '^PRESENT at a tick' "$home/log" || true)"
stalls="$(grep -c 'stood still' "$home/log" || true)"
echo "$frames frames, $sent sent to X, $waits waited for the monitor, $stalls stalls"
if ((frames < 10 || sent < 10)); then
  echo 'too few frames: this X server cannot show the fault' >&2
  exit 2
fi
((waits == 0 && stalls == 0))
