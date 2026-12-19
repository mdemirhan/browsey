# How the code is kept

The rules for writing, testing and committing code and for writing the docs, each with why.
They are about the work, not the app: what the app does is decided only in [decisions.md](../decisions.md).
How a change goes from `/change` to landing is in [changes.md](changes.md), and a release in [releases.md](releases.md).

## Commits

- **Work is done in a worktree of its own and lands only as [changes.md](changes.md) ("Landing") says.**
  Nothing is committed to `main` or pushed until the owner says so.
- **A commit message is a short subject, then the rest in the body.**
  The subject says what is now true of the app in about 72 characters at most;
  after a blank line the body gives the detail in plain sentences.
  No `Co-Authored-By` trailer.
  A subject of one long sentence makes `git log --oneline` unreadable.
- **The commits are as many as the changes.**
  A fix or a feature is one commit, so each can be taken back or found by bisecting.
  Rewording of comments or docs goes in one commit for a module or an area, and bookkeeping (an item of a plan ticked off) goes into the commit that did the work.
  Hundreds of small commits are too many to read.

## Writing code

- **Each thing is decided and done in one place.**
  A change that adds to or alters logic decided in several places (two methods deciding the same thing, paths that must agree), or that would write work already done elsewhere (a helper, a check, a format), looks for the other copies first: those of what it changes, not a survey of the code.
  A helper about to be written is looked for before it is written, and used where it exists.
  Copies that agree are brought into one in the same change when that is small (the deciding code or the shared work, not the callers around it, with tests on each path), and the report says so.
  Work done twice moves into one function at its second copy, never ahead of a second user, in the lowest module both callers can reach: `BrowseyFoundation` for plain logic, `BrowseyFileSystem` for reading the disk, `BrowseyOperations` for writes, `BrowseyAppKit` for windows and views.
  The owner is asked first where the copies disagree and making them one picks a behavior, and the change takes a critical change's checks where the code is critical ([changes.md](changes.md)).
  Where bringing them together would be larger than the change, reach into another area or need a plan, the change keeps the copies agreeing as they are, and the report proposes the refactor with its size and risk;
  one the owner leaves goes into [tech-debt.md](../state/tech-debt.md).
  Copies that differ on purpose stay apart, with a comment saying why.
  Duplication seen outside what the change touches goes into the report, not the change.
  Copies drift: three copies of the code that decides whether a view folds sidecars came to disagree within one change.
- **Before changing what a piece of code does, find what depends on it, and test where the result lands.**
  Its readers and callers are found by `rg` before the change is written, with its sibling paths (file and folder, sync and async, new and existing) and each `await` where the same thing must hold, and a review's brief names them;
  a test checks the result where it ends up (the file written, the store, what is on screen), not a value on the way there.
- **A helper or the system is read before it is relied on.**
  What a helper, macOS, AppKit or POSIX does in a subtle case (how a path is made canonical, how an appearance is looked up, which error comes back) is not assumed: read the helper's whole implementation, and try what the system does with a quick probe where it matters.
- **Comments follow "A comment says what the code can't"** ([principles.md](../principles.md)).
  A change review flags a new comment that breaks it.
  A comment cleanup never removes:
  - threading, order and lifetime;
  - safety: links, descriptors, the Trash;
  - disk facts: HFS+, FAT, exFAT, NFC and NFD;
  - a "never" or "must" rule;
  - a bug a line guards against;
  - an alternative rejected, and why;
  - a pointer to a CI lint.
- **Comments describe this app on its own terms**: no record IDs (`B-…`, `F-…`, `T-…`), "Port of …" headers, Electron file or function names, or comparisons with "the original".

## Testing

- **Hand checks are made by whoever does the work**, in the built app driven by a scratch scenario, in the background unless the run needs the front ([tools/capture/README.md](../../tools/capture/README.md)).
  The owner checks by hand only when asked.
- **Goldens are expected results kept by hand**: [Tests/Golden/README.md](../../Tests/Golden/README.md).
- **One test run at a time on a Mac, by a lock every checkout shares.**
  Several at once stall each other, and fail on waits that run out.
  `scripts/ci.sh`, the release's tests of real windows and `scripts/with-test-lock.sh` take one lock, a file in the repository's git folder, which every worktree shares, and a run that waits says whose run it waits for.
  `scripts/ci.sh` holds it for its tests only: its build and lints don't wait, and give way to another run's tests instead (lower priority, its disk work throttled).
  A `swift test` of your own goes behind the same lock, `scripts/with-test-lock.sh swift test --filter …`, never bare, and never behind a lock of your own in a scratch folder, which keeps out no one else's run.
  A plain `swift build` needs no lock.
  `--no-lock` runs at once beside the others, only for a run that holds the lock and can't be stopped, or the owner asking for it;
  the lock ends with the process that holds it, so a run that crashed never leaves it held.
  Agents side by side keep their runs scoped and leave the one full run for the end, and the brief of any agent that may run tests says so.
  With nothing else running, a full run's test step takes 2 to 2.5 minutes (measured 2026-12-08); one much longer means something is wrong ([debugging.md](debugging.md)).
