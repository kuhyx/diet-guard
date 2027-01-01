#!/bin/bash
# ============================================================================
# Deploy main everywhere it runs on this PC, then prove it.
#
#   1. Pull the durable clone the gate timer runs from (editable install).
#   2. Reinstall it into system Python's user site: diet-guard-gate.service
#      runs /usr/bin/python, not a venv (CLAUDE.md, the 2026-06-19 outage).
#   3. Rebuild and reinstall the desktop app package (app/install_arch.sh),
#      when app/ or packages/ changed since the last install or the package is another
#      version.
#   4. Restart the long-running Claude worker so it loads the new code (the
#      gate is a oneshot timer and picks it up on its next tick).
#
# The phone APK ships through CI (release-apk.yml) and phone_deploy.sh.
# Idempotent; exits non-zero unless every health check passes.
# ============================================================================

set -euo pipefail

readonly REPO="$HOME/src/diet-guard"
readonly PY=/usr/bin/python3
readonly UTILS="$HOME/src/utils"
readonly APP_MARKER="$HOME/.local/state/diet-guard/app_tree"

fail() {
    echo "deploy: $*" >&2
    exit 1
}

git -C "$REPO" pull --ff-only
# pip clones utils once for each of its packages: 7 times 3.5 s from GitHub, so
# git takes these clones from the checkout on this PC (28 s -> 10 s).
utils_here=()
if git -C "$UTILS" fetch -q --tags origin 2>/dev/null; then
    utils_here=(GIT_CONFIG_COUNT=1 "GIT_CONFIG_KEY_0=url.$UTILS/.git.insteadOf"
        GIT_CONFIG_VALUE_0=https://github.com/kuhyx/utils)
fi
env "${utils_here[@]}" "$PY" -m pip install --user --break-system-packages -q -e "$REPO"

want="$(sed -n 's/^version:[[:space:]]*\([^+]*\).*/\1/p' "$REPO/app/pubspec.yaml")"
desktop_version() { pacman -Q diet-guard-app 2>/dev/null | awk '{print $2}'; }
# Not committed: a build of edited files must not count as the commit's build.
app_tree="$(git -C "$REPO" rev-parse HEAD:app HEAD:packages | sha1sum | cut -d' ' -f1)"
[[ -z "$(git -C "$REPO" status --porcelain -- app packages)" ]] || app_tree=edited
if [[ "$app_tree" != edited && "$(cat "$APP_MARKER" 2>/dev/null)" == "$app_tree" \
    && "$(desktop_version)" == "$want-1" ]]; then
    echo "deploy: desktop app unchanged since its last install (tree ${app_tree:0:10}); build skipped"
else
    (cd "$REPO/app" && bash install_arch.sh)
    mkdir -p "$(dirname "$APP_MARKER")"
    echo "$app_tree" > "$APP_MARKER"
fi
readonly WORKER=diet-guard-claude.service
worker_on=false
if systemctl --user is-enabled --quiet "$WORKER"; then
    worker_on=true
    systemctl --user restart "$WORKER"
fi

# Health: the gate's own interpreter imports the code the timer will run...
"$PY" -c 'import diet_guard._cli, diet_guard._errors, diet_guard._gatelock, Xlib.display' \
    || fail "system python cannot import the gate"
systemctl --user is-enabled --quiet diet-guard-gate.timer \
    || fail "diet-guard-gate.timer is not enabled"
if "$worker_on"; then
    sleep 3 # a worker that crashes on import dies within a second or two
    systemctl --user is-active --quiet "$WORKER" || fail "$WORKER did not stay up"
fi
# ...and the desktop package is the version this checkout builds.
have="$(desktop_version)"
[[ "$have" == "$want-1" ]] || fail "desktop app is $have, want $want-1"
echo "deploy: ok (gate imports, timer enabled, worker restarted=$worker_on, desktop app $have)"
