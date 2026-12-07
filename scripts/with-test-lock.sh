#!/bin/bash
# Usage: scripts/with-test-lock.sh [--expect <minutes> --why <text>] [--may-idle <why>] <command...>
# Runs a test command of your own (a swift test, say) behind the lock scripts/ci.sh takes, so it doesn't run beside
# another test run on this Mac (scripts/lib/test-lock.sh). It runs in the directory it was started from.
#
# A run meant to hold the lock longer than scripts/test-lock-watch.sh allows its kind (a measurement over thousands of
# files, a long fuzz) says so with --expect and why; one that may wait with no CPU on purpose (a measurement letting
# the Mac settle) says so with --may-idle. Both go into the lock file, where the watch and a run that waits read them,
# so the run isn't taken for a stuck one and stopped. A run that needs neither passes neither.
set -uo pipefail
usage() {
    echo "usage: scripts/with-test-lock.sh [--expect <minutes> --why <text>] [--may-idle <why>] <command...>" >&2
    exit 2
}
expect="" why="" may_idle=""
while [ $# -gt 0 ]; do
    case "$1" in
        --expect) [ $# -ge 2 ] || usage; expect="$2"; shift 2 ;;
        --why) [ $# -ge 2 ] || usage; why="$2"; shift 2 ;;
        --may-idle) [ $# -ge 2 ] || usage; may_idle="$2"; shift 2 ;;
        --) shift; break ;;
        *) break ;;
    esac
done
[ $# -gt 0 ] || usage
if [ -n "$expect" ] && ! [[ "$expect" =~ ^[1-9][0-9]*$ ]]; then
    echo "--expect takes a whole number of minutes, not \"$expect\"." >&2
    exit 2
fi
if [ -n "$expect" ] && [ -z "$why" ]; then
    echo "--expect needs --why: whoever finds the lock held that long reads why." >&2
    exit 2
fi
if [ -z "$expect" ] && [ -n "$why" ]; then
    echo "--why goes with --expect." >&2
    exit 2
fi
# shellcheck source=lib/test-lock.sh
source "$(dirname "$0")/lib/test-lock.sh"
BROWSEY_TEST_EXPECT_MINUTES="$expect" BROWSEY_TEST_EXPECT_WHY="$why" BROWSEY_TEST_MAY_IDLE="$may_idle" \
    with_test_lock "$*" "$@"
