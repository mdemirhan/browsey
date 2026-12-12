#!/bin/bash
# Usage: docs/records/previews-at-small-sizes/profile-filter-keys.sh <folder> <view>...
#
# Samples the main thread while 28 filter keys are typed and erased (`i`, then Backspace, 14 times, 0.7 s apart) in
# <folder>, in each <view> as scripts/stalls.sh names them (`rows@64`, `icons`), and splits the time into its parts
# (split-filter-key.py). Run from the checkout, after scripts/stalls.sh has built build/timing-app; it goes behind the
# test lock. Each run's files are kept in build/filter-key-profiles/<folder>.<view>.
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BINARY="build/timing-app/Browsey.app/Contents/MacOS/Browsey"
[[ $# -ge 2 ]] || { echo "Usage: $0 <folder> <view>..." >&2; exit 1; }
[[ -x "${BINARY}" ]] || { echo "No ${BINARY}: run scripts/stalls.sh once first." >&2; exit 1; }
folder="$1"
shift

profile() {
    local view="$1" dir pid
    dir="build/filter-key-profiles/$(basename "${folder}").${view}"
    rm -rf "${dir}"
    mkdir -p "${dir}"
    bun tools/stalls/stalls.ts profile "${dir}/profile" "${folder}" "${view}"
    bun "${HERE}/filter-keys-scenario.ts" "${dir}/scenario.json" "${folder}"
    BROWSEY_STALLS_LOG="${dir}/stalls.jsonl" "${BINARY}" --automation "${dir}/scenario.json" --out "${dir}/out" \
        --elements tools/capture/elements.json --user-data-dir "${dir}/profile" >"${dir}/app.log" 2>&1 &
    pid=$!
    # The keys start 7 s in and go on for about 20 s: 18 s of samples from 9 s in lie among them.
    sleep 9
    sample "${pid}" 18 1 -mayDie -file "${dir}/sample.txt" >/dev/null 2>&1 || true
    wait "${pid}" || true
    python3 -I "${HERE}/split-filter-key.py" "${view}" "${dir}/sample.txt" "${dir}/stalls.jsonl"
}

export -f profile
export folder HERE BINARY
scripts/with-test-lock.sh --expect $(($# * 2)) --why "filter-key profiles" \
    bash -c 'for view in "$@"; do profile "${view}"; done' _ "$@"
