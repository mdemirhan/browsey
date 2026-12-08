#!/bin/bash
# Usage: scripts/test-lock-watch.sh [--interval <s>] [--stall-seconds <s>] [--for <s>] [--ignore <pid>]...
#                                   [--samples <folder>] [--sample-seconds <s>] [--lock <file>] [--now <epoch>]
#        scripts/test-lock-watch.sh --once [--lock <file>] [--now <epoch>]
#        scripts/test-lock-watch.sh --stop <pid> [--samples <folder>] [--lock <file>]
#
# Watches the test lock every checkout shares (scripts/lib/test-lock.sh) for a run that holds it stuck, so a session
# that runs other sessions or agents side by side sees one at once instead of every other run queueing behind it.
# It looks every --interval seconds (30) and, on the first run it finds stuck, prints one line and ends:
#   STALL ...  its processes used under 2% of a core for --stall-seconds (240) in a row: it waits on something
#   LONG ...   it held the lock past its kind's time (below), or 25% past what it said to --expect
# Each line names the process, how long it has held the lock, its time, its CPU, where its threads were sampled
# (the test process's, with `sample`, into --samples, build/logs/lock-watch by default) and whose run it is. Run it
# again (with --ignore <pid> for a run looked at and let go on) to go on watching; --for <s> ends it after that long
# with "QUIET" when nothing was found, for a tool that runs a watch for a set time.
#
# Its kind's time is about three times what such a run takes (measured 2026-12-08, scripts/ci.sh's test step 2 to
# 2.5 minutes with nothing else running): scripts/ci.sh 8 minutes, with --affected or --scope 6, the release's tests
# of real windows 25, any other run 10. A run waiting for the lock holds nothing and isn't looked at.
# A run started with scripts/with-test-lock.sh --expect <minutes> --why <text> is allowed that long and a quarter
# more; one started with --may-idle <why> isn't taken for stalled when it waits with no CPU.
#
# --once says what holds the lock now (FREE, OK, or LONG) and ends. --stop <pid> samples and then stops the run that
# holds the lock, only if <pid> still holds it: TERM to it and its processes, then KILL to whatever is left 5 s on.
# docs/process/debugging.md says when to stop a run.
set -uo pipefail
# Numbers with a point whatever the Mac's region: under a comma-decimal one, `ps` gives the CPU as "150,0", which awk
# then compares as text ("150,0" < "2"), calling a busy run stalled.
export LC_ALL=C
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/test-lock.sh
source "$here/lib/test-lock.sh"

interval=30 stall_seconds=240 for_seconds="" samples="build/logs/lock-watch" sample_seconds=3 lock="" now_at="" mode=watch
stop_pid="" ignore=()
usage() {
    sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
}
while [ $# -gt 0 ]; do
    case "$1" in
        --interval) interval="${2:?}"; shift 2 ;;
        --stall-seconds) stall_seconds="${2:?}"; shift 2 ;;
        --for) for_seconds="${2:?}"; shift 2 ;;
        --ignore) ignore+=("${2:?}"); shift 2 ;;
        --samples) samples="${2:?}"; shift 2 ;;
        --sample-seconds) sample_seconds="${2:?}"; shift 2 ;;
        --lock) lock="${2:?}"; shift 2 ;;
        --now) now_at="${2:?}"; shift 2 ;;
        --once) mode=once; shift ;;
        --stop) mode=stop; stop_pid="${2:?}"; shift 2 ;;
        *) usage ;;
    esac
done
if [ -z "$lock" ]; then
    lock="$(test_lock_path)" || {
        echo "The test lock needs a git checkout: $PWD isn't one." >&2
        exit 2
    }
fi

now() { if [ -n "$now_at" ]; then echo "$now_at"; else date +%s; fi; }

lock_is_held() { ! /usr/bin/lockf -k -s -t 0 "$lock" /usr/bin/true 2>/dev/null; }

# The holder's fields, read from the lock file: holder_pid, holder_taken (epoch), holder_expects (minutes or ""),
# holder_may_idle ("" or why), holder_name (its first line, short) and holder_folder.
read_holder() {
    local text line since
    text="$(cat "$lock" 2>/dev/null)" || return 1
    line="$(grep -E '\(process [0-9]+, since [0-9:]+\)$' <<<"$text" | tail -1)"
    holder_pid="$(sed -nE 's/.*\(process ([0-9]+), since [0-9:]+\)$/\1/p' <<<"$line")"
    [ -n "$holder_pid" ] || return 1
    holder_folder="$(sed -nE 's/.* in (.*) \(process [0-9]+, since [0-9:]+\)$/\1/p' <<<"$line")"
    holder_name="$(head -1 <<<"$text" | sed -E 's/ in .* \(process [0-9]+, since [0-9:]+\)$//' | cut -c1-120)"
    holder_taken="$(sed -nE 's/^taken: ([0-9]+)$/\1/p' <<<"$text" | tail -1)"
    if [ -z "$holder_taken" ]; then
        # A holder from before the taken line: its time of day, today or, if that is still to come, yesterday.
        since="$(sed -nE 's/.*\(process [0-9]+, since ([0-9:]+)\)$/\1/p' <<<"$line")"
        holder_taken="$(date -j -f "%Y-%m-%d %H:%M:%S" "$(date +%Y-%m-%d) $since" +%s 2>/dev/null || now)"
        [ "$holder_taken" -gt "$(now)" ] && holder_taken=$((holder_taken - 86400))
    fi
    holder_expects="$(sed -nE 's/^expects: ([0-9]+) min:.*$/\1/p' <<<"$text" | tail -1)"
    holder_may_idle="$(sed -nE 's/^may idle: (.*)$/\1/p' <<<"$text" | tail -1)"
    return 0
}

