# Making a change

How a change is made here, from `/change` to landing on `main`, what it is checked with, and what `/away` changes.
How much of this a change goes through follows from two things: its size, and whether it is critical.
What stands over it is in [principles.md](../principles.md); how a review is reported, in [reviews.md](reviews.md).

## Starting

- **`/change`, then what is wanted, in the owner's words.**
  Options before the text set what the defaults below would otherwise choose:
  `small` or `large`, `critical`, `design:` and `review:` with the reviewers, `default` or `none`, the QA option (`qa-noask`, `qa-ask`, `qa-background` or `no-qa`, "Checking"), `no-land` (leave it on its branch), and `away` (as `/away`).
  `default` is the reviewer the table below picks, as leaving the option out is.
  A reviewer is `gemini` or `neon` for the newest Gemini Neon, `codex`, `chatgpt` or `astra` for the newest GPT Astra, `opus` for Claude Opus and `fable` for Claude Fable, with its effort when it isn't the reviewer's own (high for Neon, Astra and Opus, medium for Fable): `gemini-medium`, `chatgpt-xhigh`, `fable-high`;
  several are separated by commas (`review:neon,astra`).
  Each review script picks the newest of its model from its CLI's list and takes the effort as `--effort`;
  it falls back to the model it names when the list holds none, and refuses to run when the newest hasn't the effort asked for.
  `--model` names a model outright, for anything else.
  Opus and Fable need no script: each is an agent of the session ([reviews.md](reviews.md), "Reviews by Claude models").
  Anything else the owner writes is read as written.
- **`/change` after a discussion takes what was settled in it as part of the request.**
  The direction agreed is written down before the work starts (in the plan of a large change, in the first message of a small one), with the owner's words quoted where they settled something, so it outlives the conversation.
  The first message says in a few lines what it takes from the discussion, and the checkpoint asks only what the discussion left open.
- **The first message names the size and risk chosen, and the checks that follow from them**, then the work goes on without waiting for an answer.
- **Large** is a change that needs a plan to hold it together: several parts, more than a day's work, or more than one area of the app.
  Anything else is small.
- **Critical** is a change that can lose or damage files, touches undo or the write engine, changes what runs at the same time, changes saved state that must keep loading (settings, tabs, tab and window views), touches permissions or security, or touches a path whose speed people feel (listing, scrolling, opening and filtering folders, previews).
  These are the release blockers of [reviews.md](reviews.md), caught before they are made.

## What follows from size and risk

| | Small | Large | Critical, any size |
|---|---|---|---|
| Design | none | `docs/plans/<name>.md` | a short one, in the checkpoint; the plan too if large |
| Design review | none | Neon | Neon |
| The owner's checkpoint | none | yes | yes |
| Code review | none | Neon | Neon |
| QA agent | none | yes | yes |
| Hand checks | one look, if it shows | yes | yes |

A large, critical change takes the more of each.
An option given with `/change` wins over the table.

