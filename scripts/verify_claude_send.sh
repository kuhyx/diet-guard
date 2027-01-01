#!/bin/bash
# Live check for perf.slow "slow wait: claude.estimate" (578a7554).
#
# Times the phone's "Ask Claude" spinner (tap -> request stored on the relay)
# with the real RtdbClaudeRelay against the live RTDB, cold and warmed, and
# fails if any is 1 s or more. Signs in and unlocks as the PC worker does;
# the request ids are not ULIDs, so the worker never serves them (no Claude
# run, no meal logged), and every node is deleted afterwards.
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
creds="$(cd "$repo/packages/diet_guard_pc" && dart run tool/claude_send_live_creds.dart)"
DG_LIVE_DB="$(sed -n 's/^DB=//p' <<<"$creds")"
DG_LIVE_TOKEN="$(sed -n 's/^TOKEN=//p' <<<"$creds")"
DG_LIVE_KEY="$(sed -n 's/^KEY=//p' <<<"$creds")"
export DG_LIVE_DB DG_LIVE_TOKEN DG_LIVE_KEY
cd "$repo/app"
flutter test live_test/claude_send_live_test.dart --reporter=expanded 2>&1 |
    grep -E 'claude.estimate live|All tests passed|Some tests failed|Expected|Actual|Error'
