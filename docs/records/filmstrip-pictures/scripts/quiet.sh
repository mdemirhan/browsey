#!/bin/bash
# Source this. quiet_wait: waits until no other build or test runs and the Mac's processes, beside a few always-on
# ones, take under a core for 15 s in a row. noise_start/noise_stop: sample others' CPU each second during a run.
# The shell that sources this, and every process under it (the measuring swift test and its test process), are left
# out, and so are Quick Look's agents (part of what is measured) and WindowServer.
NOISY='swift-frontend|swift-build|swift-test|swiftpm-testing|xctest|clang|/ld$|ld64|bun|node|Browsey|swift-driver|sourcekit|codex|gemini|cargo|rustc'
IGNORE='WindowServer'
# Quick Look's processes work for the measuring run once it starts: left out while it runs, counted before it.
QUICK_LOOK='ThumbnailsAgent|ThumbnailExtension|QuickLook|quicklook'
MEASURE_ROOT=$$
# "pcpu comm" of every process outside the measuring tree.
outside() {
    ps -Ao pid=,ppid=,pcpu=,comm= | awk -v root="$MEASURE_ROOT" -v ig="$IGNORE" '
        { pid[NR]=$1; ppid[$1]=$2; cpu[$1]=$3; $1=$2=$3=""; comm[pid[NR]]=substr($0,4) }
        END {
            for (i in pid) {
                p = pid[i]; inside = 0
                for (q = p; q > 1; q = ppid[q]) if (q == root) { inside = 1; break }
                if (!inside && comm[p] !~ ig) print cpu[p], comm[p]
            }
        }'
}
others_cpu() { outside | awk '{s+=$1} END {printf "%.0f", s}'; }
noisy_running() { outside | awk -v n="$NOISY" '$0 ~ n && $1 > 5 {print}' | head -3; }
# Quiet: over the last 15 s, others took under a core on average and never over three at once, and no build, test or
# app run was seen. quiet_wait runs under the test lock and gives up after 60 s (the run then goes ahead, and noise
# found during it has it redone), so the lock is held waiting 60 s at most; quiet_wait_long, outside it, waits as long as
# it takes.
_quiet_window() { # limit_seconds (0: none)
    local limit=$1 waited=0 samples=() noisy cpu
    while true; do
        cpu=$(others_cpu); noisy=$(noisy_running)
        [[ -n "$noisy" ]] && samples=() || samples+=("$cpu")
        (( ${#samples[@]} > 15 )) && samples=("${samples[@]:1}")
        if (( ${#samples[@]} == 15 )); then
            local sum=0 max=0 v
            for v in "${samples[@]}"; do sum=$((sum + v)); (( v > max )) && max=$v; done
            (( sum / 15 < 100 && max < 300 )) && return 0
        fi
        (( waited % 120 == 119 )) && echo "  waiting for a quiet Mac: others ${cpu}% ${noisy//$'\n'/; }" >&2
        sleep 1; waited=$((waited + 1))
        (( limit > 0 && waited >= limit )) && return 1
    done
}
quiet_wait() { _quiet_window 60; }
quiet_wait_long() { _quiet_window 0; }
noise_start() {
    IGNORE="WindowServer|$QUICK_LOOK"
    NOISE_LOG=$(mktemp)
    # Each second: others' CPU, and a build or test seen. A measuring run past 10 minutes is stopped: none should
    # take more than a few.
    ( started=$SECONDS
      while true; do
        others_cpu >>"$NOISE_LOG"; echo >>"$NOISE_LOG"; noisy_running | head -1 | sed 's/^/N /' >>"$NOISE_LOG"
        if (( SECONDS - started > 600 )); then
            echo "N TIMEOUT" >>"$NOISE_LOG"
            pkill -f "filter FilmstripSourceMeasure"; pkill -f "BrowseyPackageTests.*FilmstripSourceMeasure"
        fi
        sleep 1
      done ) &
    NOISE_PID=$!
}
# Prints "mean% noisyHits" (the mean of others' CPU each second while it ran); the max goes to noise.log.
noise_stop() {
    kill "$NOISE_PID" 2>/dev/null; wait "$NOISE_PID" 2>/dev/null
    local max hits
    local mean
    max=$(grep -E '^[0-9]+$' "$NOISE_LOG" | sort -n | tail -1)
    mean=$(grep -E '^[0-9]+$' "$NOISE_LOG" | awk '{s+=$1; n++} END {printf "%.0f", n ? s/n : 0}')
    hits=$(grep -c '^N ' "$NOISE_LOG")
    echo "$(date +%T) mean ${mean:-0} max ${max:-0} hits ${hits} $(grep '^N ' "$NOISE_LOG" | head -1)" >>${OUTDIR:-${TMPDIR:-/tmp}}/noise.log
    rm -f "$NOISE_LOG"
    echo "${mean:-0} ${hits}"
}