- **Before a `scripts/ci.sh` run, scoped or full, `scripts/lint.sh` and `swift build --build-tests`**, not after every change.
  `scripts/lint.sh` is the format lint of the Swift files changed since `main`, committed or not, in seconds (`--fix` formats them first, `--base HEAD` only what isn't committed), and a warning fails a run too.
  A full `scripts/ci.sh` is never the way to find a format slip.
- **`scripts/ci.sh --affected` while working, and a full `scripts/ci.sh` before a branch lands.**
  `--affected` runs the suites the files of the last commit and the uncommitted changes can reach (how they are chosen is in `scripts/lib/affected-tests.sh`), not the whole branch's, as on a long branch every module differs from `main`.
  What it misses is found by the full run before the branch lands, not by the people who use the app.
- **What every `scripts/ci.sh` run checks**: the app and the tests built with zero warnings, the tests, and the format lint, with logs in `build/logs/`.
  It also fails on a path in `Sources/` not held as the disk spells it ([paths.md](paths.md), "The guards"): a path read back from a file URL (`url-paths`), a file URL made from text or respelled (`url-constructors`, which allows none), a path held as a `String` (`path-strings`), paths kept by `String` (`path-keys`), FileManager making an item by its path (`path-creators`) and two paths compared by their text (`path-compares`), each in `scripts/lib/path-conventions.sh` with its allow-list beside it;
  on a new fixed sleep directly before an `#expect` in `Tests/` (`test-sleeps`: `scripts/lib/test-sleeps.sh`, per-file caps in `scripts/lib/test-sleeps-allowed.txt`);
  on a read of the key window anywhere but `KeyboardFocus`, as an open menu's own window is the key one while it is open (`key-window`: `scripts/lib/key-window-reads.sh`, the reads allowed, each with its reason, in `scripts/lib/key-window-reads-allowed.txt`);
  and on the app's old name anywhere but its history (`old-name`: `scripts/lib/old-name.sh`, the lines allowed in `scripts/lib/old-name-allowed.txt`).
  `--full` also builds from clean and builds the release app, as a release does.
  Its test processes play no alert sounds (`tools/silent-alerts`); `BROWSEY_ALERTS_LOG=<file>` lists each one with where it came from.
- **What runs only when asked**, each in a release:
  - the tests of real windows (every suite whose name ends in `GUITests`), one at a time as they share the screen: `BROWSEY_GUI_TESTS=1 scripts/with-test-lock.sh swift test --no-parallel --filter GUITests`;
  - the tests that write large files to disk images: `BROWSEY_LARGE_FILE_TESTS=1`;
  - the release-only tests (the test helpers' own tests, the 150,000-file paste, the file-limit walk, a second launch, the accent parity runs on disk images and in most kinds of accented folder, what the system calls an accented name): `BROWSEY_RELEASE_TESTS=1`;
  - the fuzz tests at more cases, from a seed of the day: `UNDO_FUZZ_CASES`/`UNDO_FUZZ_SEED` and `BATCH_RENAME_FUZZ_CASES`/`BATCH_RENAME_FUZZ_SEED` run a seed again.
- **A test run that matched no test fails**: `scripts/ci.sh --scope` and the release's tests of real windows (`scripts/lib/test-runs.sh`).
  A release refuses to run with `BROWSEY_NO_DISK_IMAGES` set.
- **The accent tests run in full only in a release**, as all of them took the test step from 64 to 100 seconds.
  Any other run compares a few kinds, all on APFS (`AccentKind.checked`).
  What the system says changes with macOS, not with the app.
- **The stop and crash recordings run through the write engine**, not only against themselves.
  A recording that ever can't is deleted with the tests that only describe it.
  The shape tests of the recordings stay, each saying what it guards.
- **Code that reads the live input state goes through a seam a test can replace** (`InfoController.optionHeld`, `PreviewsViewController.mouseButtonHeld`), as the keys and the mouse of whoever is at the Mac reach a test otherwise.
  Tests make their events from a source of their own (`systemKeyEvent`, `systemWheelEvent`).
- **Work that can block goes through `BlockingWork.run`**, never on Swift's shared threads, where it stalls a whole bundle.
- **Speed guards of code with no views belong in `BrowseyFoundationTests`**, off the app bundle's busy main actor.
- **Tests write a resource fork with `setxattr`** (`NativeTestFiles.write`), never through `file/..namedfork/rsrc`, whose write reaches the file only at its last close.

## Speed

- **Speed is measured on demand, in the worst cases**, never by a release or CI.
  - The frame times of scrolling by `scripts/frame-times.sh`, which is to include the smallest sizes (32 pt icons, 160 pt columns) in a window as large as the screen: a screen of the smallest items is where scrolling stutters.
  - The main thread's stalls while large folders are opened, gone back into and filtered by `scripts/stalls.sh`, which scrolling's frame times never see.
  - Each script's header says what it runs and what it compares with; nothing passes or fails on either, as a Mac's numbers move with its load.
  - Anything else wanting speed is guarded by a test that bounds CPU time (`CPUTime.measureThread`).

  No benchmark in CI, no budgets, no `--bench` modes: a gate on frame times measured how busy the Mac was, not the code.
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

## Tools

- **Tools nobody runs are deleted.**
  `--snapshot` stays: it draws a window into a PNG without screen-recording permission.

## The docs

- **Each sentence of a document is a line of its own.**
  In the Markdown in `docs/`, a paragraph or a list item puts each sentence on a line, and each clause after a semicolon outside parentheses;
  a list item's later lines are indented to its text.
  A line break inside a paragraph renders as a space, so the page reads the same, and a change to a sentence is a change to one line in git.
  Headings, tables and code keep their lines, as a table's row has to be one.
  Text is not wrapped at a fixed width, as a change to one word would move the line breaks of the rest of the paragraph.
- **A rule has one home.**
  Every other mention is a link of a few words.
  A rule every agent needs before its first command is one line in `CLAUDE.md`, linking to its home.
  Text read only for some tasks is a file of its own, as a read loads a whole file.
- **How the process docs change:**
  - a new rule is added after a second incident of its kind, or when the owner asks;
  - a story goes to [records/](../records/), and the rule's doc gets at most a clause;
  - reviewer models, efforts and flags are described only in the review scripts' usage;
  - process edits are gathered into one commit.
- **The README shares the guide's home page**: [site/README.md](../../site/README.md), "The README".
