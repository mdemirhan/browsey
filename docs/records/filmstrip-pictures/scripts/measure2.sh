#!/bin/bash
# measure2.sh <out.jsonl>: (with measure-test.diff applied and the tests built) the strip's range as it asks (no batch past 400), RAWs at 160 and 64 pt three times, JPEGs
# at 160 once; each case fresh clones, Quick Look's cache emptied, an empty disk cache; quiet waits outside the lock,
# a short hold of it for each run, a run redone when another build or test showed up.
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(git -C "$S" rev-parse --show-toplevel)"
# What a run writes: results, the noise log, the apps' runs.
export OUTDIR="${STRIP_OUT:-${TMPDIR:-/tmp}/filmstrip-measure}"
mkdir -p "$OUTDIR"
M=~/Library/Caches/browsey-dev/filmstrip-measure
OUT=$1
cd "$REPO"
source "$S/lib.sh"
cases=()
for run in 1 2 3; do for pt in 160 64; do for source in previews ql; do cases+=("raw $pt $source $run"); done; done; done
for source in previews ql; do cases+=("jpeg 160 $source 1"); done
for c in "${cases[@]}"; do
    read -r kind pt source run <<<"$c"
    label="v2-$kind-$pt-$source-run$run"
    grep -q "\"label\":\"$label-relaunch\"" "$OUT" 2>/dev/null && continue
    for try in 1 2 3 4; do
        F=$M/run-$kind; C=$M/cache-run
        "$S/clone.sh" "$kind" "$F"; rm -rf "$C"
        [[ $source == ql ]] && qlmanage -r cache >/dev/null 2>&1
        sleep 2
        first=$(timed STRIP_LABEL=$label-first STRIP_FOLDER=$F STRIP_SOURCE=$source STRIP_PT=$pt STRIP_MODE=first STRIP_CACHE=$C)
        clean "$first" || { echo "noisy, again: $label" >&2; continue; }
        disk=$(du -sk "$C" 2>/dev/null | cut -f1)
        relaunch=""
        for again in 1 2 3; do
            relaunch=$(timed STRIP_LABEL=$label-relaunch STRIP_FOLDER=$F STRIP_SOURCE=$source STRIP_PT=$pt STRIP_MODE=relaunch STRIP_CACHE=$C)
            clean "$relaunch" && break
            echo "noisy relaunch, again: $label" >&2
        done
        clean "$relaunch" || continue
        echo "$first" | sed "s/}\$/,\"diskKB\":${disk:-0}}/" >>"$OUT"
        echo "$relaunch" >>"$OUT"
        echo "done $label" >&2
        break
    done
done
rm -rf "$M/run-raw" "$M/run-jpeg" "$M/cache-run"
echo "$(date +%T) V2-DONE" >&2
