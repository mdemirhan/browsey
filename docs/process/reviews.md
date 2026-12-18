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

- **How to report comes with every run**: the review scripts add `scripts/lib/review-rules.md` after their lines on how to work and before the brief, and a Claude reviewer's prompt includes it.
  `--print-prompt` prints what a script would send, without running a model.
- **The brief carries what is the change's own**: what to review, the plan, the parts at risk, what the owner has decided in the owner's words (taken as settled, unless the reviewer sees a cost the owner may not have known), and the subclasses, overrides and callers of what changed, found by whoever writes the brief, as a reviewer reading a part may not see who else calls it.
  Put what the brief needs in its text rather than naming a file elsewhere on the Mac: Gemini reads a copy of the repository, and its commands can't reach outside it.
- **A change that touches a path is checked against [paths.md](paths.md)**, and its brief says so.
- **What a reviewer reports is checked against the code and this page's bar before anything is fixed**: it is a reader, not a judge.

Neon reviews every stage unless `/change` names another ([changes.md](changes.md)); for choosing another, Gemini's Neon reads best what breaks between parts of the code (two parts each right alone and wrong together), and ChatGPT's Astra a design or an algorithm (a layout done twice, an offset that isn't the one thought).
Astra leans to the contrived (a race needing timing no one meets, raised again round after round), and Neon to calling a finding graver than it is and to reading a design's words more than its intent: both are why each finding is checked against the code before anything is fixed ([reviewed-changes.md](reviewed-changes.md)).

A review asked of a session reads the code: it builds and runs tests only when asked, and marks its findings "read only".

## Reviews by other models

Each runs through its script, never `agy` or `codex` by hand: the script's usage says why each flag is what it is, which model and effort it picks, and what it writes.

```bash
scripts/gemini-review.sh --brief <file> --out <file> [--base <commit>] [--model <model>] [--effort <level>]
scripts/gemini-review.sh --resume <conversation> --brief <file> --out <file>
scripts/codex-review.sh --brief <file> --out <file> [--base <commit>] [--model <model>] [--effort <level>]
scripts/codex-review.sh --resume <thread> --brief <file> --out <file>
```

- Each reviews the branch's changes since it left `main` (or `--base`), committed or not, reads what it needs with its own tools, and writes its report to `--out`.
- Each takes 2 to 15 minutes, so an agent runs it in the background and watches `<out>.progress`, a line a step, rather than waiting on the report: a run that stalls or goes astray is seen early.
- `--resume`, with the conversation or thread id from the script's last line (and, for Gemini, the same `--base`), asks about the report or hands it other reviewers' findings to weigh.
- The model it ran, and why that one, is the first line of `<out>.progress` and its last line, for the report to name.
- Gemini reads a copy of the checkout, so the checkout goes on being worked in.
  Codex reads the checkout itself, in a sandbox that refuses every write: leave the checkout unedited while it runs.

## Reviews by Claude models

A review by Claude Opus or Claude Fable runs as an agent of the session, with no script: the `Agent` tool with `model` `opus` or `fable`, and `effort` high for Opus and medium for Fable unless `/change` named another (`opus-xhigh`, `fable-high`).
Its prompt is the brief, then `scripts/lib/review-rules.md` as it stands, then the commit to review from (where the branch left `main`, or the `--base` a later round gets): it reads the change with `git diff`, `rg` and the files themselves, as the scripts' models do, and is handed no diff.
It works in a worktree of its own (the `Agent` tool's `isolation: "worktree"`), so the checkout goes on being worked in while it reads ([reviewed-changes.md](reviewed-changes.md), "Reviews").
Such a worktree can start at an older commit, so the agent is told to begin with `git checkout --detach <commit>`, the change's last commit, and to write nothing, build nothing and run no tests there.
What isn't committed isn't in its worktree: the change is committed before the review.
Its report is its last message; whoever started it keeps it as a script's `--out` would be kept, and asks about it, or hands it other reviewers' findings to weigh, by a message to the same agent rather than a new one.
The report names the model as the agent ran it (its exact id and effort).
What it reports is checked against the code like any other reviewer's.
