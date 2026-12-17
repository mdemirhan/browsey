#!/bin/bash
# Usage: scripts/gemini-review.sh --brief <file> --out <file> [--base <commit>] [--model <model>] [--effort <level>]
#        scripts/gemini-review.sh --resume <conversation> --brief <file> --out <file>
#        scripts/gemini-review.sh --print-prompt [--resume <conversation>] --brief <file> [--base <commit>]
#
# A review by Gemini, through the Antigravity CLI (`agy`), of this checkout's changes since <base> (where the branch
# left main, by default), committed or not. The brief says what to review; how to report comes from
# scripts/lib/review-rules.md, added to every run (docs/process/reviews.md, "What a reviewer is told"). Runs in the
# foreground until Gemini is done, often 5 to 15 minutes: an agent runs it in the background.
#
# Writes:
#   <out>                the report
#   <out>.progress       a line a step as it goes: the model, each file read, search, folder listed or command run, each
#                        one refused or failed marked so with why, and how the run ended (`tail -f` or a watch shows it)
#   <out>.events.jsonl   every event agy sent
#   <out>.log            agy's own output, which says why a run that wrote no report ended
# The conversation's id is in both and in the script's last line, with the model run.
#
# --resume <conversation> sends the brief as a follow-up in that conversation (a question about the report, or other
# reviewers' findings to weigh), in a new copy with the same tools. --print-prompt prints what would be sent and runs no
# model, making no copy.
#
# The model is the newest Gemini Neon in `agy models` at --effort, high by default, as the effort is part of its name
# (scripts/lib/review-models.sh); gemini-4-neon-<effort> when the list holds none. --model names one outright.
#
# Constraints:
# - Gemini reviews a copy of the checkout (a clone at HEAD, its remote removed, with the uncommitted changes and new
#   files copied in, deleted when the run ends), in agy's auto mode with every tool and --sandbox: what it writes, and
#   any git command, stays in the copy. agy has no mode that reads freely and writes nothing, and plan mode can't search.
#   The clone isn't --shared, as the sandbox keeps git from reading outside it, and its folder is named by its real path,
#   or agy takes a write inside it for one outside.
# - No build or test runs: one test run at a time on this Mac, and a review needs neither. The commands that would are
#   denied.
# - The prompt asks Gemini to work itself: a headless run ends with its own answer, so work handed to a subagent never
#   reaches the report.
# - --output-format stream-json, so a run can be watched as it goes; the report is the stream's last event.
# - A tool that would ask first ends a headless run with no report and a status of SUCCESS, so what a review needs is
#   allowed beforehand.
# - A follow-up runs through --resume, never `agy --conversation <id> --mode plan` by hand: plan mode can't run a command.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=lib/review-models.sh
source scripts/lib/review-models.sh

brief=""
out=""
base=""
resume=""
print_prompt=0
model=""
effort="high"
while [ $# -gt 0 ]; do
    case "$1" in
    --brief | --out | --base | --model | --effort | --resume)
        [ $# -ge 2 ] || { echo "scripts/gemini-review.sh: $1 needs a value" >&2; exit 2; }
        # An option where its value should be (`--effort --print-prompt`) is a value left out, not the value.
        case "$2" in --*) echo "scripts/gemini-review.sh: $1 needs a value, not $2" >&2; exit 2 ;; esac
        case "$1" in
        --brief) brief="$2" ;;
        --out) out="$2" ;;
        --base) base="$2" ;;
        --model) model="$2" ;;
        --effort) effort="$2" ;;
        --resume) resume="$2" ;;
        esac
        shift
        ;;
    --print-prompt) print_prompt=1 ;;
    *) echo "scripts/gemini-review.sh: unknown argument $1" >&2; exit 2 ;;
    esac
    shift
done
[ -n "$brief" ] && [ -f "$brief" ] || { echo "scripts/gemini-review.sh: --brief <file> is needed" >&2; exit 2; }
if [ "$print_prompt" = 0 ]; then
    [ -n "$out" ] || { echo "scripts/gemini-review.sh: --out <file> is needed" >&2; exit 2; }
    command -v agy >/dev/null || { echo "scripts/gemini-review.sh: agy (the Antigravity CLI) isn't installed" >&2; exit 2; }
    command -v jq >/dev/null || { echo "scripts/gemini-review.sh: jq isn't installed: the stream is read with it" >&2; exit 2; }
