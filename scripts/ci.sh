#!/bin/bash
# Quiet CI: one line per step, failures extracted from the log. Full logs are in build/logs/<step>.log.
# Usage: scripts/ci.sh [--scope <test filter> | --affected] [--full] [--no-lock]
# --full is the check before a release: it builds from clean, and builds the release app as well.
# --no-lock runs at once, beside any other test run on this Mac: only for an exception (a run that holds the lock and
# can't be stopped), as runs side by side stall each other and fail.
set -uo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=lib/test-runs.sh
source scripts/lib/test-runs.sh
# shellcheck source=lib/path-readbacks.sh
source scripts/lib/path-readbacks.sh
# shellcheck source=lib/old-name.sh
source scripts/lib/old-name.sh
# shellcheck source=lib/test-lock.sh
source scripts/lib/test-lock.sh
# shellcheck source=lib/affected-tests.sh
source scripts/lib/affected-tests.sh

# One test run at a time on this Mac, from any checkout or worktree (scripts/lib/test-lock.sh): the tests wait for the
# lock, once the build is done. The build and the lints don't hold it, so another run's tests aren't kept waiting for a
# build from cold.
if ! lock="$(test_lock_path)"; then
    echo "scripts/ci.sh: $PWD isn't a git checkout, so it can't wait its turn for the other runs" >&2
    exit 2
fi
ci_args="$*"
no_lock=0
for arg in "$@"; do [ "$arg" = --no-lock ] && no_lock=1; done
if [ "$no_lock" = 1 ]; then
    echo "scripts/ci.sh: --no-lock: running beside whatever else tests on this Mac; a failure may be the other run's doing" >&2
fi

scope=""
affected=0
full=0
while [ $# -gt 0 ]; do
    case "$1" in
    --scope)
        if [ $# -lt 2 ] || [ -z "$2" ]; then
            echo "scripts/ci.sh: --scope needs a test filter" >&2
            exit 2
        fi
        scope="$2"
        shift 2
        ;;
    --affected)
        affected=1
        shift
        ;;
    --full)
        full=1
        shift
        ;;
    --no-lock)
        shift
        ;;
    *)
        echo "usage: scripts/ci.sh [--scope <filter> | --affected] [--full] [--no-lock]" >&2
        exit 2
        ;;
    esac
done
if [ -n "$scope" ] && [ "$affected" = 1 ]; then
    echo "scripts/ci.sh: --scope and --affected don't go together" >&2
    exit 2
fi

logs=build/logs
mkdir -p "$logs"
out="$logs/ci-summary.txt"
: >"$out"
# A run beside others says so where its results are read.
[ "$no_lock" = 1 ] && echo "note: run with --no-lock, beside any other test run on this Mac" >>"$out"
# What is newer than this came during the run (the crash reports listed after a failure).
started="$logs/.ci-started"
touch "$started"
failed=0

# In a terminal, each test is shown as it starts and ends, with how long it took; a run with no terminal stays quiet. Ctrl-C
# stops the whole run.
if [ -t 1 ]; then
    CI_LIVE=1
    exec 9>&1
else
    CI_LIVE=0
fi
export CI_LIVE
trap 'echo "stopped" >&2; exit 130' INT

test_lines() {
    awk '{ gsub(/\033\[[0-9;]*m/, "") }
        after_issue { after_issue = 0; if (/^↳/) { print; fflush(); next } }
        /^(◇|✔|✘|➜) Test / && !/Test run started/ { print; fflush(); after_issue = /recorded an issue/ }'
}

# follow_tests <log>: shows the tests of a log while it is written. The log itself is left to the process writing it.
follow_tests() {
    [ "$CI_LIVE" = 1 ] || return 0
    : >>"$1"
    tail -n +1 -f "$1" > >(test_lines >&9) &
    followers+=($!)
    # No "Terminated" line when it is stopped.
    disown $!
}

stop_following() {
    [ "$CI_LIVE" = 1 ] || return 0
    # tail's last look, and then the lines on their way.
    sleep 1
    [ -n "${followers[*]-}" ] && kill "${followers[@]}" 2>/dev/null
    followers=()
    sleep 0.2
}
followers=()

