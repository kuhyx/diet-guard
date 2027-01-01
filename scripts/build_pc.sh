#!/bin/bash
# Builds the PC side in Dart into one folder:
#   FOLDER/diet_guard             the command line, the gate check, the worker
#   FOLDER/gate/diet_guard_gate   the lock window
#   FOLDER/skills/diet-food       what Claude reads before it estimates
# Usage: scripts/build_pc.sh FOLDER
set -euo pipefail
out="$(realpath -m "${1:?usage: scripts/build_pc.sh FOLDER}")"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

(cd packages/diet_guard_pc && dart pub get --enforce-lockfile)
(cd packages/diet_guard_gate && flutter build linux --release)

# The new folder comes whole, by a rename: a timer may start the gate now.
mkdir -p "$(dirname "$out")"
new="$(mktemp -d "$(dirname "$out")/.diet_guard.XXXXXX")"
trap 'rm -rf "$new"' EXIT
(cd packages/diet_guard_pc &&
    dart compile exe bin/diet_guard.dart -o "$new/diet_guard")
cp -r packages/diet_guard_gate/build/linux/x64/release/bundle "$new/gate"
mkdir "$new/skills"
cp -r skills/diet-food "$new/skills/diet-food"
chmod 755 "$new"
rm -rf "$out.old"
if [[ -e "$out" ]]; then mv "$out" "$out.old"; fi
mv "$new" "$out"
rm -rf "$out.old"
trap - EXIT