fi
rules="$(cat scripts/lib/review-rules.md)"
chosen="named with --model"
if [ -z "$model" ] && [ "$print_prompt" = 0 ]; then
    status=0
    model="$(listed_models agy models | newest_neon "$effort")" || status=$?
    case "$status" in
    0) chosen="the newest agy lists" ;;
    2) exit 2 ;;
    *)
        model="gemini-4-neon-$effort"
        chosen="the fallback, as agy's list of models held no Gemini Neon"
        echo "scripts/gemini-review.sh: no Gemini Neon in agy's list of models; using $model" >&2
        ;;
    esac
fi
[ -n "$base" ] || base="$(git merge-base main HEAD)"
base="$(git rev-parse --verify "$base^{commit}")"
checkout="$PWD"
if [ "$print_prompt" = 1 ]; then
    copy="<a copy of the checkout, made for the run>"
else
    out="$(cd "$(dirname "$out")" && pwd)/$(basename "$out")"

    # The copies live in one folder, each named after the run's process: one whose process is gone was left by a run
    # that was killed, and goes now.
    copies="${TMPDIR:-/tmp}/browsey-gemini-review"
    mkdir -p "$copies"
    for left in "$copies"/copy.*; do
        [ -d "$left" ] || continue
        kill -0 "${left##*.}" 2>/dev/null || rm -rf "$left"
    done
    copy="$(cd "$copies" && pwd -P)/copy.$$"
    # Gone when the run ends, Ctrl-C and a kill too: bash 3.2 runs no EXIT trap on a signal it has no trap for.
    trap 'rm -rf "$copy"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # The copy: the commit checked out, then what isn't committed (staged or not, binary too) and the new files that
    # aren't ignored.
    git clone -q --no-checkout "$(git rev-parse --path-format=absolute --git-common-dir)" "$copy"
    git -C "$copy" remote remove origin
    git -C "$copy" checkout -q --detach "$(git rev-parse HEAD)"
    # The patch as `git apply` reads it, whatever the git config says (no prefixes, an external diff, colour).
    git diff --binary --no-ext-diff --no-color --no-relative --src-prefix=a/ --dst-prefix=b/ HEAD |
        git -C "$copy" apply --allow-empty --whitespace=nowarn
    # One archive of the names read from git, however many: xargs would split a long list into archives tar reads one of.
    git ls-files --others --exclude-standard -z | tar -C "$checkout" -cf - --null -T - | tar -xf - -C "$copy"

    # Builds and tests: one test run at a time on this Mac, behind a lock these would go around, and each takes minutes.
    deny='["command(swift build)", "command(swift test)", "command(swift run)", "command(swift package)",
      "command(xcodebuild)", "command(scripts/ci.sh)", "command(./scripts/ci.sh)", "command(scripts/release.sh)",
      "command(./scripts/release.sh)", "command(scripts/build-app.sh)", "command(./scripts/build-app.sh)",
      "command(scripts/with-test-lock.sh)", "command(./scripts/with-test-lock.sh)"]'
    # Reading the copy's own .git is allowed: agy guards it as a sensitive path, asking first even in auto mode, and a
    # headless run can't ask, so a read of .git/HEAD refused ended a follow-up with no report at all (2026-12-12). The
    # rule is relative, as agy matches it against the folder it runs in; `.git/**` or the copy's absolute path didn't
    # match (agy 1.5.30, tried each).
    allow='["read_file(.git/)"]'
    settings="$(jq -n -c --argjson deny "$deny" --argjson allow "$allow" '{permissions: {deny: $deny, allow: $allow}}')"
fi

prompt="You are reviewing the changes in a git checkout at $copy. It is a copy made for this review: the branch's
commit, with its uncommitted changes and new files as they are in the working checkout.

Review only: change no file and commit nothing. Your answer is the review itself, as the brief below asks.

