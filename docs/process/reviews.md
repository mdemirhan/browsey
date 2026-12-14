# Reviews

How a review of Browsey's code is reported, whoever makes it.
A reviewer asked to look at one part hands its findings back laid out this way, so the report is not sorted again afterwards.
[principles.md](../principles.md) says how safety is weighed, which the bar below follows.

## Each finding

Every finding, fixed or not, says:

- **Where it is and what goes wrong**: the file and line, the fault in a sentence, and the case in which someone meets it.
- **How likely and how bad, as two marks.**
  A finding can be rare and harmful (a file lost at a power cut) or common and harmless.
  These two are what the owner decides on.
- **How it was checked**: "reproduced" or "read only".
- **Whether it comes from a fix made in the same review.**
  Those have a line of their own and are never left for later.
- **Its level**: blocker, should fix before release, or can wait.
- **A recommendation**: fix it or leave it, why, and how it would be fixed (the change in a sentence or two, where it goes, and what it costs or puts at risk).
  A finding left has one too, whichever group it is in: "leave it" says what would change that, and a finding that needs the owner's choice names the choice recommended.

A reviewer also lists, a line each, what it looked at and found right, so that what was covered is known.

## Release blocker or not

Blockers lead the report, and when there are none its first line says so.
A blocker is never left by whoever reviews: if it seems one shouldn't be fixed now, the report says why and the owner decides.

A finding blocks a release when:

1. It loses or damages someone's files in a way that can't be undone, in a case a real person would meet.
   Acting on the wrong item counts, and so does telling of success for something that came out wrong.
   What Undo or the Trash brings back is not lost.
2. It weakens security or privacy: a file escaping macOS's checks, a write outside the folder chosen, something the person asked to have removed being kept.
3. It crashes or hangs the app in ordinary use, with no special disk and no contrived timing.
4. Something that worked in the last release no longer does;
   saved tabs, settings, tab views and window views that fail to load are that.
5. A new feature's main path doesn't work: what the release notes would name has to do what they say.
6. It comes from a fix made in the same review, until it is fixed or the fix taken back.

Not blockers: what is rare and harmless, what only looks off, slowness no one would notice, missing tests (unless the path untested is one of the six), docs and comments, and code that goes against a decision without hurting anyone, which is "should fix".

A loss that can't be undone but needs a contrived case (several unusual things lining up at once, a disk that lies, an archive made to hurt whoever made it: [principles.md](../principles.md)) is not a blocker by itself.
It goes under "It needs a choice from the owner", with what guarding against it would cost the ordinary case.

## What was found and not fixed

Each finding left goes into one group, by why it was left, with a line saying so, and under it the recommendation: whether it should be fixed after all, why, and how.
The group says why it wasn't fixed in the review;
the recommendation says what to do about it now, so the owner can answer each with a yes or a no.

- **The fix costs more than the problem.**
- **It needs a choice from the owner.**
  How the app behaves, or how it is built, is the owner's to say.
- **Rare.**
- **Harmless.**
- **Couldn't be made concrete.**
  No way someone meets it could be named, step by step, with where it goes wrong.
- **Couldn't be tested.**
  The fix or the claim needs a disk, a device or a setup the machine hasn't;
  it may be cheap, but it can't be shown to work.
- **Older than the change.**
  A real fault, but not from the work under review.
- **Already decided.**
  In [decisions.md](../decisions.md) or [known-issues.md](../state/known-issues.md), so it isn't raised in every review.
- **Could simply have been done.**
  Nothing stood in the way.
  This group is empty when a review ends: those are fixed, not listed.

## What a reviewer is told

Another model follows what it is told on the run more than what a page says, so what matters goes into each run.

- **How to report comes from the review scripts, on every run** (`scripts/lib/review-rules.md`, after their lines on
  how to work and before the brief; a review resumed is reminded of it in a line).
  It asks for a way someone meets each finding, step by step, or else a line under "Couldn't be made concrete";
  a case that needs several unusual things together placed with the owner's choices rather than the blockers, with
  what guarding against it would add;
  "blocker" kept for the six above, with how likely and how bad marked apart;
  how each finding was checked;
  the callers and overrides of what changed looked at;
  every blocker and five or so other findings in full, the rest a line each that still names where, the level and what goes wrong;
  and what was found right.
  `--print-prompt` prints what a script would send, without running a model.
- **The brief carries what is the change's own**: what to review, the plan, the parts at risk, what the owner has
  decided in the owner's words (taken as settled, unless the reviewer sees a cost the owner may not have known),
  and the subclasses, overrides and callers of what changed, found by whoever writes the brief, as a reviewer
  reading a part may not see who else calls it.

What each reads best (the owner, 2026-12-13): ChatGPT's Astra a design or an algorithm, where a contrived case costs
least to weigh; Gemini's Neon the code, where faults between parts are found.
Astra leans to the contrived (a race needing timing no one meets, raised again round after round), and Neon to
calling a finding graver than it is and to reading a design's words more than its intent: both are why each finding
is checked against the code before anything is fixed (changes.md).

