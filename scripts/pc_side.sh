#!/bin/bash
# Which diet_guard the services of this PC run: the Dart one (the unit files
# name it) or the Python one, the way back. Both use the same files.
# Usage: scripts/pc_side.sh dart|python|status
# A lock that is on the screen now stays; the next tick takes the other one.
set -euo pipefail

readonly UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
readonly WORKER=diet-guard-claude.service

declare -rA COMMANDS=([gate]=gate [claude]=claude-worker [sync]=sync)

status() {
    local unit
    for unit in "${!COMMANDS[@]}"; do
        # What systemd would start, not what the files should say.
        if [[ "$(systemctl --user show -p ExecStart "diet-guard-$unit")" == *python* ]]; then
            echo "diet-guard-$unit: python"
        else
            echo "diet-guard-$unit: dart"
        fi
    done | sort
}

apply() {
    systemctl --user daemon-reload
    # The worker runs all day, so it has to start again.
    systemctl --user try-restart "$WORKER"
    status
}

case "${1:-}" in
    python)
        /usr/bin/python -c 'import diet_guard._cli, diet_guard._gatelock' || {
            echo "pc_side: /usr/bin/python has no diet_guard: run install.sh" >&2
            exit 1
        }
        for unit in "${!COMMANDS[@]}"; do
            folder="$UNITS/diet-guard-$unit.service.d"
            mkdir -p "$folder"
            printf '[Service]\nExecStart=\nExecStart=/usr/bin/python -m diet_guard %s\n' \
                "${COMMANDS[$unit]}" > "$folder/python.conf"
        done
        apply
        ;;
    dart)
        "$HOME/.local/lib/diet_guard/diet_guard" --help > /dev/null || {
            echo "pc_side: no program in ~/.local/lib/diet_guard: run install.sh" >&2
            exit 1
        }
        for unit in "${!COMMANDS[@]}"; do
            rm -f "$UNITS/diet-guard-$unit.service.d/python.conf"
            rmdir --ignore-fail-on-non-empty "$UNITS/diet-guard-$unit.service.d" 2> /dev/null || true
        done
        apply
        ;;
    status) status ;;
    *)
        echo "usage: scripts/pc_side.sh dart|python|status" >&2
        exit 2
        ;;
esac