Use whatever helps you read the code: search, list folders, find files by name, and run read-only commands such as
\`git diff $base\` (every change under review, committed or not; \`git status\` shows the new files), \`git log\`,
\`git show\`, \`git blame\` and \`rg\`. Search rather than guess a file's path.
Don't build the app or run its tests (\`swift build\`, \`swift test\`, \`xcodebuild\`, the scripts that run them):
only one test run at a time is allowed on this Mac, and a review needs neither. Those commands are refused. To see
what a test covers, read it.

Work yourself, without handing searches to subagents: this run ends with your own answer, and what a subagent finds
after it never reaches the report. Name files by their path in the repository (\`Sources/…\`), not by the copy's
folder.

$rules

$(cat "$brief")"
resuming=()
if [ -n "$resume" ]; then
    resuming=(--conversation "$resume")
    prompt="This follows the review you made earlier in this conversation. The copy of the checkout you read then is
gone; the same commit is now at $copy, made the same way, so read files there (paths in the repository are as before).
As before: review only, change no file, work yourself, don't build or run tests, and name files by their path in the
repository. Changes under review are those since $base. Report by the same rules as before
(scripts/lib/review-rules.md).

$(cat "$brief")"
fi
if [ "$print_prompt" = 1 ]; then
    printf '%s\n' "$prompt"
    exit 0
fi

events="$out.events.jsonl"
progress="$out.progress"
: >"$out"
echo "$(date +%H:%M:%S) model: $model ($chosen)" >"$progress"
# A line a step as it comes: when the run began and in which conversation, each tool used and on what (a step refused
# or failed marked so, with why), and its end. Every reader of the stream passes over a line that isn't JSON, or an
# event of another shape: the progress filter sits in the run's pipe, and one that stopped would cut the run short.
progress_lines='
  fromjson? | try ((now | localtime | strftime("%H:%M:%S")) as $at
  | if .event == "init" then "\($at) began: conversation \(.conversation_id)"
    elif .event == "step_update" and .step_update.step_type == "tool"
      and (.step_update.state == "DONE" or .step_update.state == "ERROR") then
      (.step_update.tool_info.parameters // {}) as $p
      | "\($at) \(.step_update.tool_name) \($p.CommandLine // $p.Command // $p.Path // $p.AbsolutePath
          // $p.DirectoryPath // $p.SearchPath // $p.Query // $p.Pattern // "")"
        + (if .step_update.state == "ERROR" then
             " FAILED: \(.step_update.tool_info.error.message // .step_update.tool_info.error // "")" else "" end)
    elif .event == "result" then "\($at) ended: \(.result.status)"
    else empty end) catch empty'
{
    (cd "$copy" && agy ${resuming[@]+"${resuming[@]}"} -p "$prompt" --model "$model" --mode auto --sandbox --settings "$settings" \
        --print-timeout 0 --output-format stream-json 2>"$out.log") \
        | tee "$events" | { jq --unbuffered -R -r "$progress_lines" || cat >/dev/null; } >>"$progress"
} || true
jq -R -r 'fromjson? | select(.event? == "result") | .result.response? // empty' "$events" \
    | awk -v from="$copy" -v to="$checkout" '{ while ((i = index($0, from)) > 0) $0 = substr($0, 1, i - 1) to substr($0, i + length(from)); print }' \
    >"$out" 2>/dev/null || true
if ! grep -q '[^[:space:]]' "$out"; then
    echo "scripts/gemini-review.sh: Gemini wrote no report; what it did is in $progress, its log in $out.log" >&2
    # Why, where agy said: a tool refused for want of asking is the usual one.
    why="$(grep -v '^[[:space:]]*$' "$out.log" 2>/dev/null | tail -n 1 || true)"
    [ -z "$why" ] || echo "scripts/gemini-review.sh: agy said: $why" >&2
    exit 1
fi
conversation="$(jq -R -n -r '[inputs | fromjson? | select(.event? == "init") | .conversation_id] | first // ""' \
    "$events" 2>/dev/null || true)"
echo "Gemini's review: $out (model $model, $chosen; what it did: $progress; conversation $conversation)"