# step <name> <extract pattern> <command...>; a "warning:" in the log fails the step when WARN_FAILS=1.
step() {
    local name="$1" pattern="$2" log="$logs/$1.log"
    shift 2
    local start=$SECONDS status=0
    "$@" >"$log" 2>&1 || status=$?
    if [ "$status" -eq 0 ] && [ "${WARN_FAILS:-0}" = 1 ] && grep -q 'warning:' "$log"; then
        status=1
    fi
    local elapsed=$((SECONDS - start))
    if [ "$status" -eq 0 ]; then
        echo "PASS $name (${elapsed}s)" >>"$out"
    else
        failed=1
        echo "FAIL $name (${elapsed}s)" >>"$out"
        # Strip ANSI colors, then keep the relevant lines.
        sed $'s/\x1b\\[[0-9;]*m//g' "$log" | grep -E "$pattern" | awk '!seen[$0]++' | cut -c1-300 | head -60 >>"$out"
    fi
}

# The files the last commit changed, and those changed since and not committed yet, new files included: what a check
# before or right after a commit is about. A file moved counts at both its places: the bundle it left must run too.
changed_files() {
    {
        git diff --name-only --no-renames HEAD~1
        git ls-files --others --exclude-standard
    } 2>/dev/null | sort -u
}

# Empty runs every bundle; otherwise the bundles to run, or "none". An --affected run runs, in each, the suites the
# change can reach (scripts/lib/affected-tests.sh), listed in `affected_list`: "<bundle> <suite>" a line, or
# "<bundle> all".
bundles=""
affected_list="$logs/affected-suites.txt"
# The filter each bundle runs with once it is built, none for a bundle run whole (`choose_suites`).
affected_filters="$logs/affected-filters.txt"
: >"$affected_filters"
if [ "$affected" = 1 ]; then
    changed="$(changed_files)"
    if ! git rev-parse --verify -q 'HEAD~1^{commit}' >/dev/null; then
        # No commit before this one to compare with: what changed can't be told, so all of it runs, the format lint
        # included.
        affected=0
        echo "affected: all (no previous commit to compare with)" >>"$out"
    elif [ -z "$changed" ]; then
        # Nothing to go by (an empty commit, nothing changed since): a run that checked nothing would pass, so all of
        # it runs, the format lint included.
        affected=0
        echo "affected: all (no file changed since the previous commit)" >>"$out"
    else
        echo "$changed" | affected_suites >"$affected_list"
        bundles="$(awk '{ print $1 }' "$affected_list" | sort -u | tr '\n' ' ' | sed 's/ $//')"
        if [ -z "$bundles" ]; then
            bundles=none
            echo "affected: none" >>"$out"
        elif [ "$(awk '$2 == "all"' "$affected_list" | wc -l | tr -d ' ')" = "$(echo $affected_bundles_order | wc -w | tr -d ' ')" ]; then
            bundles=""
            echo "affected: all" >>"$out"
        fi
    fi
fi

# The app and the tests in one build, which fails on a warning. A build reports the warnings only of the files it
# compiles, so one that reuses earlier work can pass with a warning in a file it didn't compile again: --full (the
# release's check) starts from clean.
if [ "$full" = 1 ] && ! swift package clean; then
    echo "FAIL clean (swift package clean failed: the build can't be from clean)" >>"$out"
    cat "$out"
    exit 1
fi
# The library the test processes load so that they play no alert sounds: a test that presses a key nothing handles beeps
# as the app would (tools/silent-alerts).
silent_alerts="$PWD/build/silent-alerts.dylib"
# The build holds no lock, so it may go on beside another run's tests, which a build at full speed stalls
# (docs/process/debugging.md): it gives way to them, in the processor (nice) and on the disk (taskpolicy's throttled I/O),
# and on a Mac with nothing else to do takes as long as ever.
build_all() {
    taskpolicy -d throttle nice -n 10 swift build --build-tests &&
        xcrun clang -Wall -Wextra -fblocks -dynamiclib -framework AudioToolbox \
            -o "$silent_alerts" tools/silent-alerts/silent-alerts.c
}
WARN_FAILS=1 step build 'error:|warning:' build_all
build_failed="$failed"

