#!/bin/bash
# ============================================================================
# ci_mirror.sh — the full gates, run before a push.
#
# Why: the installed pre-commit hook only checks *staged* files, and the local
# dev environment already has every dependency installed. A full run uses
# `pre-commit run --all-files` and a fresh environment from requirements.txt,
# which catches missing runtime deps, lint debt and order-dependent flakes.
#
# The stages:
#   1. a venv built ONLY from requirements.txt, rebuilt only when requirements.txt
#      changes (hash-gated so day-to-day pushes stay fast);
#   2. `pre-commit run --all-files`;
#   3. `python -m pytest` inside that clean venv;
#   4. `dart analyze` + `dart test` for both folders in packages/, then
#      `flutter analyze` + `flutter test` for the companion app in app/.
#
# The app is gated here rather than only by pre-commit because pre-commit has
# no Dart hooks at all: without this, the app's tests were never run by
# anything automatic, and a red app/ could be pushed with a green gate.
#
# Runs on demand (`scripts/check_gate_stamp.sh full`, pre-commit's manual
# stage); scripts/nightly.sh uses its stages too. It left the pre-push path on 2026-09-20: 10+ minutes
# per push under the resource cap, for work finish_auto.sh had just done.
# ============================================================================

set -euo pipefail

# Requirements file may be overridden (e.g. testsAndMisc uses meta/…).
REQUIREMENTS_FILE="${REQUIREMENTS_FILE:-requirements.txt}"
readonly REQUIREMENTS_FILE

ROOT="$(git rev-parse --show-toplevel)"
readonly ROOT
cd "$ROOT"

readonly APP_DIR="$ROOT/app"
readonly VENV_DIR="$ROOT/.ci-mirror-venv"
readonly HASH_FILE="$VENV_DIR/.requirements.sha256"
readonly REQ_PATH="$ROOT/$REQUIREMENTS_FILE"

log() { printf 'ci-mirror: %s\n' "$1" >&2; }

fail() {
    log "FAILED — $1"
    log "Fix the above before pushing."
    exit 1
}

require_file() {
    if [[ ! -f "$REQ_PATH" ]]; then
        fail "requirements file not found: $REQ_PATH"
    fi
}

# Rebuild the venv only when requirements.txt changed since the last build.
ensure_venv() {
    local current stored
    current="$(sha256sum "$REQ_PATH" | cut -d' ' -f1)"
    stored=""
    if [[ -f "$HASH_FILE" ]]; then
        stored="$(cat "$HASH_FILE")"
    fi

    if [[ -x "$VENV_DIR/bin/python" && "$current" == "$stored" ]]; then
        log "venv up to date (requirements.txt unchanged)"
        return
    fi

    log "requirements.txt changed — rebuilding clean venv"
    rm -rf "$VENV_DIR"
    python3 -m venv "$VENV_DIR"
    "$VENV_DIR/bin/python" -m pip install --quiet --upgrade pip \
        || fail "pip self-upgrade in the clean venv"
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$REQ_PATH" \
        || fail "pip install -r $REQUIREMENTS_FILE (a dep may be undeclared)"
    printf '%s' "$current" > "$HASH_FILE"
    log "clean venv ready"
}

run_precommit_all_files() {
    log "pre-commit run --all-files"
    pre-commit run --all-files || fail "pre-commit --all-files"
}

run_pytest_clean_venv() {
    log "pytest in the clean venv"
    # Under xvfb-run, exactly as python-tests.yml does. The gate's real-Tk
    # tests walk a focus ring via tk_focusNext, which consults mapped-ness
    # and real focus: on a developer's live display the window never takes
    # focus and the ring collapses to one widget, so TestRealFocusRing fails
    # here. Mirroring the workflow's display is the whole
    # point of this script -- without it the mirror reports red on a green
    # tree, which is worse than not mirroring at all.
    if ! command -v xvfb-run >/dev/null 2>&1; then
        fail "xvfb-run is not on PATH (install xorg-server-xvfb); the real-Tk
gate tests need the same virtual display the Tests workflow gives them"
    fi
    xvfb-run -a -s "-screen 0 1600x1200x24" \
        "$VENV_DIR/bin/python" -m pytest "$@" \
        || fail "pytest (clean requirements.txt venv)"
}

# Run flutter with the calling git hook's environment stripped.
#
# `git push` exports GIT_DIR (and friends) to its hooks, and the flutter tool
# shells out to git to identify its own SDK. With GIT_DIR set it reads THIS
# repository instead of /opt/flutter: `flutter --version` then reports our
# HEAD as the framework revision and our URL as the repository, pub resolves
# the SDK as `0.0.0-unknown`, every version constraint fails, and the wrong
# answer is written into flutter's own version cache for the next caller.
flutter_clean_env() {
    env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_PREFIX \
        -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY flutter "$@"
}

