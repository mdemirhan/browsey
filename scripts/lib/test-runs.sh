# What a swift test run's log says, and a run watched for stalls, for scripts/ci.sh and scripts/release.sh.

# ran_some_tests <log>: whether the swift test run that wrote the log ran any test: a filter that matches none passes
# with nothing checked.
ran_some_tests() {
    ! grep -q "No matching test cases were run" "$1" &&
        grep -Eq "Test run with [1-9][0-9]* tests?" "$1"
}

# test_process_tree <pid>: the process and every process under it, one a line.
test_process_tree() {
    local child
    echo "$1"
    # The system's own: Homebrew's proctools `pgrep -P` matches every process, and the walk would never end.
    for child in $(/usr/bin/pgrep -P "$1"); do
        test_process_tree "$child"
    done
}

# watch_stalls <log> <pid> <caller>: while the test process started as <pid> (or under it) runs, a log that hasn't grown for
# BROWSEY_STALL_SECONDS (10) has the process's threads sampled into <log>'s name with .stall-<n>.txt, at most three
# times, and a line in the log saying so, which names <caller> (the script that started the run): a stall then shows
# where every thread waits, not only the timeouts it causes.
watch_stalls() {
    local log="$1" pid="$2" caller="$3" last=-1 still=0 taken=0 size helper child
    while kill -0 "$pid" 2>/dev/null && [ "$taken" -lt 3 ]; do
        sleep 1
        size="$(stat -f %z "$log" 2>/dev/null || echo 0)"
        if [ "$size" != "$last" ]; then
            last="$size"
            still=0
            continue
        fi
        still=$((still + 1))
        [ "$still" -lt "${BROWSEY_STALL_SECONDS:-10}" ] && continue
        # The testing helper is the process started or one under it (`swift test` starts it through the toolchain's own
        # processes); another worktree's has the same arguments.
        helper=""
        for child in $(test_process_tree "$pid"); do
            if ps -o command= -p "$child" 2>/dev/null | grep -q swiftpm-testing-helper; then
                helper="$child"
                break
            fi
        done
        [ -z "$helper" ] && continue
        taken=$((taken + 1))
        # `|| true`: under a caller's `set -e` (scripts/release.sh), a process that ended as it was sampled would end
        # this watch and lose the log line below.
        sample "$helper" 3 -file "${log%.log}.stall-$taken.txt" >/dev/null 2>&1 || true
        # Only when there is one to point at: the process may have ended, or `sample` not be there.
        if [ -s "${log%.log}.stall-$taken.txt" ]; then
            echo "$caller: no output for ${still} s; the process's threads are in $(basename "${log%.log}").stall-$taken.txt" >>"$log"
        else
            echo "$caller: no output for ${still} s; its threads couldn't be sampled" >>"$log"
        fi
        still=0
        last="$(stat -f %z "$log" 2>/dev/null || echo 0)"
    done
}