# The windowless explorer suites (BrowseyAppKitTests' ExplorerWindowlessTests) spread over this many processes in a full
# run, two for every three performance cores: each runs one test at a time, and is about a core while it does.
default_windowless_processes() {
    local cores
    cores="$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || sysctl -n hw.physicalcpu)"
    echo $((cores * 2 / 3 > 3 ? cores * 2 / 3 : 3))
}
windowless_processes="${BROWSEY_WINDOWLESS_PROCESSES:-$(default_windowless_processes)}"

# Each windowless suite's seconds in the last run that had them, for the next run's groups. In build/, so a clean build
# starts again from the number of tests.
windowless_times="$logs/windowless-times.txt"

# The windowless suites in `windowless_processes` groups of about the same time each, one filter a line. A suite with
# no time yet counts as its tests at the others' average. An --affected run groups only the suites with a test its filter
# takes, each run whole.
windowless_groups() {
    run_bundle BrowseyAppKitTests --list-tests 2>/dev/null |
        awk -F/ -v times="$windowless_times" -v chosen="$(bundle_filter BrowseyAppKitTests)" '
            BEGIN { while ((getline line < times) > 0) { split(line, f, " "); seconds[f[2]] = f[1] } }
            $1 == "BrowseyAppKitTests.ExplorerWindowlessTests" && NF > 2 && (chosen == "" || $0 ~ chosen) { count[$2]++ }
            END {
                for (suite in count) if (suite in seconds) { known += seconds[suite]; tests += count[suite] }
                average = tests ? known / tests : 1
                for (suite in count) print (suite in seconds ? seconds[suite] : count[suite] * average), suite
            }' |
        sort -k1,1nr -k2,2 |
        awk -v n="$windowless_processes" '
            { best = 0; for (i = 1; i < n; i++) if (load[i] < load[best]) best = i
              load[best] += $1; names[best] = names[best] (names[best] == "" ? "" : "|") $2 }
            END { for (i = 0; i < n; i++) if (names[i] != "") print "ExplorerWindowlessTests/(" names[i] ")/" }'
}

# record_windowless_times <dir>: each suite's time, from the results file of each windowless process there; a suite that
# didn't run (an --affected run) keeps the time it had.
record_windowless_times() {
    awk '/<testcase / {
            split($0, f, "\"")
            split(f[2], names, ".")
            seconds[names[3]] += f[6]
        }
        END { for (name in seconds) print seconds[name], name }' "$1"/BrowseyAppKitTests-windowless-*.xml >"$windowless_times.new"
    { cat "$windowless_times.new"; cat "$windowless_times" 2>/dev/null; } | awk '!seen[$2]++' >"$windowless_times.kept"
    mv "$windowless_times.kept" "$windowless_times"
    rm -f "$windowless_times.new"
}

# bundle_filter <bundle> [others|windowless]: the filter an --affected run gives the bundle, none for one run whole; or
# how many tests it takes outside the windowless suites, or in them (empty for one run whole).
bundle_filter() {
    awk -v b="$1" -v what="${2-filter}" '
        $1 == b { print what == "others" ? $3 : what == "windowless" ? $4 : $2 }' "$affected_filters" 2>/dev/null
}

# run_bundle <test target> <testing helper options...>: one test bundle in a process of its own, as `swift test` runs
# it (Swift Testing; the package has no XCTest tests).
run_bundle() {
    local target="$1" platform
    shift
    platform="$(xcrun --show-sdk-platform-path)/Developer"
    DYLD_INSERT_LIBRARIES="$silent_alerts" DYLD_LIBRARY_PATH="$PWD/.build/debug:$platform/usr/lib" \
        DYLD_FRAMEWORK_PATH="$platform/Library/Frameworks:$platform/Library/PrivateFrameworks" \
        "$(dirname "$(xcrun --find swift)")/../libexec/swift/pm/swiftpm-testing-helper" \
        --test-bundle-path ".build/debug/$target.xctest/Contents/MacOS/$target" --testing-library swift-testing "$@"
}

