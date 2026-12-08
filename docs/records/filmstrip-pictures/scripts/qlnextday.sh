#!/bin/bash
# Quick Look's next-day return: the first visit as before, then its thumbnail agent and image extension stopped
# (launchd starts them again when asked), so the relaunch has only Quick Look's disk cache, as after its memory let
# go. Two runs at each size. The runs kept (quick-look-next-day.jsonl) were made with the test of the first series,
# which asked for 2,000 at once on a first visit and 200 at once on the relaunch; with measure-test.diff a first visit
# asks for the range, the next places and the rest 400 at a time, and a relaunch for the range and the next places.
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(git -C "$S" rev-parse --show-toplevel)"
# What a run writes: results, the noise log, the apps' runs.
export OUTDIR="${STRIP_OUT:-${TMPDIR:-/tmp}/filmstrip-measure}"
mkdir -p "$OUTDIR"
M=~/Library/Caches/browsey-dev/filmstrip-measure
OUT=$OUTDIR/results.jsonl
cd "$REPO"
source "$S/lib.sh"
for run in 1 2; do
  for pt in 160 64; do
    label="raw-$pt-qlnextday-run$run"
    grep -q "\"label\":\"$label-relaunch\"" "$OUT" 2>/dev/null && continue
    for try in 1 2 3; do
      F=$M/run-raw
      "$S/clone.sh" raw "$F"; qlmanage -r cache >/dev/null 2>&1; sleep 2
      first=$(timed STRIP_LABEL=$label-first STRIP_FOLDER=$F STRIP_SOURCE=ql STRIP_PT=$pt STRIP_MODE=first)
      clean "$first" || { echo "noisy, again: $label" >&2; continue; }
      relaunch=""
      for again in 1 2 3; do
        killall com.apple.quicklook.ThumbnailsAgent ImageThumbnailExtension 2>/dev/null; sleep 3
        relaunch=$(timed STRIP_LABEL=$label-relaunch STRIP_FOLDER=$F STRIP_SOURCE=ql STRIP_PT=$pt STRIP_MODE=relaunch)
        clean "$relaunch" && break
        echo "noisy relaunch, again: $label" >&2
      done
      clean "$relaunch" || continue
      echo "$first" >>"$OUT"; echo "$relaunch" >>"$OUT"
      echo "done $label" >&2
      break
    done
  done
done
rm -rf "$M/run-raw"
echo "$(date +%T) NEXTDAY-DONE" >&2
