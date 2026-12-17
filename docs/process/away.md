# While the owner is away

`/away`, or `away` with `/change`, says the owner is away until their next message.
The work goes on as [changes.md](changes.md) says, with these differences.

- **First, before anything else, the Mac is kept awake**: the desktop app's keep-awake for the session, so any approval it needs comes while the owner is still there.
- **Nothing waits for the owner, and the work doesn't stop between its parts**;
  a background run is waited on, not left.
- **What the checkpoint or a doubt would have asked is decided instead**, by decisions.md, principles.md and what the owner has said in the conversation.
  Where files are at stake, the safe answer is taken: a guard can be taken out later, and a lost file can't be brought back.
  Otherwise, the choice is what is easiest to change later: closest to Finder and the system, the smaller change, no new setting.
- **Each decision is written in the plan as it is made** (in the report, for a small change): the question as it would have been put, the answer taken and why, and the commit to revert for another.
- **The GUI suites the change reaches are run**, as the screen is free.
- **`qa-ask` is `qa-noask`**: the runs that need the front take it without asking.
  `qa-background` stays as it is, as the owner chose it.
- **Where GUI suites or window shots will run, the display is kept on and the screen unlocked too**, as a locked screen fails them ([debugging.md](debugging.md)): `scripts/keep-screen-on.sh --while $PPID`, started in the background from the agent's shell, renews a minute at a time while the agent's CLI runs, for 12 hours at most, and is stopped once the work is done.
  Before each such run, whether the screen is locked is checked (`ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked`);
  a locked screen can't be unlocked by the agent, so the run waits for the owner, and the report says so.
- **Still the owner's:** an entry of decisions.md (none is added, changed or gone against; where one stands in the way, the report says so), anything pushed, published or sent, and deleting anything this session didn't make.
- **A part that would grow past twice its size, or would need a new entry in decisions.md, is set aside**, and the rest is finished.
- **It lands as changes.md's "Landing" says**, with nothing set aside counting as nothing waiting on the owner.
  The report opens with the decisions made for the owner.
