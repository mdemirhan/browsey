# Making a change

How a change is made here, from `/change` to landing on `main`, and what it is checked with.
How much of this a change goes through follows from two things: its size, and whether it is critical.
What stands over it is in [principles.md](../principles.md); how a review is reported, in [reviews.md](reviews.md).
A large or critical change also follows [reviewed-changes.md](reviewed-changes.md) (its design, the reviews and the QA agent);
`/away`, or `away` with `/change`, follows [away.md](away.md).

## Starting

- **`/change`, then what is wanted, in the owner's words.**
  Options before the text set what the defaults below would otherwise choose:
  `small` or `large`, `critical`, `design:` and `review:` with the reviewers, `default` or `none`, the QA option (`qa-noask`, `qa-ask`, `qa-background` or `no-qa`, "Checking"), `no-land` (leave it on its branch), and `away` (as `/away`).
  `default` is the reviewer the table below picks, as leaving the option out is.
  A reviewer is `gemini` or `neon` for Gemini Neon, `codex`, `chatgpt` or `astra` for GPT Astra, `opus` for Claude Opus and `fable` for Claude Fable, with an effort after it where it isn't the reviewer's own (`gemini-medium`, `chatgpt-xhigh`, `fable-high`);
  several are separated by commas (`review:neon,astra`).
  How each is run is in [reviews.md](reviews.md).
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
One reviewer a stage, and that reviewer is Neon: Astra, Opus and Fable review only when `design:` or `review:` names them.

## The bar

- **A case someone can meet is handled, however rarely they meet it**, and file safety is never traded away ([principles.md](../principles.md), "Safety is weighed, not absolute").
  For files, the cases also include names that clash by case or accents, a file changed or removed by another app during an operation, permission refused part way, a network share lost, a cancel half-way, and two operations on the same items.
- **A contrived case, and a guard that grows, stop where principles.md says**, and what was left goes in the report with how often it would be met, what fixing it would cost, and a recommendation.
- **How it looks and moves is held to the system's and the rest of the app's:** laid out and spaced as what is around it, with no flicker, jump, stale picture or lost selection as it changes;
  `windowShot` for what draws on screen ([tools/capture/README.md](../../tools/capture/README.md)).
  A cost to how it looks or feels needs the owner's yes, as a cost to speed does.
- **What a change can make slower or heavier is measured before and after**, by the measure [code.md](code.md) ("Speed") gives for it.

## Before building

- Read the part of [behavior/](../behavior/) that covers what is changed.
- Look for the other copies of what changes, and for what depends on it ([code.md](code.md), "Writing code").
- A large or critical change: its plan, the design review and the checkpoint come first ([reviewed-changes.md](reviewed-changes.md)).

## Building

- A large change is built in parts;
  each part builds, passes its tests and is committed, each commit shaped as [code.md](code.md) ("Commits") says.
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
- A golden the change moves is updated by hand ([Tests/Golden/README.md](../../Tests/Golden/README.md)).
- A comment written follows "A comment says what the code can't" ([principles.md](../principles.md), and [code.md](code.md), "Writing code").
- A new command follows [commands.md](commands.md).
- A feature added or changed gets its line in [features.md](../features.md), which is also the guide's All Features page, and in the guide's page for its area where there is one ([site/README.md](../../site/README.md)).
  What a page says is checked against the app.
  The guide, features.md and the README are written as site/README.md's "Writing" says, and the README's sections shared with the guide change in both ("The README" there).
- What the change makes untrue in [behavior/](../behavior/) is updated in the same commit.

## Checking

- **`scripts/ci.sh --affected` while working, after `scripts/lint.sh` and `swift build --build-tests`** ([code.md](code.md), "Testing").
- **A test skipped is not a test passed.**
  The report counts the tests skipped;
  without the fixtures, the tests that read them are skipped.