One reviewer a stage, and that reviewer is Neon (the owner, 2026-12-14): Astra, Opus and Fable review only when `design:` or `review:` names them.
What each reads best, for choosing one: Astra a design or an algorithm (a layout done twice, an offset that isn't the one thought), and Neon what breaks between parts of the code (two parts each right alone and wrong together).

## The bar

- **A case someone can meet is handled, however rarely they meet it.**
  The app does an operation millions of times, so how often counts across all of them, by everyone ([principles.md](../principles.md), "Safety is weighed, not absolute").
  An operation leaves every file whole somewhere at every step, so a power cut, a crash, a full disk or a disk pulled out at any moment loses nothing.
  For files, the cases also include names that clash by case or accents, a file changed or removed by another app during an operation, permission refused part way, a network share lost, a cancel half-way, and two operations on the same items.
- **File safety is never traded away.**
  A way to lose or damage files in a case someone can meet is fixed, or waits for the owner;
  it is never left on purpose.
  Only a cost to the ordinary case (a slower common operation, an extra question or step) is the owner's to weigh.
- **A contrived case** (principles.md: several unusual things lining up at once, a disk that lies, an archive made to do harm) **gets a guard when the guard costs next to nothing**;
  otherwise it goes to the owner as a choice, with what the guard would cost.
- **Beyond those, a guard stops at the signs in principles.md**, and what was left goes in the report with how often it would be met, what fixing it would cost, and a recommendation.
- **When in doubt, the owner is asked**, in the shape principles.md gives.
- **How it looks and moves is held to the system's and the rest of the app's:** laid out and spaced as what is around it, with no flicker, jump, stale picture or lost selection as it changes;
  `windowShot` for what draws on screen ([tools/capture/README.md](../../tools/capture/README.md)).
  A cost to how it looks or feels needs the owner's yes, as a cost to speed does.
- **What a change can make slower or heavier is measured, before and after on this Mac, by the measure for it:**
  - the main thread, where opening, going back into or filtering folders changes: `scripts/stalls.sh`;
  - scrolling, where drawing rows or cells changes: `scripts/frame-times.sh`;
  - work done, where a path runs for every item, or a fix is for speed: a CPU-time test (`CPUTime.measureThread`);
  - memory, where something is kept per item or cached: the app's footprint in a folder of thousands, and whether it comes back down after leaving the folder;
  - reads, where a change reads more of each file or reads ahead: the reads per item, which a slow network share shows first;
  - battery, where work runs in the background or on a timer: CPU and wakeups at rest, as [battery.md](../state/battery.md) measures them;
  - launch, where something is added at launch: the time to the first window.

  A change that can make none of these worse isn't measured.
  A slowdown is what someone would notice, not a few percent between runs.
  A cost to any of them needs the owner's yes;
  a gain found outside the change goes in the report.

## Design (large or critical)

- Read [decisions.md](../decisions.md) and the [behavior/](../behavior/) pages of the areas changed.
- **A large change's plan is `docs/plans/<name>.md`, and it is the work's memory.**
  It holds what someone does and sees when it works, as numbered scenarios, and what must stay as it is;
  the design;
  the parts it is built in;
  the owner's answers, quoted;
  each review finding and what was done with it;
  and what was checked.
  It is kept true in the commits that do the work, and read again after the conversation is compacted or the work is handed over.
  Once the change lands, the plan moves to [records/](../records/).
- **The design is reviewed before it is built** when the table or the options call for it;
  the review scripts see the plan as part of the branch's change.
- **Then one message to the owner: the checkpoint.**
  It gives the scenarios;
  what is the owner's to say (how the app behaves, an entry of decisions.md the design goes against, a new setting and whether it belongs to the pane or the app, a cost to speed or a step added to a common action, work growing past twice the size expected), and any doubt, each put as principles.md says;
  and which `*GUITests` suites the change would run, for the owner to say when, or whether.
  Each comes with a recommendation.
  Work goes on with whatever doesn't wait on the answers.

## Building

- A large change is built in parts;
  each part builds, passes its tests and is committed.
- A test is never loosened, and no wait is added, to make it pass.
- The cases to try are those that apply, with one line in the report on any left out and why:
  a folder of thousands of items;
  a folder changed by another app while it is shown;
  a result that arrives after the pane has moved on;
  the selection, focus and scroll position kept;
  two windows, both panes, a tab view;
  undo;
  quitting and opening again;
  light and dark;
  an external disk;
  a name with accents.

## Checking

- **A test skipped is not a test passed.**
  The report counts the tests skipped;
  without the fixtures, the tests that read them are skipped.
- **Hand checks are scenarios saved in `build/checks/<name>/`** ([tools/capture/README.md](../../tools/capture/README.md)).
  They are long runs between views, panes and tabs that check the selection, what moved and what the bars say, with a picture of every change to how the app looks.
  They are run again after the review fixes.
- **The QA agent gets the scenarios, the cases above and the bar, not the change's code**, and writes its own runs from them in the built app.
  What it finds is weighed like a review's findings.
- **Hand checks and the QA agent's runs are in the background, and only the runs that need the front take it** (the owner, 2026-12-14): a picture from the screen, the active look, or what the app does as it becomes or stops being the active app ([code.md](code.md), "A hand check runs in the background unless it needs the front").
  The QA option says what happens to those runs; it covers the hand checks of whoever makes the change as well as the QA agent's:

  | Option | Runs in the background | Runs that need the front |
  |---|---|---|
  | `qa-noask` (or `qa`), the default where the table gives a QA agent | run | take the front without asking |
  | `qa-ask` | run first | put to the owner together, in one message (how many, how long, what each checks), and run on the owner's yes |
  | `qa-background` | run | not run: the report lists each, with what it would have checked |
  | `no-qa` | no QA agent; the hand checks run as `qa-noask` | |

  A run left out under `qa-background`, or by the owner's no under `qa-ask`, is reported as not checked, never as passed: what only the screen shows (a view that didn't redraw, a flash) is not covered.
  `qa`, `qa-noask`, `qa-ask` or `qa-background` gives a small change a QA agent.
