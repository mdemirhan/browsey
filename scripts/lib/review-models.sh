# The newest model of each reviewer, for scripts/codex-review.sh and scripts/gemini-review.sh.
#
# A review runs on the newest GPT Astra and the newest Gemini Neon, read from the list each CLI gives, so a new
# version is used the day it is listed, with no change here. Each function reads that list on stdin and prints the
# model's name; it never guesses:
# - 0: the newest model, with the effort asked for, is printed.
# - 1: the list holds no model of the kind (it couldn't be read, or names them another way): the script falls back to
#   the model it names, and says so.
# - 2: the newest model hasn't the effort asked for: what it has is said on stderr, and the review doesn't run, as an
#   older model or another effort is the owner's choice, not the script's.
# A version is compared as numbers, a part at a time, so 6.10 is newer than 6.9 and 10 than 9.

# newest_astra <effort>: from `codex debug models` (JSON), the shown `gpt-<version>-astra` with the highest version,
# leaving out one marked hidden or to be retired (it names the model to move to).
newest_astra() {
    local effort="$1" found model efforts
    found="$(jq -r '
        [.models[]? | select(type == "object" and .visibility == "list" and .upgrade == null)
          | select((.slug | type) == "string" and (.slug | test("^gpt-[0-9]+(\\.[0-9]+)*-astra$")))
          | {slug, version: (.slug | capture("^gpt-(?<v>[0-9.]+)-astra$").v | split(".") | map(tonumber)),
             efforts: [(.supported_reasoning_levels // [])[] | .effort? // empty]}]
        | max_by(.version) // empty | "\(.slug)\t\(.efforts | join(","))"' 2>/dev/null)" || found=""
    [ -n "$found" ] || return 1
    model="${found%%$'\t'*}"
    efforts="${found#*$'\t'}"
    if [[ ",$efforts," != *",$effort,"* ]]; then
        echo "The newest GPT Astra, $model, has no effort \"$effort\": it has ${efforts:-none listed}." >&2
        return 2
    fi
    echo "$model"
}

# newest_neon <effort>: from `agy models` (a model's name, a tab, its title, a line each), the
# `gemini-<version>-neon-<effort>` of the highest version listed with any effort. Its effort is part of its name.
newest_neon() {
    local effort="$1" found version model efforts
    found="$(jq -R -n -r '
        [inputs | (split("\t")[0] | gsub("^\\s+|\\s+$"; "")) as $name
          | ($name | capture("^gemini-(?<v>[0-9]+(\\.[0-9]+)*)-neon-(?<effort>[a-z]+)$")?)
          | {written: .v, version: (.v | split(".") | map(tonumber)), effort}]
        | (map(.version) | max) as $newest | map(select(.version == $newest))
        | if length == 0 then empty else "\(.[0].written)\t\(map(.effort) | join(","))" end' 2>/dev/null)" \
        || found=""
    [ -n "$found" ] || return 1
    version="${found%%$'\t'*}"
    efforts="${found#*$'\t'}"
    model="gemini-$version-neon-$effort"
    if [[ ",$efforts," != *",$effort,"* ]]; then
        echo "The newest Gemini Neon, $version, has no effort \"$effort\": it has $efforts." >&2
        return 2
    fi
    echo "$model"
}

# listed_models <command…>: what the command prints, or nothing if it fails or takes over 60 seconds (a CLI asking
# its server, which may not answer), so a review is never held up by the list.
listed_models() {
    perl -e 'alarm 60; exec @ARGV or exit 127' "$@" 2>/dev/null || true
}
