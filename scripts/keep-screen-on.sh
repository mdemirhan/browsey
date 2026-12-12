#!/bin/bash
# Usage: scripts/keep-screen-on.sh --while <pid> [--for <minutes>]
#
# Keeps the display on and the screen from locking while the owner is away and an agent works (docs/process/changes.md,
# "While the owner is away"), for as long as process <pid> runs: the agent's own CLI, `$PPID` in the shell its command
# runs in. It stops when that process ends, when it is stopped (a kill or Ctrl-C), or after <minutes>, 720 (12 hours)
# by default, whichever comes first, so a hold can't outlive the work by more than a minute.
#
# Why it is done this way, so no one has to find out again:
# - The Claude desktop app keeps the Mac from sleeping, but not the display: it turns off after its idle time, and
#   with a password asked when it does, the screen locks, and the tests that need the screen fail on a locked one (a
#   drag never ends, a window opened from Help stalls: docs/process/debugging.md).
# - `caffeinate -d` keeps the display on; `-u` says the user is active, which keeps the screen saver, and the lock it
#   brings, from starting. `-u` holds only for its `-t`, so one long `caffeinate` would need a guess at how long the
#   work takes; a minute at a time, renewed while the process runs, needs none.
# - It can't unlock a screen that is already locked: whoever runs the GUI tests checks first (changes.md).
set -euo pipefail

watched=""
minutes=720
while [ $# -gt 0 ]; do
    case "$1" in
    --while | --for)
        [ $# -ge 2 ] || { echo "scripts/keep-screen-on.sh: $1 needs a value" >&2; exit 2; }
        case "$1" in
        --while) watched="$2" ;;
        --for) minutes="$2" ;;
        esac
        shift
        ;;
    *) echo "scripts/keep-screen-on.sh: unknown argument $1" >&2; exit 2 ;;
    esac
    shift
done
[[ "$watched" =~ ^[0-9]+$ ]] || { echo "scripts/keep-screen-on.sh: --while <pid> is needed" >&2; exit 2; }
[[ "$minutes" =~ ^[0-9]+$ ]] || { echo "scripts/keep-screen-on.sh: --for takes whole minutes" >&2; exit 2; }
kill -0 "$watched" 2>/dev/null || { echo "scripts/keep-screen-on.sh: no process $watched" >&2; exit 2; }

until_time=$(($(date +%s) + minutes * 60))
hold=""
# A kill or Ctrl-C ends the wait below at once; the hold of that minute goes with the script.
trap '[ -z "$hold" ] || kill "$hold" 2>/dev/null || true' EXIT
trap 'exit 0' TERM INT HUP

echo "$(date +%H:%M:%S) keeping the display on and the screen unlocked while process $watched runs," \
    "for at most $minutes minutes (pid $$)"
while kill -0 "$watched" 2>/dev/null && [ "$(date +%s)" -lt "$until_time" ]; do
    caffeinate -d -u -t 60 &
    hold=$!
    wait "$hold" || true
    hold=""
done
if kill -0 "$watched" 2>/dev/null; then
    echo "$(date +%H:%M:%S) stopped: $minutes minutes are up"
else
    echo "$(date +%H:%M:%S) stopped: process $watched ended"
fi