# watch_stalls <log> <pid>: while the test process started as <pid> runs, a log that hasn't grown for
# BROWSEY_STALL_SECONDS (10) has the process's threads sampled into <log>'s name with .stall-<n>.txt, at most three
# times, and a line in the log saying so: a stall then shows where every thread waits, not only the timeouts it causes.
watch_stalls() {
    local log="$1" pid="$2" last=-1 still=0 taken=0 size helper child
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
        # The testing helper is the process started or a child of it; another worktree's has the same arguments.
        helper=""
        for child in "$pid" $(pgrep -P "$pid"); do
            if ps -o command= -p "$child" 2>/dev/null | grep -q swiftpm-testing-helper; then
                helper="$child"
                break
            fi
        done
        [ -z "$helper" ] && continue
        taken=$((taken + 1))
        sample "$helper" 3 -file "${log%.log}.stall-$taken.txt" >/dev/null 2>&1
        # Only when there is one to point at: the process may have ended, or `sample` not be there.
        if [ -s "${log%.log}.stall-$taken.txt" ]; then
            echo "ci.sh: no output for ${still} s; the process's threads are in $(basename "${log%.log}").stall-$taken.txt" >>"$log"
        else
            echo "ci.sh: no output for ${still} s; its threads couldn't be sampled" >>"$log"
        fi
        still=0
        last="$(stat -f %z "$log" 2>/dev/null || echo 0)"
    done
}

# A --scope run: `swift test` from the toolchain itself, as /usr/bin/swift is one of the system's programs, which drop
# the DYLD_ variables.
scoped_tests() {
    DYLD_INSERT_LIBRARIES="$silent_alerts" "$(xcrun --find swift)" test --filter "$scope"
}