- **Every QA run has a reason it can name** (the owner, 2026-12-13): a new case;
  the same case with one thing changed (light and dark, another view, two panes);
  a glitch run again to see whether it is real and how often;
  the same action repeated quickly to find a race;
  or a check again after a fix.
  The agent plans its cases first, reads the scenario steps (`Sources/BrowseyAppKit/Automation/Scenario.swift`) before writing its runs, keeps each case to one run so a step that fails doesn't send it back to the start, and puts its runs where the tests are weakest: how it looks, focus, dark mode, limits.
  What the steps can't drive (holding a modifier key alone) it says at the start, rather than trying around it.
  It runs the build of the latest commit.
  A rerun because its own scenario was wrong is what this rules out. A small change has no QA agent unless a QA option asks for one, and where the tests already cover its behavior one adds little.
- **No agent makes tens of thousands of folders or files** (the owner, 2026-12-15): what a check makes is as few as its case needs, a few thousand at most, in the session's scratch folder (outside the home folder), and deleted when the checks end.
  A case about a large folder uses one already there (the fixtures in `~/Library/Caches/browsey-dev`, the test folders in `~/z-tmp`), or measures at two smaller sizes and says how the time grows.
  Only scenarios, reports and pictures stay in `build/checks/<name>/`.
  The brief of every agent that runs checks says so.
  Why: a QA agent's 1.06 million folders, left in `build/checks/` inside the home folder, made the home folder's size take 13 s instead of a few.
- **Before the code reviews, one pass over the diff looks for what can be simpler** (`/simplify` in Claude Code).
- **Before a review, the change is ready for one**: it is committed, it builds, `scripts/ci.sh --affected` passes, and the subclasses, overrides and callers of a method whose behavior, signature or order of calls changed are found (`rg`) and named in the brief.
  A reviewer's time goes to what the tests can't show.
- **The full `scripts/ci.sh` runs while the reviews read, not before them** (the owner, 2026-12-14): it takes minutes, and a review 5 to 15, so it ends first, and a failure is fixed with the review's findings.
- **Each commit is built on its own again only after the history was rewritten** (a squash, or a rebase that edited commits): otherwise each part was built and tested as it was committed.
- **The code reviews and the QA agent run side by side** (the owner, 2026-12-14): where more than one review is asked (`scripts/codex-review.sh`, `scripts/gemini-review.sh`, an Opus or Fable agent), they read the code at once, and the QA agent works in the built app meanwhile.
  Each reviewer is told what reviews.md's "What a reviewer is told" says: the scripts, or the agent's prompt, give the rules for reporting, and the brief the plan, the parts at risk, the owner's decisions and the bar above.
  Findings are checked and fixed in the checkout as they come, while the others still read: Gemini reads a copy of its own, and Opus and Fable worktrees of their own (reviews.md).
  Only while Codex reads is the checkout left unedited, as Codex reads the checkout itself; the work meanwhile is what doesn't edit it (the QA agent's runs, checking findings, the report).
- **Each finding is checked against the code before anything is fixed.**
  A real one gets a test that fails without its fix, written before the fix.
  One that can't be made concrete, or needs several unusual things at once, goes to the owner unfixed, with what its fix would add (state, a lock, a queue, a retry, another round), unless its guard costs next to nothing, as the bar above says: principles.md's signs of a guard built too far are not passed for a reviewer's finding.
  One ordinary event at any step (a power cut, a disk pulled out, another app writing) is a real case, not a contrived one, however short the window.
- **Where more than one reviewed, each is given the others' findings to weigh**: `--resume` for a script's, a message to the same agent for Opus or Fable.
- Blockers and findings to fix before a release are fixed, and so is anything a fix brought.
  A further round comes when the last one led to fixing a blocker, or a finding a fix brought in;
  small fixes to findings that can wait call for none (the owner, 2026-12-14).
  It reviews the last round's fixes and what they reach (the callers of what changed, the state it changes, the paths that now behave differently), followed as far as the reviewer judges they lead, from `--base` at the commit before the fixes, told what earlier rounds left on purpose so it isn't raised again.
  What it notices beyond that it lists a line each under "Outside the fixes", for the report;
  nothing is fixed for those in the change unless one is a blocker.
  Once its blockers and findings to fix are fixed, a round whose other findings are all rare, contrived or can wait ends the reviews: the change is done, not unreviewed.
  Where a third such round still finds a blocker, the reviews stop and the owner is asked, as the change may need another design rather than another round.
  Why: a fix's faults sit where the changed code meets code that didn't change, so a later round follows the fix there rather than reading only its lines; and every round finds something, so only what it fixed decides whether there is another.