# The minutes the holder may hold the lock: its kind's, or a quarter more than it said it would take.
holder_limit() {
    local kind=10
    case "$holder_name" in
        "scripts/ci.sh --affected"* | "scripts/ci.sh --scope"*) kind=6 ;;
        "scripts/ci.sh"*) kind=8 ;;
        "the release's"*) kind=25 ;;
    esac
    if [ -n "$holder_expects" ]; then
        local asked=$(((holder_expects * 5 + 3) / 4))
        [ "$asked" -gt "$kind" ] && kind="$asked"
    fi
    echo "$kind"
}

# The pid and its processes, one a line.
tree_of() {
    ps -A -o pid=,ppid= | awk -v root="$1" '
        { parent[$1] = $2 }
        END { for (p in parent) { q = p; while (q != "" && q > 1) { if (q == root) { print p; break } q = parent[q] } } }'
}

# The CPU the pid and its processes use, in percent of one core.
tree_cpu() {
    local pids
    pids="$(tree_of "$1" | paste -sd, -)"
    [ -n "$pids" ] || { echo 0; return; }
    ps -o pcpu= -p "$pids" 2>/dev/null | awk '{ s += $1 } END { printf "%.1f", s }'
}

# Samples the run's test processes (else the deepest of its processes) into $samples; prints the files written.
sample_run() {
    local pid="$1" targets files="" stamp target file
    mkdir -p "$samples"
    stamp="$(date +%Y%m%d-%H%M%S)"
    targets="$(for p in $(tree_of "$pid"); do
        ps -o pid=,command= -p "$p" 2>/dev/null
    done | awk '/swiftpm-testing-helper|xctest/ { print $1 }')"
    [ -n "$targets" ] || targets="$(tree_of "$pid" | sort -n | tail -1)"
    for target in $targets; do
        file="$samples/$stamp-$target.txt"
        /usr/bin/sample "$target" "$sample_seconds" -file "$file" >/dev/null 2>&1 && files="$files${files:+,}$file"
    done
    echo "${files:-none}"
}

describe() { # <state> <minutes held> <limit> <cpu> <sample>
    echo "$1 pid=$holder_pid held=${2}m limit=${3}m cpu=${4}% sample=$5 holder: $holder_name in $holder_folder" \
        "${holder_expects:+[expects $holder_expects min]}${holder_may_idle:+[may idle: $holder_may_idle]}"
}

if [ "$mode" = stop ]; then
    if ! lock_is_held || ! read_holder || [ "$holder_pid" != "$stop_pid" ]; then
        echo "Process $stop_pid doesn't hold the test lock now; nothing stopped." >&2
        exit 1
    fi
    sample="$(sample_run "$stop_pid")"
    pids="$(tree_of "$stop_pid")"
    kill -TERM $pids 2>/dev/null
    for _ in 1 2 3 4 5; do kill -0 "$stop_pid" 2>/dev/null || break; sleep 1; done
    left="$(for p in $pids; do kill -0 "$p" 2>/dev/null && echo "$p"; done)"
    [ -n "$left" ] && kill -KILL $left 2>/dev/null
    echo "STOPPED pid=$stop_pid sample=$sample holder: $holder_name in $holder_folder"
    exit 0
fi

if [ "$mode" = once ]; then
    if ! lock_is_held; then echo "FREE"; exit 0; fi
    read_holder || { echo "HELD by a run whose lock file can't be read"; exit 0; }
    held=$((($(now) - holder_taken) / 60)) limit="$(holder_limit)"
    state=OK
    [ "$held" -ge "$limit" ] && state=LONG
    describe "$state" "$held" "$limit" "$(tree_cpu "$holder_pid")" none
    exit 0
fi

started="$(date +%s)" idle_pid="" idle_since=""
while :; do
    if lock_is_held && read_holder && ! printf '%s\n' "${ignore[@]+"${ignore[@]}"}" | grep -qx "$holder_pid"; then
        held=$((($(now) - holder_taken) / 60)) limit="$(holder_limit)" cpu="$(tree_cpu "$holder_pid")"
        if [ "$held" -ge "$limit" ]; then
            describe LONG "$held" "$limit" "$cpu" "$(sample_run "$holder_pid")"
            exit 0
        fi
        if [ -z "$holder_may_idle" ] && awk -v c="$cpu" 'BEGIN { exit !(c < 2) }'; then
            if [ "$idle_pid" != "$holder_pid" ]; then idle_pid="$holder_pid" idle_since="$(date +%s)"; fi
            if [ $(($(date +%s) - idle_since)) -ge "$stall_seconds" ]; then
                describe STALL "$held" "$limit" "$cpu" "$(sample_run "$holder_pid")"
                exit 0
            fi
        else
            idle_pid="" idle_since=""
        fi
    else
        idle_pid="" idle_since=""
    fi
    if [ -n "$for_seconds" ] && [ $(($(date +%s) - started)) -ge "$for_seconds" ]; then
        echo "QUIET"
        exit 0
    fi
    sleep "$interval"
done