## Reviews by other models

A review by Gemini runs through `scripts/gemini-review.sh --brief <file> --out <file>`, which reviews the branch's changes since it left `main`, committed or not, and writes the report to `--out`.
The brief says what to look at, and the script adds how to report ("What a reviewer is told").
It takes 5 to 15 minutes, so an agent runs it in the background.
Gemini works in a copy of the checkout made for the run (a clone at the branch's commit with the uncommitted changes and new files copied in, deleted when it ends), with every tool agy gives it: it searches with `rg` and `git grep`, and reads git's view with `git diff`, `git log`, `git show` and `git blame`.
Whatever it writes stays in the copy, and its commands can't write outside it; building and running tests are refused, as one test run at a time is allowed on this Mac and a review needs neither.
Put what the brief needs in its text rather than naming a file elsewhere on the Mac (a list of findings in a scratch folder): the copy holds the repository only, and its commands can't reach outside it.
A tool agy would ask about first ends a headless run on the spot, with no report and its status still SUCCESS: the script allows beforehand what a review needs (reading the copy's `.git`, which agy guards as a sensitive path), and a run that wrote no report says so with agy's reason, from `<out>.log`.
What it does shows as it goes, a line a step, in `<out>.progress` (each file read, search or command, each one refused or failed marked so with why, then how the run ended): an agent watches that file rather than waiting on the report, so a run that stalls or goes astray is seen early. Every event agy sent is in `<out>.events.jsonl`.
The run's conversation id is in both and in the script's last line: `scripts/gemini-review.sh --resume <conversation> --brief <file> --out <file>`, with the same `--base` as the run it follows, asks about the report afterwards, or hands it other reviewers' findings to weigh, in the same conversation and a new copy with the same tools. (`agy --conversation <id> --mode plan` by hand can't run a command, and a headless run that tries one ends with no answer.)
It runs the newest Gemini Neon in `agy models`, at the effort `--effort` gives (high by default), falling back to Gemini 4 Neon when the list holds none; `--model` names another model outright, and `--base` another commit to review from.
Don't call `agy` by hand: the script's header says why each of its flags is what it is, and a headless run in the checkout itself would write files and run commands there on its own.
What Gemini reports is checked against the code and this page's bar before anything is fixed: it is a reader, not a judge.

A review by ChatGPT runs through `scripts/codex-review.sh --brief <file> --out <file>`, with the same brief, the same `--base`, and the same report to `--out`; it takes 2 to 15 minutes, so an agent runs it in the background too.
Codex reviews the checkout itself, in its read-only sandbox: every command it likes runs, and macOS refuses every write, a build included, so no copy is made. Leave the checkout unedited while it runs.
It runs the newest GPT Astra in `codex debug models` at high effort by default, falling back to GPT 6.3 Astra when the list holds none (`--model`, `--effort` for others), without the user's Codex settings, plugins or subagents.
What it does shows a line a step in `<out>.progress`, every event in `<out>.events.jsonl`, and the thread's id in the script's last line.
`scripts/codex-review.sh --resume <thread> --brief <file> --out <file>` asks about the report, or hands it other reviewers' findings to weigh, in the same thread and the same sandbox, without the code being read again.
The script's header says why each flag is what it is; don't call `codex` by hand.
Neither script is handed a diff: each model reads what it needs with its own tools, from the base it is given.
Each names the model it ran, and why that one, in the first line of `<out>.progress` and in its last line (`scripts/lib/review-models.sh`).

## Reviews by Claude models

A review by Claude Opus or Claude Fable runs as an agent of the session, with no script: the `Agent` tool with `model` `opus` or `fable`, and `effort` high for Opus and medium for Fable unless `/change` named another (`opus-xhigh`, `fable-high`).
Its prompt is the brief, then `scripts/lib/review-rules.md` as it stands, then the commit to review from (where the branch left `main`, or the `--base` a second round would get): it reads the change with `git diff`, `rg` and the files themselves, as the scripts' models do, and is handed no diff.
It works in a worktree of its own (the `Agent` tool's `isolation: "worktree"`), so the checkout goes on being worked in while it reads (changes.md, "The code reviews and the QA agent run side by side").
Such a worktree can start at an older commit, so the agent is told to begin with `git checkout --detach <commit>`, the change's last commit, and to write nothing, build nothing and run no tests there.
What isn't committed isn't in its worktree: the change is committed before the review.
Its report is its last message; whoever started it keeps it as a script's `--out` would be kept, and asks about it, or hands it other reviewers' findings to weigh, by a message to the same agent rather than a new one.
The report names the model as the agent ran it (its exact id and effort).
What it reports is checked against the code like any other reviewer's.