# A full run, or `bundles` if some are named: the test bundles side by side, each in its own process, and the windowless
# suites over several. Each process writes its log and results under build/logs/bundles/; the logs are put together into
# test.log.
full_tests() {
    local dir="$logs/bundles" names=() pids=() i name status=0 group
    # The build step has built the tests.
    rm -rf "$dir"
    mkdir -p "$dir"
    # Background processes ignore Ctrl-C, so they are stopped here.
    trap 'kill ${pids[*]-} 2>/dev/null; stop_following; exit 130' INT TERM HUP
    selected() { [ -z "$bundles" ] || [[ " $bundles " == *" $1 "* ]]; }
    # start <log name> <test target> <testing helper options...>
    start() {
        local name="$1"
        shift
        names+=("$name")
        follow_tests "$dir/$name.log"
        # Opened to be added to, after being emptied: `watch_stalls` writes its note into the same log, and a process
        # that wrote from where it had got to would write over the note.
        : >"$dir/$name.log"
        # The calls that ended the process (tools/silent-alerts), named below for one that stopped before its summary;
        # the threads of one whose wait gave up (BROWSEY_WAIT_SAMPLES, the windowless harness's `waitUntil`).
        BROWSEY_EXIT_LOG="$dir/$name.exit.txt" BROWSEY_WAIT_SAMPLES="$dir" run_bundle "$@" --xunit-output "$dir/$name.xml" >>"$dir/$name.log" 2>&1 &
        pids+=($!)
        watch_stalls "$dir/$name.log" "$!" &
        disown $!
    }
    # finish <index>: waits for that process once; a failed one fails the run.
    finish() {
        [ -z "${pids[$1]}" ] && return
        if ! wait "${pids[$1]}"; then
            status=1
            echo "${names[$1]}: the test process failed" >>"$dir/${names[$1]}.log"
        fi
        pids[$1]=""
    }
    # with_filter <bundle> <testing helper options...>: the options, and the bundle's filter in an --affected run.
    with_filter() {
        local filter
        filter="$(bundle_filter "$1")"
        shift
        if [ -n "$filter" ]; then
            "$@" --filter "$filter"
        else
            "$@"
        fi
    }
    local windowless=0
    # An --affected run whose filter takes none of the windowless suites (or none outside them) starts no process for them.
    if selected BrowseyAppKitTests && [ "$(bundle_filter BrowseyAppKitTests windowless)" != 0 ]; then
        while IFS= read -r group; do
            windowless=$((windowless + 1))
            start "BrowseyAppKitTests-windowless-$windowless" BrowseyAppKitTests --filter "$group"
        done < <(windowless_groups)
        if [ "$windowless" -eq 0 ]; then
            echo "scripts/ci.sh: no windowless suites found (failed)"
            return 1
        fi
    fi
    # BrowseyFoundationTests first, beside the windowless processes only (about a core each): run beside every bundle at
    # once, the run was no faster.
    if selected BrowseyFoundationTests; then
        with_filter BrowseyFoundationTests start BrowseyFoundationTests BrowseyFoundationTests
        finish $((${#pids[@]} - 1))
    fi
    if selected BrowseyAppKitTests && [ "$(bundle_filter BrowseyAppKitTests others)" != 0 ]; then
        with_filter BrowseyAppKitTests start BrowseyAppKitTests BrowseyAppKitTests --skip 'ExplorerWindowlessTests/'
    fi
    selected BrowseyOperationsTests && with_filter BrowseyOperationsTests start BrowseyOperationsTests BrowseyOperationsTests
    for i in "${!pids[@]}"; do finish "$i"; done
    # BrowseyFileSystemTests last, with nothing beside it: its folder watches and disk images wait on the system's own daemons,
    # which fall seconds behind on a Mac kept busy by the others.
    if selected BrowseyFileSystemTests; then
        with_filter BrowseyFileSystemTests start BrowseyFileSystemTests BrowseyFileSystemTests
        finish $((${#pids[@]} - 1))
    fi
    stop_following
    [ "$windowless" -gt 0 ] && record_windowless_times "$dir"
    for name in "${names[@]}"; do
        echo "== $name"
        cat "$dir/$name.log"
    done
    return "$status"
}

# The format lint runs beside the tests: it only reads the sources, and takes about a core for several seconds. Its
# line goes in the summary after the tests'.
format_out="$logs/.ci-format-summary"
(
    out="$format_out"
    : >"$out"
    failed=0
    # No new path read back from a file URL (scripts/lib/path-readbacks.sh). Over all of Sources/ in every run, a
    # scoped or affected one too: it takes a tenth of a second, and its allow-list is checked whole.
    step url-paths '.' path_readbacks Sources scripts/lib/url-path-readbacks.txt
    # The app's old name only in its history (scripts/lib/old-name.sh), over the whole repository in every run.
    step old-name '.' old_name_check scripts/lib/old-name-allowed.txt
    if { [ -n "$scope" ] || [ "$affected" = 1 ]; } && ! changed_files | grep -qx '.swift-format'; then
        # A scoped or affected run lints only the Swift files the last commit changed and those changed since, new ones
        # included (`changed_files`); a full run, or a change to the lint's rules in .swift-format, lints everything.
        changed=()
        while IFS= read -r f; do [ -f "$f" ] && changed+=("$f"); done < <(
            changed_files | grep -E '^((Sources|Tests|tools)/.*\.swift|Package\.swift)$'
        )
        if [ "${#changed[@]}" -gt 0 ]; then
            step format 'error:|warning:' xcrun swift-format lint --strict "${changed[@]}"
        else
            echo "PASS format (no changed files)" >>"$out"
        fi
    else
        step format 'error:|warning:' xcrun swift-format lint --strict -r Sources Tests tools Package.swift
    fi
    exit "$failed"
) &
format_pid=$!
# A background process ignores Ctrl-C, so the lint is stopped with the run.
trap 'if [ -n "$format_pid" ]; then pkill -P "$format_pid"; kill "$format_pid"; fi 2>/dev/null; echo "stopped" >&2; exit 130' INT

# What a failed test step reports: not a test that passes with "Fatal" or "error:" in its name, nor the system's
# sandbox_extension_consume lines.
test_failures='^error:|: error: |^✘|Fatal error:|: the test process failed$'

# locked <command...>: the command once no other test run on this Mac goes on (scripts/lib/test-lock.sh), holding the
# lock until it ends; at once with --no-lock, or in a run that holds the lock already (the release's). When it started
# is written to `lock_taken`, for the time it waited.
lock_taken="$logs/.ci-lock-taken"
locked() {
    date +%s >"$lock_taken"
    if [ "$no_lock" = 1 ] || test_lock_held "$lock"; then
        "$@"
        return
    fi
    with_test_lock "scripts/ci.sh${ci_args:+ $ci_args}" bash -c 'date +%s >"$0"; exec "$@"' "$lock_taken" "$@"
}

# choose_suites: once the tests are built, each bundle `affected_list` names gets its filter in `affected_filters`, with
# how many of its tests the filter takes outside the windowless suites and in them: "<bundle> <filter> <others>
# <windowless>". A bundle the filter takes no test of doesn't run, and one that can't list its tests runs whole. The
# summary says what runs.
choose_suites() {
    local bundle filter listed others windowless kept="" said=""
    for bundle in $bundles; do
        if grep -qx "$bundle all" "$affected_list"; then
            kept="$kept $bundle"
            said="$said, $bundle (all)"
            continue
        fi
        # shellcheck disable=SC2046 # one suite a word
        filter="$(suite_filter $(awk -v b="$bundle" '$1 == b { print $2 }' "$affected_list"))"
        if ! listed="$(run_bundle "$bundle" --list-tests 2>/dev/null)"; then
            kept="$kept $bundle"
            said="$said, $bundle (all: its tests couldn't be listed)"
            continue
        fi
        listed="$(echo "$listed" | grep -E "$filter")"
        [ -z "$listed" ] && continue
        windowless="$(echo "$listed" | grep -c 'ExplorerWindowlessTests/')"
        others="$(echo "$listed" | grep -vc 'ExplorerWindowlessTests/')"
        echo "$bundle $filter $others $windowless" >>"$affected_filters"
        kept="$kept $bundle"
        said="$said, $bundle ($((others + windowless)) tests)"
    done
    bundles="${kept# }"
    [ -z "$bundles" ] && bundles=none
    if [ -n "$said" ]; then
        echo "affected: ${said#, }; the suites chosen are in $affected_list" >>"$out"
    else
        echo "affected: none of the suites chosen has a test" >>"$out"
    fi
}
if [ "$affected" = 1 ] && [ "$build_failed" = 0 ] && [ -n "$bundles" ] && [ "$bundles" != none ]; then
    choose_suites
fi

tests_asked="$(date +%s)"
# Whose run the tests wait for, where the run is watched: the step's own output goes to its log.
if [ "$build_failed" = 0 ] && [ "$bundles" != none ] && [ "$no_lock" = 0 ] && ! test_lock_held "$lock"; then
    test_lock_wait_note "$lock"
fi
if [ "$build_failed" = 1 ]; then
    : >"$logs/test.log"
    echo "SKIP test (the build failed)" >>"$out"
elif [ -n "$scope" ]; then
    rm -f "$logs/test.log"
    follow_tests "$logs/test.log"
    export scope silent_alerts
    export -f scoped_tests
    step test "$test_failures" locked bash -c scoped_tests
    stop_following
elif [ "$bundles" = none ]; then
    rm -rf "$logs/bundles"
    : >"$logs/test.log"
    echo "PASS test (nothing affected)" >>"$out"
else
    export logs windowless_processes windowless_times bundles silent_alerts affected_filters
    export -f full_tests run_bundle watch_stalls windowless_groups record_windowless_times bundle_filter test_lines \
        follow_tests stop_following
    step test "$test_failures" locked bash -c full_tests
fi
# The test step's time counts the wait for another run's tests: the summary says how much of it that was.
if [ -f "$lock_taken" ]; then
    waited=$(($(cat "$lock_taken") - tests_asked))
    [ "$waited" -gt 0 ] && echo "note: the tests waited ${waited}s for another test run on this Mac" >>"$out"
    rm -f "$lock_taken"
fi
# Test counts, from Swift Testing's summaries.
clean_log="$(sed $'s/\x1b\\[[0-9;]*m//g' "$logs/test.log")"
# A test process that stopped silently exits 0 with no summary: that is a failure, not a pass. A full run has one summary
# per process (the bundle logs), a scoped one a summary from Swift Testing, whichever bundles the filter matched.
summaries="$(echo "$clean_log" | grep -cE '^(✔|✘) Test run with')"
expected_summaries=1
if [ -z "$scope" ] && [ -d "$logs/bundles" ]; then
    expected_summaries="$(find "$logs/bundles" -name '*.log' | wc -l | tr -d ' ')"
fi
[ "$bundles" = none ] && expected_summaries=0
[ "$build_failed" = 1 ] && expected_summaries=0
# A filter that matches no test passes with nothing checked: that is a failure too.
if [ -n "$scope" ] && ! ran_some_tests "$logs/test.log" && grep -q '^PASS test ' "$out"; then
    failed=1
    sed -i '' 's/^PASS test /FAIL test /' "$out"
    echo "no test matches --scope $scope" >>"$out"
elif [ "$summaries" -lt "$expected_summaries" ] && grep -q '^PASS test ' "$out"; then
    failed=1
    sed -i '' 's/^PASS test /FAIL test /' "$out"
    echo "the test processes ended with $summaries \"Test run with\" summaries, $expected_summaries expected: one stopped silently" >>"$out"
    # Which one, and what ended it.
    if [ -z "$scope" ] && [ -d "$logs/bundles" ]; then
        for bundle_log in "$logs"/bundles/*.log; do
            # Counted, not `grep -q`: under pipefail its early exit fails the pipe and would name a bundle that summed up.
            [ "$(sed $'s/\x1b\\[[0-9;]*m//g' "$bundle_log" | grep -cE '^(✔|✘) Test run with')" -gt 0 ] && continue
            exit_log="${bundle_log%.log}.exit.txt"
            if [ -s "$exit_log" ]; then
                echo "$(basename "${bundle_log%.log}") stopped before its summary; the calls that ended it: bundles/$(basename "$exit_log") in the kept logs" >>"$out"
            else
                echo "$(basename "${bundle_log%.log}") stopped before its summary, without exiting (a crash or a signal)" >>"$out"
            fi
        done
    fi
fi
# The next run clears these logs, so a failed run's are kept, and the crash reports of the test processes named.
if grep -q '^FAIL test ' "$out"; then
    kept="$logs/failed-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$kept"
    cp "$logs/test.log" "$kept/" 2>/dev/null
    [ -z "$scope" ] && [ -d "$logs/bundles" ] && cp -R "$logs/bundles" "$kept/"
    echo "logs kept in $kept" >>"$out"
    find "$kept" -name '*.stall-*.txt' 2>/dev/null | sed 's/^/a test process stalled; its threads: /' >>"$out"
    find "$kept" -name 'wait-*.txt' 2>/dev/null | sed 's/^/a wait gave up; the threads then: /' >>"$out"
    find "$HOME/Library/Logs/DiagnosticReports" -name 'swiftpm-testing-helper-*.ips' -newer "$started" 2>/dev/null |
        sed 's/^/crash report since the run began: /' >>"$out"
    # The five latest are enough.
    ls -dt "$logs"/failed-* | tail -n +6 | while IFS= read -r old; do rm -rf "$old"; done
fi
passed="$(echo "$clean_log" | grep -E '^✔ Test run with' | grep -oE 'with [0-9]+' | awk '{s += $2} END {print s + 0}')"
failed_tests="$(echo "$clean_log" | grep -E '^✘ Test run with' | grep -oE 'with [0-9]+' | awk '{s += $2} END {print s + 0}')"
echo "tests: $passed in passing runs, $failed_tests in failing runs" >>"$out"
# Without the fixture trees the tests that read them are skipped, which a passing run would not show.
fixtures="${BROWSEY_DEV_CACHE:-$HOME/Library/Caches/browsey-dev}/fixtures"
for tree in names lighthouse large; do
    if [ ! -f "$fixtures/$tree/.fixture-version" ]; then
        echo "note: the fixture trees aren't built ($fixtures/$tree is missing), so the tests that read them were skipped: run bun tools/fixtures/generate.ts" >>"$out"
        break
    fi
done

wait "$format_pid" || failed=1
format_pid=""
cat "$format_out" >>"$out"
rm -f "$format_out"

if [ "$full" = 1 ]; then
    # The release build's output is in build-app.sh's own log: a warning there fails the step.
    app_check() {
        scripts/build-app.sh release && test -d "build/Browsey.app/Contents/MacOS" || return 1
        if grep -q 'warning:' build/logs/build-app.log; then
            sed $'s/\x1b\\[[0-9;]*m//g' build/logs/build-app.log | grep 'warning:'
            return 1
        fi
    }
    step app 'error:|warning:|No such file' app_check
fi

head -200 "$out"
exit "$failed"
