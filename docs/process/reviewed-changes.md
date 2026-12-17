# A large or critical change

What a change goes through beyond [changes.md](changes.md) when its size, its risk or its options call for a design, reviews or a QA agent.
Read it for such a change only.

## Design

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
  what is the owner's to say (how the app behaves, an entry of decisions.md the design goes against, a new setting and whether it belongs to the pane or the app, a cost to speed or a step added to a common action, work growing past twice the size expected), and any doubt, each put as [principles.md](../principles.md) says;
  and which `*GUITests` suites the change would run, for the owner to say when, or whether.
  Each comes with a recommendation.
  Work goes on with whatever doesn't wait on the answers.

## The QA agent

- **It gets the scenarios, the cases to try and the bar of [changes.md](changes.md), not the change's code**, and writes its own runs from them in the built app.
  What it finds is weighed like a review's findings.
- **Every QA run has a reason it can name**: a new case;
  the same case with one thing changed (light and dark, another view, two panes);
  a glitch run again to see whether it is real and how often;
  the same action repeated quickly to find a race;
  or a check again after a fix.
  A rerun because its own scenario was wrong is what this rules out.
- It plans its cases first, reads the scenario steps (`Sources/BrowseyAppKit/Automation/Scenario.swift`) before writing its runs, keeps each case to one run so a step that fails doesn't send it back to the start, and puts its runs where the tests are weakest: how it looks, focus, dark mode, limits.
- What the steps can't drive (holding a modifier key alone) it says at the start, rather than trying around it.
- It runs the build of the latest commit.
- Its brief says what changes.md's "Checking" says of test data and of the runs that take the front.
- A small change has no QA agent unless a QA option asks for one, and where the tests already cover its behavior one adds little.

## Reviews

- **Before the code reviews, one pass over the diff looks for what can be simpler** (`/simplify` in Claude Code).
- **Before a review, the change is ready for one**: it is committed, it builds, `scripts/ci.sh --affected` passes, and the subclasses, overrides and callers of a method whose behavior, signature or order of calls changed are found (`rg`) and named in the brief.
  A reviewer's time goes to what the tests can't show.
- **The full `scripts/ci.sh` runs while the reviews read, not before them**: it takes minutes, and a review 5 to 15, so it ends first, and a failure is fixed with the review's findings.
- **The code reviews and the QA agent run side by side**: where more than one review is asked (`scripts/codex-review.sh`, `scripts/gemini-review.sh`, an Opus or Fable agent), they read the code at once, and the QA agent works in the built app meanwhile.
  Each reviewer is told what reviews.md's "What a reviewer is told" says: the scripts, or the agent's prompt, give the rules for reporting, and the brief the plan, the parts at risk, the owner's decisions and the bar.
  Findings are checked and fixed in the checkout as they come, while the others still read: Gemini reads a copy of its own, and Opus and Fable worktrees of their own ([reviews.md](reviews.md)).
  Only while Codex reads is the checkout left unedited, as Codex reads the checkout itself; the work meanwhile is what doesn't edit it (the QA agent's runs, checking findings, the report).
- **Each finding is checked against the code before anything is fixed.**
  A real one gets a test that fails without its fix, written before the fix.
  One that can't be made concrete, or needs several unusual things at once, goes to the owner unfixed, with what its fix would add (state, a lock, a queue, a retry, another round), unless its guard costs next to nothing: principles.md's signs of a guard built too far are not passed for a reviewer's finding.
  One ordinary event at any step (a power cut, a disk pulled out, another app writing) is a real case, not a contrived one, however short the window.
- **Where more than one reviewed, each is given the others' findings to weigh**: `--resume` for a script's, a message to the same agent for Opus or Fable.
- **Blockers and findings to fix before a release are fixed, and so is anything a fix brought.**
  A further round comes when the last one led to fixing a blocker, or a finding a fix brought in;
  small fixes to findings that can wait call for none.
  It reviews the last round's fixes and what they reach (the callers of what changed, the state it changes, the paths that now behave differently), followed as far as the reviewer judges they lead, from `--base` at the commit before the fixes, told what earlier rounds left on purpose so it isn't raised again: a fix's faults sit where the changed code meets code that didn't change.
  What it notices beyond that it lists a line each under "Outside the fixes", for the report;
  nothing is fixed for those in the change unless one is a blocker.
  Once its blockers and findings to fix are fixed, a round whose other findings are all rare, contrived or can wait ends the reviews: the change is done, not unreviewed.
  Every round finds something, so only what it fixed decides whether there is another.
  Where a third such round still finds a blocker, the reviews stop and the owner is asked, as the change may need another design rather than another round.
- **After the fixes, the affected tests and the hand checks run again.**