- **Hand checks are scenarios saved in `build/checks/<name>/`** ([tools/capture/README.md](../../tools/capture/README.md)).
  They are long runs between views, panes and tabs that check the selection, what moved and what the bars say, with a picture of every change to how the app looks.
  They are run again after the review fixes.
- **Hand checks and the QA agent's runs are in the background, and only the runs that need the front take it**: a picture from the screen, the active look, or what the app does as it becomes or stops being the active app ([tools/capture/README.md](../../tools/capture/README.md)).
  The QA option says what happens to those runs; it covers the hand checks of whoever makes the change as well as the QA agent's:

  | Option | Runs in the background | Runs that need the front |
  |---|---|---|
  | `qa-noask` (or `qa`), the default where the table gives a QA agent | run | take the front without asking |
  | `qa-ask` | run first | put to the owner together, in one message (how many, how long, what each checks), and run on the owner's yes |
  | `qa-background` | run | not run: the report lists each, with what it would have checked |
  | `no-qa` | no QA agent; the hand checks run as `qa-noask` | |

  A run left out under `qa-background`, or by the owner's no under `qa-ask`, is reported as not checked, never as passed: what only the screen shows (a view that didn't redraw, a flash) is not covered.
  `qa`, `qa-noask`, `qa-ask` or `qa-background` gives a small change a QA agent ([reviewed-changes.md](reviewed-changes.md)).
- **No agent makes tens of thousands of folders or files**: what a check makes is as few as its case needs, a few thousand at most, in the session's scratch folder (outside the home folder), and deleted when the checks end.
  A case about a large folder uses one already there (the fixtures in `~/Library/Caches/browsey-dev`, the owner's generated large folders in `~/zz-test-templates`: `1000-files`, `2500-files`, `5000-files`, `10000-files`, `_kitchen-sink`), or measures at two smaller sizes and says how the time grows.
  `~/z-tmp` holds the owner's hand-made cases (a playground, tagged folders, conflict tests).
  Only scenarios, reports and pictures stay in `build/checks/<name>/`.
  The brief of every agent that runs checks says so.

## Landing

Work is done and committed in a worktree of its own (`.claude/worktrees/<name>`, on the branch `claude/<name>`), never in the main checkout.
Nothing is committed to `main` until the owner says so;
`/change` is the owner's say-so unless given `no-land`.
Unless `no-land` was given, the change lands once all of these hold:

- nothing waits on the owner;
- the reviews have nothing left to fix;
- the branch is rebased on the latest `main`, and a full `scripts/ci.sh` passes on it;
  one that passed already counts when `main` hasn't moved since and only Markdown files have changed (no test reads the repository's Markdown), so it isn't run again for a fix to the docs;
- the GUI suites the owner said to run have passed.

Before it lands, the branch's commits are squashed into one for the change, and one for each fix found on the way that stands on its own (older than the change, or one that changes behavior apart from it), as [decisions.md](../decisions.md) has it; a whole phase of a plan is one commit, however many steps it took.
This holds for any work that lands, `/change` or not, an agent's too: checkpoints made while working never reach `main`.
Each review round's fixes go into the commit they fix, never a commit of their own;
the plan, moved to [records/](../records/), keeps each round's findings.
When a landing has more than one commit, each one before the last that changes Swift code is built on its own (`swift build --build-tests`), as the squash made trees no one built;
the last is the tree the full run tested.
`scripts/land.sh` does all of it: `--one <message-file>` squashes the branch into one commit (`--group <message-file> <commit>…` for one commit a group), checks the new tip's tree is the old one, builds each earlier commit on its own, and with `--land` moves `main`; the branch stays as it was if anything fails.
`main` then moves to the branch by fast-forward or rebase, never by a merge commit, with no pull requests.
Nothing is pushed unless the owner asks: landing on `main` is local, and pushing to GitHub is a step of its own.
A test that fails on `main` as well isn't fixed in the change;
the report says so.
When something waits on the owner, or `no-land` was given, the work stays on its branch and the report says why.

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
