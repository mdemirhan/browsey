#!/bin/bash
# Usage: scripts/codex-review.sh --brief <file> --out <file> [--base <commit>] [--model <model>] [--effort <level>]
#        scripts/codex-review.sh --resume <thread> --brief <file> --out <file>
#        scripts/codex-review.sh --print-prompt [--resume <thread>] --brief <file> [--base <commit>]
#
# `--print-prompt` prints what would be sent and runs no model: what the model is told can be read, and tested.
#
# A review by ChatGPT, through the Codex CLI (`codex exec`), of this checkout's changes since <base> (where the branch
# left main, by default), committed or not. The brief says what to review; how to report comes from
# scripts/lib/review-rules.md, added to every run (docs/process/reviews.md, "What a reviewer is told"); the report is
# written to <out>. Runs in the foreground until Codex is done, often
# 2 to 15 minutes: an agent runs it in the background.
#
# `--resume <thread>` sends the brief as a follow-up in the thread of an earlier run, with the same sandbox and
# model: a question about the report, or findings from other reviewers to weigh, without the code being read again.
#
# What it does as it goes is written beside the report, a line a step: <out>.progress (the time, then each command
# Codex ran with its exit code, each one that failed marked so with the first line of its error, and how the run
# ended), which `tail -f` or a watch shows; <out>.events.jsonl has every event Codex sent, and the thread's id is in
# both and in the script's last line.
#
# Why it is run this way, so no one has to find out again (codex-cli 0.177, 2026-12-12):
# - Codex reviews the checkout itself, in its read-only sandbox (Seatbelt): every command it likes runs (git, rg,
#   sed, find), and every write is refused by macOS, in the checkout, in $TMPDIR and everywhere else, as is the
#   network for its commands; `swift build` fails at once. So there is no copy of the checkout to make, as there is
#   for Gemini, whose agy has no mode that reads freely and writes nothing. The checkout isn't edited while it runs.
# - `codex exec` with the brief as the prompt, not `codex exec review`: the review subcommand follows its own
#   instructions and answered a commit in three lines of its own format, where `exec` followed
#   docs/process/reviews.md (one trial each, on the same commit, 2026-12-12).
# - `approval_policy = "never"`: exec can't ask anyone, so a command the sandbox would need approval for fails at
#   once rather than waiting, and the run says it failed.
# - `--ignore-user-config`: the user's ~/.codex/config.toml starts MCP servers (one with a 120 s start), plugins,
#   a notify program at each turn's end and subagents, none of which a review wants. Sign-in still comes from
#   ~/.codex. The model and effort are given here instead: the newest GPT Astra in `codex debug models`, at high
#   (scripts/lib/review-models.sh), so a new version is used the day Codex lists it; gpt-6.3-astra, the newest on
#   2026-12-13, when the list holds none. `--model` names a model outright. The model and effort run are the first line
#   of <out>.progress and in the script's last line, for the report to name.
# - `--disable multi_agent`, and the prompt asks it to work itself: a headless run ends with the model's own
#   answer, so work handed to a subagent never reaches the report (as a Gemini run showed, 2026-12-05).
# - The prompt goes in on stdin (`-`): a long brief fits, and exec doesn't wait on a stdin left open.
# - Not `--ephemeral`: the thread is kept in ~/.codex/sessions so `--resume` can continue it.
# - `--json`, so a run can be watched as it goes; `-o` writes the last message, the report, to <out>.
# - No diff is handed to it: it reads what it needs with its own tools, from <base>.
# - How to report (a finding's path to meet it, what a blocker is, the contrived case for the owner to weigh, five or
#   so findings in full) comes from scripts/lib/review-rules.md on every run, after the lines above and before the
#   brief, so it doesn't hang on whoever writes the brief remembering it; a run resumed is reminded of it in a line.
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
fallback="gpt-6.3-astra"
while [ $# -gt 0 ]; do
    case "$1" in
    --brief | --out | --base | --model | --effort | --resume)
        [ $# -ge 2 ] || { echo "scripts/codex-review.sh: $1 needs a value" >&2; exit 2; }
        # An option where its value should be (`--effort --print-prompt`) is a value left out, not the value.
        case "$2" in --*) echo "scripts/codex-review.sh: $1 needs a value, not $2" >&2; exit 2 ;; esac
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
    *) echo "scripts/codex-review.sh: unknown argument $1" >&2; exit 2 ;;
    esac
    shift
done
[ -n "$brief" ] && [ -f "$brief" ] || { echo "scripts/codex-review.sh: --brief <file> is needed" >&2; exit 2; }
if [ "$print_prompt" = 0 ]; then
    [ -n "$out" ] || { echo "scripts/codex-review.sh: --out <file> is needed" >&2; exit 2; }
    command -v codex >/dev/null || { echo "scripts/codex-review.sh: codex (the Codex CLI) isn't installed" >&2; exit 2; }
    command -v jq >/dev/null || { echo "scripts/codex-review.sh: jq isn't installed: the events are read with it" >&2; exit 2; }
