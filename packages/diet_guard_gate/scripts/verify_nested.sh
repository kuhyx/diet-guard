#!/bin/bash
# Both versions of the gate on hidden X servers. See tool/verify_nested.dart.
# Needs: Xvfb, xdotool, setxkbmap, ImageMagick, faketime, and what the Python gate needs.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
built="$(mktemp -d)"
trap 'rm -rf "$built"' EXIT
../../scripts/build_pc.sh "$built/diet_guard"
dart run tool/verify_nested.dart "$built/diet_guard" "$@"
