# How the code is kept

How work lands, how it is tested and released, and how the docs are written, each rule with why.
`CLAUDE.md` gives these as rules to follow;
this file keeps why.
They are about the work, not the app: what the app does is decided only in [decisions.md](../decisions.md).

## Landing

- **Nothing is committed to `main` until the owner says so.**
  Work is done and committed in a worktree of its own (`.claude/worktrees/<name>`, on the branch `claude/<name>`), never in the main checkout, and stays on its branch until the owner says to land it.
  It then lands by fast-forward or rebase, never by a merge commit, and there are no pull requests.
  Replaced on 2026-11-15 landing on local `main` as soon as work was done: the owner wants to look at it first.
  `/change` is the owner's say-so unless given `no-land`: the work lands once "Landing" in [changes.md](changes.md) holds (the owner, 2026-12-12).
- **Nothing is pushed unless the owner asks.**
  Landing on `main` is local;
  pushing to GitHub is a step of its own.
- **A commit message is a short subject, then the rest in the body.**
  The subject says what is now true of the app in about 72 characters at most;
  after a blank line the body gives the detail in plain sentences.
  No `Co-Authored-By` trailer.
  Replaced on 2026-11-20 one plain sentence, which grew to a median of 124 characters, so `git log --oneline` could not be read.
- **The commits are as many as the changes.**
  A fix or a feature is one commit, so each can be taken back or found by bisecting.
  Rewording of comments or docs goes in one commit for a module or an area, and bookkeeping (an item of a plan ticked off) goes into the commit that did the work.
  A plan once landed in 401 commits, some 115 of them comments alone: too many to read.

## Writing code

- **Each thing is decided and done in one place** (the owner, 2026-12-14).
  A change that adds to or alters logic decided in several places (two methods deciding the same thing, paths that must agree), or that would write work already done elsewhere (a helper, a check, a format), looks for the other copies first: those of what it changes, not a survey of the code.
  A helper about to be written is looked for before it is written, and used where it exists.
  Copies that agree are brought into one in the same change when that is small (the deciding code or the shared work, not the callers around it, with tests on each path), and the report says so.
  Work done twice moves into one function at its second copy, never ahead of a second user, in the lowest module both callers can reach: `BrowseyFoundation` for plain logic, `BrowseyFileSystem` for reading the disk, `BrowseyOperations` for writes, `BrowseyAppKit` for windows and views.
  The owner is asked first where the copies disagree and making them one picks a behavior, and the change takes a critical change's checks where the code is critical ([changes.md](changes.md)).
  Where bringing them together would be larger than the change, reach into another area or need a plan, the change keeps the copies agreeing as they are, and the report proposes the refactor with its size and risk;
  one the owner leaves goes into [tech-debt.md](../state/tech-debt.md).
  Copies that differ on purpose stay apart, with a comment saying why.
  Duplication seen outside what the change touches goes into the report, not the change.
  Why: a sidecar change once added its rule to three copies of the code that decides whether a view folds sidecars, and within the same change they came to disagree (View ▸ Sidecar Files folded a selected sidecar where Folder View Options kept it); a fix that reaches one copy of a helper and not the other drifts the same way.
- **Before changing what a piece of code does, find what depends on it, and test where the result lands** (the owner, 2026-12-14).
  Its readers and callers are found by `rg` before the change is written, and a review's brief names them;
  a test checks the result where it ends up (the file written, the store, what is on screen), not a value on the way there.
  Why: a fix that kept a tab marked as waiting longer, to keep its title, didn't look at what else read that mark (saving, Save Window View…, a quit), and a test that checked the tab in memory passed while the store held something else.

## Testing

- **Hand checks are made by whoever does the work**, as principles.md says, in the built app driven by a scratch scenario ([tools/capture/README.md](../../tools/capture/README.md)).
  The owner checks by hand only when asked, and doesn't ask for before and after pictures of a control change.
