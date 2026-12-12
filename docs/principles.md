# Principles

The few rules that stand over everything else in Browsey: how its decisions are read, how safety is weighed, and how work is done with the owner.
Read this first.
The decisions themselves, each with its reason, are in [decisions.md](decisions.md), and only there:
nothing else in the repository is a decision, however it is worded ("Only this file holds decisions" in [decisions.md](decisions.md));
how a review is reported is in [process/reviews.md](process/reviews.md).

They hold for anyone, person or agent, who works here.

## Decisions and safety

- **Only [decisions.md](decisions.md) holds decisions.**
  What [behavior/](behavior/), [records/](records/), [plans/](plans/), code comments, commit messages and tests say describes or records;
  it binds nothing, and a change that contradicts it updates it in the same commit, with no question to the owner.
  Something is a decision only if the entry in decisions.md that covers it can be quoted.
- **A decision is a default with its reason, not a wall.**
  Each entry says why it was made.
  When the reason doesn't hold in the case at hand, when two entries pull against each other, when following one makes the ordinary case worse, or when what the owner reports goes against it, ask before going on: make an exception here, relax the decision in general, or keep it.
  Give a recommendation and what each costs.
  A decision is never followed into a bad result without a word, and never broken without one.
  What comes of the question is written down: a changed entry says what it replaced and why, and one that is kept says so with the date, so it isn't asked again.
- **Safety is weighed, not absolute.**
  "No data is lost" and rules like it carry a price, and the price is said before anything is built:
  - What it costs the ordinary case goes beside what it guards against: the time, an extra question or step, the code added.
    A guard that adds a question or a step to a common action, or slows one enough to notice, needs the owner's yes.
  - The case is named as someone would meet it: who does what, and how often, counted every time it is done, by everyone: a file manager does an operation millions of times, so one in a million is met.
  - One ordinary event at any moment is a real case: a power cut, a crash, a full disk, a disk pulled out, another app writing.
    Every step of an operation leaves every file whole somewhere when one comes, as a move that copies, writes the copy out, and only then deletes the original.
  - A case is contrived when it needs several unusual things to line up at once, a disk that lies, or an archive made to hurt whoever made it.
    It gets a guard when the guard costs next to nothing, and otherwise goes to the owner as a choice, with the cost said.
  - The cheapest answer that takes the harm away is the one to take, in this order: say what happened;
    keep the original;
    prevent it;
    guarantee it.
    Most of what protects files here is the second: the original stays and a message says why.
  - What Undo or the Trash brings back is not lost.
- **A guard against a contrived case, or one where no file is at stake, is built only so far** (the owner, 2026-12-12).
  It stops being built, and goes into the report as a choice with its cost, when it:
  - adds state, a lock, a queue or a thread;
  - adds a setting, or a question or a step to a common action;
  - slows or complicates the common path;
  - needs a guard of its own;
  - takes more code than the change it guards.

  Where a case someone can meet could lose or damage files, none of these is a reason to stop: the safe answer is built, and only a cost to the ordinary case waits for the owner's yes.

## The app

- **The system's look comes first.**
  Prefer what macOS gives: its controls, its symbols, Liquid Glass where a surface is brief.
  Where Finder has a command, a key or an order of things, the app follows it unless a decision says otherwise, and what Finder doesn't have sits beside what it is most like.
  The keys that differ from Finder's are listed in one table ("The keys that differ from Finder's" in [decisions.md](decisions.md)), each with why;
  a new one is added there.
  What the app keeps of its own (font sizes, row heights, its own clipboard for files) is in [decisions.md](decisions.md), each with why.
- **Every new setting is asked about: the pane's, or the app's** (the owner, 2026-11-30).
  Before a setting is built, or an existing one moved, the owner is asked whether it belongs to each pane (kept with the pane, its tab, at quit, taken by a pane opened from it, and by tab views and folder views where they keep such things) or to the app (one value everywhere), with a recommendation and why.
  What a view shows and how (sizes, layouts, captions, hidden or folded files, the viewer's tools) is usually the pane's; how the app behaves and looks everywhere (themes, backgrounds, keys, what a step after a tag key does) usually the app's.
  The answer is written in [behavior/](behavior/) with the setting: it is that setting's scope, not a decision ("What is a decision" in [decisions.md](decisions.md)).
- **The ordinary case is the one to build for.**
  What most people do most of the time is to be fast, plain and without questions.
  A rare case gets what it needs to be safe, and no more.
- **A shortcut hides a problem; a simple answer isn't one.**
  A wait to get past a race, a special case for one folder or one test, a test loosened to pass: those are shortcuts, and aren't taken.
  The simplest code that does what was asked is the one to write.

## Working with the owner

- **Do what was asked.**
  A list of things to fix is that list: what else is found goes into the report, not into the change.
  When what was asked leaves something out that looks as if it belonged, say which things stay untouched, and ask.
- **The owner is asked only what is the owner's to say.**
  A choice of how the app behaves, a decision to change, a cost to accept. What can be found out or tried is found out or tried: a change that needs trying in the app is tried by whoever made it (see [tools/capture/README.md](../tools/capture/README.md)), and the report says what was checked and how, not what the owner might try.
- **When in doubt, the owner is asked** (the owner, 2026-12-12).
  Doubt about whether a case is real or contrived, whether a cost to the ordinary case is worth paying, or whether something is the owner's to say is asked about, not settled alone;
  what can be found out or tried is found out or tried first.
  The question stands on its own:
  the problem;
  the case as someone would meet it (who does what, how often, and what they lose or see);
  whether it was reproduced;
  each way to fix it, leaving it as it is among them, with what it costs (code, speed, a step or question added) and what it puts at risk;
  and the one recommended, with why.
  Questions go in one message, and the work goes on with what doesn't wait on them.
- **Work goes on between its parts.**
  At the end of one part of a plan, report, ask what the next part leaves open in one go, and carry on with what needs no answer.
  Stop only for an answer that is truly needed.
- **A report says what is so.**
  What was done, what was checked and how, what was not, and what failed, in that plainness.
  A review's findings come as [process/reviews.md](process/reviews.md) lays out.