# Gate the Flutter companion app the same way: analyze (pre-commit has no Dart
# hooks) then the full test suite. Deliberately fails rather than skips when
# flutter is missing -- a gate that quietly passes on a machine without the
# toolchain is the same as no gate.
require_app() {
    if [[ ! -f "$APP_DIR/pubspec.yaml" ]]; then
        log "no app/pubspec.yaml — skipping the Flutter gates"
        return 1
    fi
    if ! command -v flutter >/dev/null 2>&1; then
        fail "flutter is not on PATH but app/ exists (cannot verify the app)"
    fi
}

run_flutter_analyze() {
    require_app || return 0
    log "flutter analyze (app/)"
    (cd "$APP_DIR" && flutter_clean_env analyze) || fail "flutter analyze"
}

run_flutter_test() {
    require_app || return 0
    log "flutter test (app/)"
    (cd "$APP_DIR" && flutter_clean_env test) || fail "flutter test"
}

# The pure Dart packages (what the app and the PC programs share, and the PC
# side), then the lock window of the PC, which is a Flutter one.
run_package_test() {
    local package
    for package in diet_guard diet_guard_pc; do
        log "dart analyze + dart test (packages/$package)"
        (cd "$ROOT/packages/$package" && dart pub get && dart analyze && dart test) \
            || fail "packages/$package"
    done
    log "flutter analyze + flutter test (packages/diet_guard_gate)"
    (cd "$ROOT/packages/diet_guard_gate" && flutter_clean_env analyze \
        && flutter_clean_env test) || fail "packages/diet_guard_gate"
}

run_flutter_gates() {
    run_package_test
    run_flutter_analyze
    run_flutter_test
}

# Bucket I of N of the app's test files (every N-th, sorted), so the N buckets
# partition the suite exactly. Each bucket stays under the 60 s action cap:
# at 6 buckets of 25 files one took 39 s alone and 63-67 s when the machine
# was busy (2026-11-21), so there are 12 (about 13 files each). Add hooks,
# not files per hook, when the suite grows; a lone file costs about 3 s.
run_flutter_test_shard() {
    [[ ${1:-} =~ ^([0-9]+)/([1-9][0-9]*)$ ]] || fail "flutter-test --shard wants I/N, got '${1:-}'"
    local index=${BASH_REMATCH[1]} total=${BASH_REMATCH[2]} hooks i=0 file
    local -a files=()
    hooks="$(grep -c '^      - id: ci-mirror-flutter-test-[0-9]' "$ROOT/.pre-commit-config.yaml" || true)"
    ((total == hooks && index < total)) \
        || fail "shard $index/$total does not match the $hooks ci-mirror-flutter-test-N hooks"
    require_app || return 0
    while IFS= read -r file; do
        if ((i % total == index)); then
            files+=("${file#"$APP_DIR"/}")
        fi
        i=$((i + 1))
    done < <(find "$APP_DIR/test" -name '*_test.dart' | LC_ALL=C sort)
    ((${#files[@]} > 0)) || fail "flutter test shard $index/$total has no test files"
    log "flutter test shard $index/$total (${#files[@]} files)"
    # A private TMPDIR per shard: on the shared /tmp a shard stalled at ~2 s of
    # CPU for 15+ minutes (2026-11-21, held a build slot past 60 s) while the
    # same shard with its own TMPDIR finished in well under a minute.
    # Two test isolates, not flutter's default of one per spare core: at the
    # default a shard peaked at 3.9 GiB and was OOM-killed inside capped.sh's
    # 2 GiB scope; at 4 it still hit 2 GiB and was killed now and then; at 2
    # it peaks at 1.8 GiB and runs in ~22 s (2026-11-21).
    local tmp status=0 concurrency=${FLUTTER_TEST_CONCURRENCY:-2}
    tmp="$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/diet-guard-flutter-test.XXXXXX")"
    (cd "$APP_DIR" && TMPDIR="$tmp" flutter_clean_env test --concurrency="$concurrency" "${files[@]}") || status=$?
    rm -rf -- "$tmp"
    ((status == 0)) || fail "flutter test shard $index/$total"
}

# No phase argument (or pytest options) runs everything, as the nightly run does.
main() {
    require_file
    case "${1:-all}" in
        venv) ensure_venv ;;
        precommit) run_precommit_all_files ;;
        pytest)
            shift
            ensure_venv
            run_pytest_clean_venv "$@"
            ;;
        package-test) run_package_test ;;
        flutter-analyze) run_flutter_analyze ;;
        flutter-test)
            [[ "${2:-}" == "--shard" ]] || fail "usage: ci_mirror.sh flutter-test --shard I/N"
            run_flutter_test_shard "${3:-}"
            ;;
        *)
            [[ "${1:-}" == "all" ]] && shift
            ensure_venv
            run_precommit_all_files
            run_pytest_clean_venv "$@"
            run_flutter_gates
            ;;
    esac
    log "gates passed locally — safe to push"
}

main "$@"