- **A hand check runs in the background unless it needs the front** (the owner, 2026-12-14), so the keyboard stays with whoever is at the Mac.
  Its clicks and keys are made inside the app, and its `snapshot` has the app draw the window itself, so neither needs the front.
  It is launched with `open -g`, or as the app's binary, as plain `open` brings the app forward as it starts; the app itself is never opened to look at something.
  A scenario takes the front only with `"front": true`, which it needs for a picture taken from the screen (`windowShot`, `marqueeShot`, a menu's shot), for the active look, or for what the app does as it becomes or stops being the active app.
  Whether the owner is asked first is `/change`'s QA option ([changes.md](changes.md), "Checking").
  On 2026-12-07 a hand check took the front while the owner was typing: the keys went into the app and the scenario's steps failed.
- **Goldens are expected results kept by hand.**
  A golden's expected outputs are edited by hand, never regenerated from the code's own output, as a regenerated golden tests nothing.
  Whoever makes a change updates the goldens it moves, without asking the owner (2026-11-20): each new value is checked against what the change should do, and one that doesn't follow from it is a bug to look into.
  A golden is deleted only with the owner's yes.
  The tests of the golden helpers and the goldens' shapes run in every run, not only in a release's (the owner, 2026-12-07): they take milliseconds, and a slip in a helper would make every golden test pass for the wrong reason.
  Six of them (shortcuts, command availability, preferences, the toolbar, right-click menus, Help) are written as bases and each case's changes to its base (`Tests/BrowseyTestSupport/GoldenChanges.swift`), so what every case shares changes in one place;
  they are edited by hand in the bases and in the cases that differ.
  One exception: a new input field whose value follows from a case's other inputs may be added to every case by script, as `listShowsItems` was.
  A golden file holds its bases and cases only, with no metadata fields, and keeps a value on one line where it fits in 120 columns, the width the code keeps to, else one entry a line.
  At most ten of a golden's cases are generated ones, named "random …" (the owner, 2026-11-23): their outputs can't be worked out by hand, so where a sweep of generated inputs is worth keeping it is a seeded test of the rules the outputs must follow (`SeededGenerator` in `Tests/BrowseyTestSupport`), as for a folder's listing, shortcuts, saved preferences and nested paths.
  Replaced up to 600 generated cases a golden, half of the goldens' 29 MB, which a change that moved them had in practice to take from the code's own output.
- **`scripts/ci.sh --affected` compares with the previous commit, not with `main`**: the last commit's files, uncommitted changes and new files.
  On a long branch every module differs from `main`, so it ran everything every time.
  With no commit before HEAD, or nothing changed, everything runs.
  The format lint follows the same files.
- **`scripts/ci.sh --affected` runs the test suites a change can reach, and a full run comes before a branch lands** (the owner, 2026-12-06).
  A suite runs when its test file changed, is in the same area as a source file changed (`Sources/BrowseyAppKit/Sidebar`, `Tests/BrowseyAppKitTests/Sidebar`) in that module's bundle or one above it, is named after it, or names a type a changed file declares, leaving out the types more than a quarter of a bundle's test files name (`scripts/lib/affected-tests.sh`).
  By test bundle, it ran everything for almost every change, a little over two minutes, as nearly every change reaches the app's bundle and its windowless suites; by area alone, it missed three in ten of the windowless suites the last 150 commits changed beside their code. With the types named, the 27 commits before this one would have run half of the windowless suites' time for a typical one, every one of them for seven (the test support, `Package.swift`), and missed two of the 268 suites they changed beside their code.
  A file that isn't code (a page of the guide, `tools/capture/elements.json`) runs the test files that name it, its name or its folder, and everything only if none does.
  What it misses is found by the full run before the branch lands, not by the people who use the app.
- **A test run that matched no test fails**: `scripts/ci.sh --scope` and the release's tests of real windows (`scripts/lib/test-runs.sh`).
  A release refuses to run with `BROWSEY_NO_DISK_IMAGES` set.
- **The accent tests run in full only in a release** (2026-11-22).
  Each run of the accent parity scenario goes through the app for five to seven seconds, and all of them, with the measure of what the system calls an accented name, took the test step of `scripts/ci.sh` from 64 to 100 seconds.
  Any other run compares the plain folder with "café" stored each way and "한글" stored decomposed at the top and "café" decomposed inside a folder of its name, all on APFS (`AccentKind.checked`);
  the disk images, the other kinds and the system's spellings wait for `BROWSEY_RELEASE_TESTS=1`.
  What the system says changes with macOS, not with the app.
- **One test run at a time on a Mac, by a lock every checkout shares** (2026-11-22).
  `scripts/ci.sh`, the release's tests of real windows and `scripts/with-test-lock.sh` take one lock, a file in the repository's git folder, which every worktree shares, and a run that waits says whose run it waits for.
  Before, each session put its runs behind a lock in its own scratch folder, which kept out only its own: two sessions' full runs overlapped, every test process stalled at once, and the run failed on waits that ran out.
  `scripts/ci.sh` holds it for its tests only (2026-12-06): its build, from cold more than a minute in a new worktree, and the clean build and release app of `--full` kept every other run waiting.
  The build gives way to another run's tests instead (lower priority, its disk work throttled), and the summary says how long the tests waited for the lock.
- **The stop and crash recordings run through the write engine**, not only against themselves.
  A recording that ever can't is deleted with the tests that only describe it.
  The shape tests of the recordings stay, each saying what it guards.
- **Speed is measured on demand, in the worst cases** (the owner, 2026-11-25; widened 2026-11-27), not by a release or CI.
  `scripts/frame-times.sh` runs `FrameTimeGUITests` (the List, the Icons view and the Compact List, each at its default size and at its largest, and grouped by Kind at its default size, on the fixture folder `large/files-3000`, each number the median of three scrolls) and shows the numbers against an earlier run's file or the last release measured on the same Mac model in `docs/frame-timings.json`, which keeps the releases from 0.20.1 to 1.7.0.
  It is to measure the smallest sizes too (32 pt icons, 160 pt columns), in a window as large as the screen: a screen of the smallest items is where scrolling stutters, and the largest sizes put few items on screen.
  `scripts/stalls.sh`, on demand as well, times the main thread's blocks of 8 ms or more while large folders are launched into, opened, gone back into and filtered in each view at its smallest size in a maximized window, which scrolling's frame times never see: they were the worst stalls found (200 to 800 ms, `docs/plans/performance.md`).
  It also times the frames of a flick, 20,000 points in 0.5 s, as fast as a trackpad's flick is at its start (the owner, 2026-11-28, after flicks through large folders stuttered where the measured scroll didn't).
  Its runs never take the front, so the keyboard stays with the app in use, and go behind the test lock.
  The frame times compare with an earlier run's file or the last release measured on the same Mac model, the stalls with a run made just before on the same Mac; nothing passes or fails on either.
  Anything else wanting speed is guarded by tests that bound CPU time (`CPUTime.measureThread`): no benchmark in CI, no budgets, no `--bench` modes.
  The fixture tree `large` holds the two folders the folder-size golden measures and the folder the frame times scroll.
  Replaced the frame times gating every release against the last one on the same Mac model: 1.8.0 was stopped for scrolling 40 to 70% slower, and 1.7.0 measured just as slow on the same Mac that day, and a few hours later the same commit was 18 to 42% faster, so the gate measured how busy the Mac was, not the code.
  Widened on 2026-11-27 from the default and largest sizes, and from scrolling alone: those missed both the packed screens that stutter and the stalls of opening and filtering a folder.

