#!/bin/bash
# measure-screen.sh <out.jsonl>: (with measure-test.diff applied and the tests built)
# Quick Look at 160 points as the strip asked before (256 pixels, "ql") and at the screen's pixels (320, "qlscreen"), on
# 2,000 RAWs: three first visits, returns and relaunches of each, taken in turn, then two of Quick Look the next day of
# each (its agents stopped before the relaunch, as in qlnextday.sh). Fresh clones and Quick Look's cache emptied before
# every first visit; quiet waits and the test lock as measure2.sh. STRIP_COUNTS="500 1000" measures folders of those
# sizes instead: two of each with a relaunch, then one of Quick Look the next day at the first size.
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(git -C "$S" rev-parse --show-toplevel)"
export OUTDIR="${STRIP_OUT:-${TMPDIR:-/tmp}/filmstrip-measure}"
mkdir -p "$OUTDIR"
M=~/Library/Caches/browsey-dev/filmstrip-measure
OUT=$1
cd "$REPO"
source "$S/lib.sh"
cases=()
if [[ -n "${STRIP_COUNTS:-}" ]]; then
    for count in $STRIP_COUNTS; do
        for run in 1 2; do for source in ql qlscreen; do cases+=("$source $run relaunch $count"); done; done
    done
    for source in ql qlscreen; do cases+=("$source 1 nextday ${STRIP_COUNTS%% *}"); done
else
    for run in 1 2 3; do for source in ql qlscreen; do cases+=("$source $run relaunch 2000"); done; done
    for run in 1 2; do for source in ql qlscreen; do cases+=("$source $run nextday 2000"); done; done
fi
for c in "${cases[@]}"; do
    read -r source run after count <<<"$c"
    label="screen-raw-160-$source-$after-run$run"
    [[ $count == 2000 ]] || label="screen-raw$count-160-$source-$after-run$run"
    grep -q "\"label\":\"$label-relaunch\"" "$OUT" 2>/dev/null && continue
    for try in 1 2 3 4; do
        F=$M/run-raw
        "$S/clone.sh" raw "$F" "$count"; qlmanage -r cache >/dev/null 2>&1; sleep 2
        first=$(timed STRIP_LABEL=$label-first STRIP_FOLDER=$F STRIP_SOURCE=$source STRIP_PT=160 STRIP_MODE=first)
        clean "$first" || { echo "noisy, again: $label" >&2; continue; }
        relaunch=""
        for again in 1 2 3; do
            if [[ $after == nextday ]]; then
                killall com.apple.quicklook.ThumbnailsAgent ImageThumbnailExtension 2>/dev/null; sleep 3
            fi
            relaunch=$(timed STRIP_LABEL=$label-relaunch STRIP_FOLDER=$F STRIP_SOURCE=$source STRIP_PT=160 STRIP_MODE=relaunch)
            clean "$relaunch" && break
            echo "noisy relaunch, again: $label" >&2
        done
        clean "$relaunch" || continue
        echo "$first" >>"$OUT"
        echo "$relaunch" >>"$OUT"
        echo "done $label" >&2
        break
    done
done
rm -rf "$M/run-raw"
echo "$(date +%T) SCREEN-DONE" >&2
