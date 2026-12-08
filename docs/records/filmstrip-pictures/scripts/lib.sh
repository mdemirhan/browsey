#!/bin/bash
# Sourced by measure2.sh and qlnextday.sh: one run of the measuring test (measure-test.diff, applied) under the test
# lock, after a quiet wait outside it, and whether a run was quiet.

# One test process under the lock, each its own short hold (a minute or two), after a quiet wait outside it: under the
# lock it waits only for a short quiet window, 60 s at most; prints its STRIPRESULT lines with the noise appended.
timed() {
    bash -c "source $S/quiet.sh; quiet_wait_long"
    "$REPO/scripts/with-test-lock.sh" bash -c "
        source $S/quiet.sh
        quiet_wait
        noise_start
        out=\$(env $* STRIP_MEASURE=1 swift test --skip-build --filter FilmstripSourceMeasure 2>&1)
        noise=\$(noise_stop)
        echo \"\$out\" | grep STRIPRESULT | sed \"s/^STRIPRESULT //; s/}\$/,\\\"noise\\\":\\\"\$noise\\\"}/\"
    "
}

clean() { # a line's noise: others' CPU under 150% on average, no build or test seen
    local noise max hits
    noise=$(sed -E 's/.*"noise":"([^"]*)".*/\1/' <<<"$1" | head -1)
    max=${noise% *}; hits=${noise#* }
    [[ -n "$1" ]] && (( max < 150 && hits == 0 ))
}