## Releases

- **`scripts/release.sh` runs the tests that drive real windows.**
  A release is run at the keyboard, and these are the only tests of real windows.
- **A release goes one minor version up** unless the owner asks for a patch or a major one in words, even when all it holds is fixes.
- **Release notes are written for the people who use the app** (2026-11-17).
  One point for each thing someone would notice, named as they would see it, with what it does for them in a sentence or two: "See what's running", "Folder sizes you can count on".
  Small changes of one kind go into one point, and the rest are left out.
  How it works stays out: not the order things run in, counts or limits, nor a name the app uses in its code.
  Headings by area only where there are enough points to need them.
  Never a list of the commits or of known issues.
  Replaced notes area by area, which ran to twenty points of how sizes wait and rows stay put: unreadable.
  - **Plain sentences, as you would tell someone who uses the app**: what they can now do, or what used to go wrong and no longer does.
    No strings of keys joined by slashes and semicolons.
  - **Short sentences in everyday words, read in one go** (the owner, 2026-12-14, after "a Date menu that fits each folder" and "puts the paste dialog in plain words" had to be explained).
    One idea a sentence, and no phrase the reader has to stop and work out.
    The guide's rules in `site/README.md` ("Writing") hold for the notes too.
    - The opening is two or three short sentences naming the main changes, never one sentence that lists them all.
    - A heading says plainly what people can now do or what is fixed: "Filter by year, month or day", "Sorting keeps your selection".
      Not a phrase of our own: "A Date filter that fits the folder", "HDR photos, your way", "holds up nothing else".
    - Something new comes with an example of what people see: "A folder of photos from 2022 to 2024 shows those three years".
    - Everyday words: cursor, not caret; "isn't responding", not "stops answering"; "the bottom of the dialog", not "the footer".
    - What changed is said with "now", "no longer" and "before": "Before, they showed the date the file was created."
    - No semicolons, no dash joining two thoughts, and no clause turned around ("Turned off, the next photo is made…").
    - Each sentence is read once as someone new to the app would: one that needs a second reading is split or reworded.
  - **A command is named where people find it** (Edit ▸ Add to Copied Items).
    A key goes beside it only where people will press it often, one a point at most.
  - **The use, not the mechanics**: an example of what it is for ("your photos always as large icons"), not its buttons and steps.
  - **Something new is something people can do, not the new way of things**: "any folder can now remember a view of its own;
    your usual view stays the default", not "views are kept per folder".
  - **Fixes get the care the new features get**, under a heading of their own when there are many: what went wrong for people, where they would have met it (a USB stick, a zip from Windows), and that it no longer happens.
    Only faults of what an earlier release had.
  - **A change people will trip over** (a key given to another command) is said in the point it belongs to, with where the old thing is now.