fi
rules="$(cat scripts/lib/review-rules.md)"
chosen="named with --model"
if [ -z "$model" ] && [ "$print_prompt" = 0 ]; then
    status=0
    model="$(listed_models codex debug models | newest_astra "$effort")" || status=$?
    case "$status" in
    0) chosen="the newest Codex lists" ;;
    2) exit 2 ;;
    *)
        model="$fallback"
        chosen="the fallback, as Codex's list of models held no GPT Astra"
        echo "scripts/codex-review.sh: no GPT Astra in Codex's list of models; using $fallback" >&2
        ;;
    esac
fi
[ -n "$base" ] || base="$(git merge-base main HEAD)"
base="$(git rev-parse --verify "$base^{commit}")"
[ "$print_prompt" = 1 ] || out="$(cd "$(dirname "$out")" && pwd)/$(basename "$out")"

if [ -n "$resume" ]; then
    prompt="$(cat "$brief")

As before: review only, change no file, work yourself without subagents, and don't build or run tests. Report by the
same rules as before (scripts/lib/review-rules.md)."
else
    prompt="You are reviewing the changes in this git checkout (the working directory) since commit $base, committed or
not.

Review only: change no file and commit nothing. Your answer is the review itself, as the brief below asks. The
sandbox is read-only, so a write is refused anyway.

Use whatever helps you read the code: \`rg\`, \`git diff $base\` (every change under review, committed or not;
\`git status\` shows the new files), \`git log\`, \`git show\`, \`git blame\`, and reading whole files. Search rather
than guess a file's path. The project's rules for agents are in CLAUDE.md.
Don't build the app or run its tests (\`swift build\`, \`swift test\`, \`xcodebuild\`, the scripts that run them):
only one test run at a time is allowed on this Mac, and a review needs neither. To see what a test covers, read it.

Work yourself, without handing work to subagents: this run ends with your own answer, and what a subagent finds
after it never reaches the report.

$rules

$(cat "$brief")"
fi
if [ "$print_prompt" = 1 ]; then
    printf '%s\n' "$prompt"
    exit 0
fi

flags=(--ignore-user-config -m "$model" -c "model_reasoning_effort=\"$effort\"" -c 'approval_policy="never"'
    -c 'sandbox_mode="read-only"' --disable multi_agent --json -o "$out")
if [ -n "$resume" ]; then
    command=(codex exec resume "${flags[@]}" "$resume" -)
else
    command=(codex exec "${flags[@]}" -C "$PWD" -)
fi

events="$out.events.jsonl"
progress="$out.progress"
: >"$out"
echo "$(date +%H:%M:%S) model: $model at $effort effort ($chosen)" >"$progress"
# A line a step as it comes: when the run began and in which thread, each command and its exit code (one that failed
# with the first line of what it printed), any search of the web or MCP call, and the end. Every reader of the stream
# passes over a line that isn't JSON, or an event of another shape: the progress filter sits in the run's pipe, and
# one that stopped would cut the run short.
progress_lines='
  fromjson? | try ((now | localtime | strftime("%H:%M:%S")) as $at
  | if .type == "thread.started" then "\($at) began: thread \(.thread_id)"
    elif .type == "item.completed" and .item.type == "command_execution" then
      "\($at) \(.item.exit_code // "?") \(.item.command | sub("^/bin/(ba|z)sh -lc "; ""))"
        + (if (.item.exit_code // 0) != 0 then
             " FAILED: \((.item.aggregated_output // "") | split("\n") | map(select(length > 0)) | last // "")"
           else "" end)
    elif .type == "item.completed" and .item.type == "file_change" then "\($at) FILE CHANGE \(.item.changes // "")"
    elif .type == "item.completed" and .item.type == "web_search" then "\($at) web search \(.item.query // "")"
    elif .type == "item.completed" and .item.type == "mcp_tool_call" then "\($at) mcp \(.item.server // "") \(.item.tool // "")"
    elif .type == "turn.completed" then
      "\($at) ended: \(.usage.input_tokens // 0) tokens in, \(.usage.output_tokens // 0) out"
    elif .type == "turn.failed" then "\($at) FAILED: \(.error.message // .error // "")"
    elif .type == "error" then "\($at) error: \(.message // "")"
    else empty end) catch empty'
{
    printf '%s' "$prompt" | "${command[@]}" 2>"$out.log" \
        | tee "$events" | { jq --unbuffered -R -r "$progress_lines" || cat >/dev/null; } >>"$progress"
} || true
thread="$resume"
[ -n "$thread" ] || thread="$(jq -R -n -r '[inputs | fromjson? | select(.type? == "thread.started") | .thread_id]
    | first // ""' "$events" 2>/dev/null || true)"
if ! grep -q '[^[:space:]]' "$out"; then
    echo "scripts/codex-review.sh: Codex wrote no report; what it did is in $progress, its log in $out.log" >&2
    exit 1
fi
echo "Codex's review: $out (model $model at $effort effort, $chosen; what it did: $progress; thread $thread)"
