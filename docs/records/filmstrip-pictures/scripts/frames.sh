#!/bin/bash
# frames.sh <runs>: (BEFORE_APP names the timing app built from main; the other is this checkout's build/timing-app) the strip's frame times in the two timing apps (before: Quick Look; after: the Previews pipeline),
# at 64 and 160 pt, each run on fresh clones of 2,000 RAWs with Quick Look's cache emptied and an empty disk cache.
# Each run is its own short hold of the test lock, after a quiet wait outside it, and is redone when another process
# took CPU meanwhile; one past 5 minutes is stopped.
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(git -C "$S" rev-parse --show-toplevel)"
# What a run writes: results, the noise log, the apps' runs.
export OUTDIR="${STRIP_OUT:-${TMPDIR:-/tmp}/filmstrip-measure}"
mkdir -p "$OUTDIR"
M=~/Library/Caches/browsey-dev/filmstrip-measure
RUNS=${1:-3}
cd "$REPO"

one() { # app pt run
    local app=$1 pt=$2 run=$3 dir="$OUTDIR/$1-$2-run$3"
    local binary
    if [[ $app == before ]]; then binary=${BEFORE_APP:?the app as on main, built as tools/capture/README.md says}/Contents/MacOS/Browsey
    else binary=$REPO/build/timing-app/Browsey.app/Contents/MacOS/Browsey; fi
    rm -rf "$dir"; mkdir -p "$dir"
    "$S/clone.sh" raw "$M/frames-raw"
    sed "s|FOLDER|$M/frames-raw|" "$S/strip-$pt.json" >"$dir/scenario.json"
    # The strip's size as the app's, which the window's first pane takes at launch.
    mkdir -p "$dir/profile"
    printf '{"preferences": {"viewerFilmstrip": {"size": %s, "caption": "none"}, "notificationsEnabled": false}}' "$pt" \
        >"$dir/profile/app-state.json"
    qlmanage -r cache >/dev/null 2>&1
    bash -c "source $S/quiet.sh; quiet_wait_long"
    "$REPO/scripts/with-test-lock.sh" bash -c "
        source $S/quiet.sh
        quiet_wait
        noise_start
        BROWSEY_ALLOW_MULTIPLE=1 BROWSEY_STALLS_LOG='$dir/stalls.jsonl' BROWSEY_PREVIEWS_CACHE='$dir/previews' \
            '$binary' --automation '$dir/scenario.json' --out '$dir/out' --elements tools/capture/elements.json \
            --user-data-dir '$dir/profile' >'$dir/app.log' 2>&1 &
        app=\$!
        ( sleep 300; kill -TERM \$app 2>/dev/null; sleep 2; kill -KILL \$app 2>/dev/null ) &
        killer=\$!
        wait \$app
        kill \$killer 2>/dev/null
        noise_stop >'$dir/noise.txt'
    "
    local noise max hits
    noise=$(cat "$dir/noise.txt" 2>/dev/null); max=${noise% *}; hits=${noise#* }
    [[ -f "$dir/out/report.json" ]] && (( ${max:-999} < 150 && ${hits:-1} == 0 ))
}

if [[ -n "${FRAMES_ONE:-}" ]]; then one ${FRAMES_ONE}; echo "exit $?"; exit; fi
for run in $(seq 1 "$RUNS"); do
  for pt in 64 160; do
    for app in before after; do
      for try in 1 2 3 4; do
        if one "$app" "$pt" "$run"; then echo "done $app-$pt-run$run" >&2; break; fi
        echo "noisy or failed, again: $app-$pt-run$run $(cat "$OUTDIR/$app-$pt-run$run/noise.txt" 2>/dev/null)" >&2
      done
    done
  done
done
rm -rf "$M/frames-raw"
echo ALLDONE >&2