- **Each release's notes are a file on main** (2026-12-05): `docs/releases/X.Y.Z.md`, the one text both the GitHub release and the guide's What's New page are made from.
  `scripts/release.sh notes X.Y.Z` puts the file as GitHub's main has it on the release, and `publish` refuses a draft whose text isn't that file, so the two can't differ.
  A correction is made to the file, never on GitHub's page, then put on again and the guide published again.
  The tag's message is "Browsey X.Y.Z" alone.
  The notes aren't needed to start a release: the run, which takes the longest, starts at once, and the notes are written and read over meanwhile (`docs/process/releases.md`).
  What's New lists only releases with a tag, so notes committed early don't show before their release.
  Replaced each release keeping its notes in its tag's message, written before the release started and given with `--notes <file>`, outside the checkout: the tag was the only copy the repository kept, it can't be corrected once pushed, and it made the notes hold up the hour of checks.
  The tags up to 2.3.1 keep their notes, and `docs/releases` was filled from what people saw: each GitHub release's text, which for 1.0.0 to 1.4.0 was rewritten after its tag, and the tag's for the releases before 1.0.0, whose GitHub releases were deleted.
  A tag pushed to GitHub is never rewritten.
- **What's New groups the releases by their first number, each under a short overview** (2026-12-05): `docs/releases/series/N.md`, a few lines on what that series brought, shown only there, so the many small releases read as three stories rather than thirty-six lists.
  Each release keeps its own notes, none merged into another.
  An earlier release's notes are reworded only when the owner asks (2026-12-14, the 3.x notes put in plain sentences): the facts stay, and the file goes on its release again and the guide is published again, as for a correction.
  A release that changes what its series' overview says updates it, and the first of a new series writes one: the site build fails without it.
- **A release is made by an agent as `docs/process/releases.md` says** (2026-12-05), started by `/release` or the owner's "release".
  The owner's ask is the go to push main and start the run; the agent asks at the start, in one message, the version, whether the owner reads the notes first (they do unless they say the agent approves them), whether the screenshots are taken again (and takes them if so), and whether to publish when ready.
  The help is brought up to date by the agent without asking: the features list, the guide's pages and the Quick Reference for each change the release makes, the Quick Reference before the run starts, since it is in the app the run builds.
- **A release tags the commit it checked**, the one already on GitHub as `main`, and pushes the tag alone.
  The commit needs no branch: the run goes on in a checkout of main's commit of its own, so main takes the notes meanwhile.
  A release that stops before the push takes the tag back.
  A release stays a draft until the owner says to publish it;
  one run by an agent is published only with the owner's explicit yes.
  Replaced on 2026-11-25 each release adding its frame times to `docs/frame-timings.json` in a commit of its own, which was the one tagged and pushed with `main`.

## Tools

- **Tools nobody runs are deleted.**
  `--snapshot` stays: it draws a window into a PNG without screen-recording permission.

## The docs

- **The README shares the guide's home page** (the owner, 2026-12-04: the guide's home page reads better than the README did, and a README that only pointed to the guide was a worry).
  `README.md` has the home page's "Start here" and "Coming from Finder?", the same words, pictures and order, with every link going to the guide on the web; GitHub shows a README without styles or scripts, so its cards are a table.
  Its top and bottom are its own, for people deciding whether to try the app (the owner, the same day: "Get to know Browsey" was not the README's start): an introduction of what Browsey is, "Why switch to Browsey", the FAQ, and a footer with the license, the issues, privacy and building from source.
  They say what the app does for people, not how it does it ("search that's instant and always finds what's there", not that it walks the disk).
  The shared sections change together, and `site/build.ts` fails when a guide or heading of them is missing from the README, or a README link goes to a page or section the guide doesn't have.
  Replaced the long product page of the README, whose tour of features is the guide's now.
  - **"Start here" has a card for every guide; "What Browsey can do" is gone** (the owner, 2026-12-07).
    Its tiles each pointed to a guide and said again what the guide's card says, and they had fallen behind the app; the guides' cards, with their pictures, are the one tour, and the README's "Why switch to Browsey" makes the case for trying it.
    Replaced "Start here" with the six everyday guides, numbered, and the capability tiles under it.

- **Each sentence of a document is a line of its own** (the owner, 2026-11-26).
  In the Markdown in `docs/`, a paragraph or a list item puts each sentence on a line, and each clause after a semicolon outside parentheses;
  a list item's later lines are indented to its text.
  A line break inside a paragraph renders as a space, so the page reads the same, and a change to a sentence is a change to one line in git.
  Headings, tables and code keep their lines, as a table's row has to be one.
  Replaced on 2026-11-26 a line for each paragraph or list item, where changing a word showed a whole entry as changed, some of them thousands of characters long.
  Dropped: wrapping at a fixed width, as a change to one word moves the line breaks of the rest of the paragraph.