- **After the fixes, the affected tests and the hand checks run again.**

## Landing

Unless `no-land` was given, the change lands once all of these hold:

- nothing waits on the owner;
- the reviews have nothing left to fix;
- the branch is rebased on the latest `main`, and a full `scripts/ci.sh` passes on it;
  one that passed already counts when `main` hasn't moved since and only Markdown files have changed (no test reads the repository's Markdown), so it isn't run again for a fix to the docs (the owner, 2026-12-14);
- the GUI suites the owner said to run have passed.

Before it lands, the branch's commits are squashed into one for the change, and one for each fix found on the way that stands on its own (older than the change, or one that changes behavior apart from it) (the owner, 2026-12-14).
Each review round's fixes go into the commit they fix;
the plan, moved to [records/](../records/), keeps each round's findings.
Each commit is then built on its own (`swift build --build-tests`), as the history was rewritten;
the tests are not run again where the last commit's tree is the one tested, but for Markdown.
`main` then moves to the branch by fast-forward, and nothing is pushed.
A test that fails on `main` as well isn't fixed in the change;
the report says so.
When something waits on the owner, or `no-land` was given, the work stays on its branch and the report says why.

## While the owner is away

`/away`, or `away` with `/change`, says the owner is away until their next message.

- **Nothing waits for the owner, and the work doesn't stop between its parts**;
  a background run is waited on, not left.
- **What the checkpoint or a doubt would have asked is decided instead**, by decisions.md, principles.md and what the owner has said in the conversation.
  Where files are at stake, the safe answer is taken: a guard can be taken out later, and a lost file can't be brought back.
  Otherwise, the choice is what is easiest to change later: closest to Finder and the system, the smaller change, no new setting.
- **Each decision is written in the plan as it is made** (in the report, for a small change): the question as it would have been put, the answer taken and why, and the commit to revert for another.
- **The GUI suites the change reaches are run**, as the screen is free.
- **`qa-ask` is `qa-noask`**: the runs that need the front take it without asking (the owner, 2026-12-14). `qa-background` stays as it is, as the owner chose it.
- **First, before anything else, the Mac is kept awake**: the desktop app's keep-awake for the session, so any approval it needs comes while the owner is still there.
- **Where GUI suites or window shots will run, the display is kept on and the screen unlocked too**, as a locked screen fails them ([debugging.md](debugging.md)): `scripts/keep-screen-on.sh --while $PPID`, started in the background from the agent's shell, renews a minute at a time while the agent's CLI runs, for 12 hours at most, and is stopped once the work is done.
  Before each such run, whether the screen is locked is checked (`ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked`);
  a locked screen can't be unlocked by the agent, so the run waits for the owner, and the report says so.
- **Still the owner's:** an entry of decisions.md (none is added, changed or gone against; where one stands in the way, the report says so), anything pushed, published or sent, and deleting anything this session didn't make.
- **A part that would grow past twice its size, or would need a new entry in decisions.md, is set aside**, and the rest is finished.
- **It lands as "Landing" says**, with nothing set aside counting as nothing waiting on the owner.
  The report opens with the decisions made for the owner.

## The report

1. What was done, in a few lines.
2. What was checked and how: the tests run and skipped, the hand checks and what they showed, which runs took the front, and those left out under `qa-background` or by the owner's no, with what they would have checked; speed before and after.
3. What might surprise the owner or someone using the app.
4. Where the work departed from the plan, and why.
5. Findings left, in the groups of reviews.md, each with a recommendation, and what was left on purpose.
   Every finding of every round in one table: who raised it, whether it was confirmed in the code (reproduced or read), what was done, and whether it was real, contrived or wrong, so that how each reviewer does is known from the records rather than from memory.
6. What was found outside the change and left alone.
7. What waits on the owner, if anything, and whether the change landed.
8. **The models that reviewed and checked, in bold**: each with its exact name, version and effort as the review script's last line gives it (**gpt-6.3-astra at high effort**), or as the agent ran it (**claude-fable-5-2 at medium effort**), whether it was the newest listed or a fallback, and the QA agent's model.

A small change's report is the lines of these that apply;
one made while the owner was away opens with the decisions made.

## Examples

```text
/change
Show the folder's item count in the path bar.
```

```text
/change large design:astra review:neon,opus no-land
Tags in the sidebar, each one listing the files that have it.
```

```text
/change small critical away
Make a copy that fails half-way leave the destination as it was.
```
