#!/bin/bash
# The full checks, run each night on this PC (no GitHub Actions). Every check
# runs even when an earlier one is red; the exit status names the red ones.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
failed=()

# exit 75 means the build queue is busy: ask again until the command has run.
check() {
	local name="$1" rc
	shift
	echo "== $name"
	while :; do
		rc=0
		"$@" || rc=$?
		((rc == 75)) || break
	done
	((rc == 0)) || failed+=("$name")
}

package_tests() { (cd "packages/$1" && dart analyze && dart test --reporter=compact); }
app_tests() { (cd app && flutter test --reporter=compact); }

scripts/ci_mirror.sh venv
export PATH="$PWD/.ci-mirror-venv/bin:$PATH"

check "pre-commit" env SKIP=dependency-freshness scripts/ci_mirror.sh precommit
check "pytest" scripts/ci_mirror.sh pytest -n auto -p no:sugar -q
check "shared package tests" package_tests diet_guard
check "PC package tests" package_tests diet_guard_pc
check "app tests" app_tests

if ((${#failed[@]})); then
	printf 'RED: %s\n' "${failed[*]}" >&2
	exit 1
fi
echo "all checks green"
