# Plan: keep the code and the process maintainable

**Status:** proposed, 2026-12-16; brought up to date with `main` on 2026-12-17. Of Phase 0, 0.1 and 0.2 are done; Phase 1 is replaced by [lighter-docs.md](lighter-docs.md); `main` has since done part of 2.1–2.3 (the Viewer's timers, the work-in-flight checks, 120 fewer fixed waits), and each item says what is left. The rest is not started and waits for the owner's go.
Sizes on `main` today: `ContentPaneController.swift` 4,948 lines, `ViewerController.swift` 3,851, `MainWindowController.swift` 3,179 (all its files 9,627), `BrowserPane.swift` 1,908.
Written for the owner to choose from, and for whoever carries out each step, person or agent.
Numbers are from commit `38f234de`; line numbers move, so read each part against the code before starting it.
This file binds nothing: where it and [decisions.md](../decisions.md) disagree, decisions.md wins and the item goes back to the owner.

**In one sentence:** split the three controllers every feature now passes through, finish the path type in the write engine, make the window tests independent of controller internals and of the wall clock, and cut the process docs to one home per rule, in an order where each phase makes the next one cheaper.

## Why

Measured over the six weeks of history (2026-10-31 to 2026-12-16):

- Files over 1,000 lines went from 3 to 29, and their share of `Sources/` from 4.6% to 20.8%.
  Commits that look like refactoring fell from about 12% of a week's commits to about 5%, while feature commits went from about 33% to 60–70%.
- **`ContentPaneController.swift`** went from 1,113 to 4,896 lines (≈223 functions, ≈177 stored properties, 41 `on…` callbacks), with no file split off.
  It had the most commits of any file in the last three weeks (141); `show` (≈904–1227) is 324 lines, 7 levels deep, and every recent feature added its own reset there.
- **`ViewerController.swift`** is 3,821 lines plus 542 in its extensions, and 2,753 more lines of Viewer code live in `MainWindowController+Viewer*.swift`.
  The `Viewer/` folder went from 0 to 27k lines in four weeks; 24% of all commits since 2026-11-25 touched it.
- **`MainWindowController`** is about 12,000 lines across 28 files; its extensions share state, so they are not seams.
  About 20 helper types hold the concrete class; `performCommand` is 347 lines, `wireContent` 288, `BrowserPane.attemptNavigation` 319 with 13 parameters.
- **The path type is half adopted.** `DiskPath` has 1,444 references, but 2,229 `String` path declarations remain.
  Operations, where exactness matters most, has 19 `DiskPath` references against 491 `String` path declarations (632 with fields named `from`, `to`, `folder` and the like) and about 243 hand-written exact comparisons.
  [one-path-type.md](../records/one-path-type.md) has been "not started" since 2026-11-21, and the loose `pathsMatchIgnoringEncoding` grew from 5 call sites to 9 in that time.
- **Tests are tied to controller internals and to the clock.**
  Tests make 4,373 references to 201 members of `ContentPaneController`, 2,452 to 141 members of the Viewer, and 11,371 `tab.` references to 245 members of `MainWindowController`.
  There are 184 real fixed waits of 100 ms or more.
- **The process is heavy and drifts.**
  An ordinary `/change` reads about 10,900 words before work starts (14,900 counting `code.md`, which CLAUDE.md points to seven times); the seven core docs together are 20,500.
  Rules are copied into two to six docs, and copies have drifted (eight contradictions or stale facts, listed in [lighter-docs.md](lighter-docs.md) D1).
  Since 2026-11-16, 13% of commits touched process docs, `decisions.md` or `scripts/`; 7.8% touched the process docs; 3.7% touched nothing else.
  34 of the 41 commits to CLAUDE.md also edited another process doc, which is what keeping copies costs.

None of this is visible to people using the app today.
It shows as cost: each feature now edits the same three files, needs several review rounds (five "what the Nth review found" rounds on previews alone), and rewrites tests that reached into what it moved.

## Corrections to the review of 2026-12-16

The first review said three things the fact-finding didn't bear out:

- "189 sleeps can be replaced with the dialogs' test clock."
  There are 184 real waits; a clock removes about 68.
  About 81 wait for work done off the main thread and then check that nothing more happened, so they need a "work finished" signal, not a clock; about 26 must stay real (FSEvents, AppKit, a process ending).
- "`tech-debt.md` still says about 30 such checks."
  `tech-debt.md:78–82` is current (157 on 2026-12-13, 22 already moved to `drainMainQueue`); the stale "about 30" was in the test-suite audit, deleted on 2026-12-16 (in git history at commit 38f234de, as `docs/plans/test-suite-audit.md`).
- "43 dated owner rulings sit outside decisions.md, against CLAUDE.md's own rule."
  decisions.md:22–23 already says a date or "the owner chose" outside the file records history, and decisions.md:34–36 makes the process docs instructions for the work.
  So they break no rule.
  What they do is make it hard to tell what binds, and principles.md:22 ("kept … with the date") keeps producing more.

## What the review of this plan changed

Gemini Neon (high) reviewed the plan against the code on 2026-12-16 and found no blockers.
Each finding below was checked against the code before the plan was changed, and each held:

- **4.3 cut across shared state.**
  The Viewer's "Changes on disk" serves every kind of file (a picture's sidecars, renames of pictures shown together), not only text.
  4.3 is now two steps: file tracking for every kind, then the text document.
- **3.7 would have stopped the Info panel updating.**
  `updateStatus()` is the only caller of `onDetailsChanged` (`ContentPaneController.swift:4570`).
  Now only the status text becomes pure.
- **2.6's map would have chosen no extra tests.**
  `affected-tests.sh` leaves out a type named by more than a quarter of a bundle's test files, and `MainWindowController` is named by 156 of 380.
  2.6 now names suites by the members that move.
- **The order had steps colliding in the same files.**
  2.2 edits the Viewer files that 4.1 renames and 4.2 cuts.
  2.5 and 2.7 edit the Operations tests that 6.C–6.E rewrite.
  2.1's clock could also be copied before the harness sets `servicesOverride`.
  The order is redrawn, and 2.1 says the clock is read when used.
- **Phase 1 would have lost rules.**
  It named the wrong lines of decisions.md (the six kinds are 44–51; the examples start at 53), and turned three rules into links that would have dropped them (code.md:14, code.md:117, principles.md:56).
  It also left out four rules found only in CLAUDE.md (comments on the app's own terms, which worktrees a delete covers, lint before CI, features.md and the guide).
- **Three critical steps were missing their guard:**
  - 6.B: `JournalJSON.value` writes `"null"` for a type it doesn't know, with no warning.
  - 5.4: the 27 write commands still pass through the switch while the toolbar is being customized, and native edits are forwarded there.
  - 3.0: `show`'s resets differ on purpose by path (`preserveFilterDates`, the fast path that reuses the order, `showError` under a search).

The smaller findings are folded into their steps:
- 5.2 keeps the gates apart;
- 5.3 gains a cheaper seam that needs no rewrite of `ExplorerTabGroup`;
- 4.6 keeps Follow's state where navigation reads it;
- 6.A keeps what each helper returns for "/";
- 6.C's `UndoHistoryRow` is in Operations;
- 6.D has 40 requirements, and `readlink` stays `String`;
- about 10 of `JSString.equals` aren't paths;
- the loose matches are 9;
- `effectiveBarFilters` belongs in Foundation.

## How the work is done

- **Behavior doesn't change.**
  Every step in Phases 2–5 is a refactor: what people see, the goldens (`git diff --stat Tests/Golden` empty), saved formats and accessibility identifiers stay as they are.
  A step that finds a real bug fixes it in a commit of its own, with its test, and says so in the report.
- **Each step is one `/change`, landed before the next one starts** in the same file.
  Steps in different files can run side by side, but one test run at a time on this Mac still applies.
- **Forwarding first, then moving tests.**
  When a section leaves a controller, the controller keeps forwarding members for what tests reach (`content.paneFilters`, `viewer.textView`) so the suites still compile; the step's tests move to the new type in the same change or the next; the forwards go when nothing uses them.
- **`--affected` misses extractions.**
  `scripts/lib/affected-tests.sh` picks tests in the changed file's area and tests that name a type it declares.
  It leaves out a type named by more than a quarter of a bundle's test files, so it never picks by `MainWindowController` (156 of 380).
  A test that reaches a moved section through `tab.content.x` names neither the old nor the new type.
  So each split step finds, by the members it moves (`rg '\.paneFilters\b' Tests`), the suites outside its area that reach them and runs them with `--scope` while working (2.6).
  Every split step also runs a full `scripts/ci.sh` before it lands.
- **Moved code takes its CI allowlist lines with it**: `scripts/lib/key-window-reads-allowed.txt` matches by file path and line text (line 2 is in `ContentPaneController`), as does `scripts/lib/url-path-readbacks.txt`.
- **The new types follow patterns already here**: `ExplorerWindowContext` (a protocol `ExplorerToolbar` holds), `SearchSessionHost`, `ViewerFinding` (four views, one find), `ViewerPictures` (pictures already moved out of the controller), `FolderPane`, and the pure tables in Foundation (`CommandAvailability`, `ContextMenuRules`).
- **Size names** are `/change`'s: *small* is about a day of agent work, *large* more, *critical* touches the write engine.

## Phase 0: write down what's owed and stop the growth (small, no risk)

0.1 **`docs/state/tech-debt.md` gets the entries it lacks**, each with its measure and a pointer here:
the three controllers (sizes, churn, what each split is);
the path type (pointer to [one-path-type.md](../records/one-path-type.md), the 9 loose matches, the 6 Character-based name helpers);
the 6 timer abstractions (one each in Foundation, FileSystem, Operations and AppKit, and more) and the 10 hand-written test clocks;
`JSString` and `NodePath` named after the port they came from;
the thread-safety pattern of `NSLock` beside `nonisolated(unsafe) static var` (43 `@unchecked Sendable` and 17 `nonisolated(unsafe)` in the core), to move to `Mutex` when a file is touched;
three FileSystem files that draw (`SystemPickers`, `FileDrag`, `LinkBadge`).

0.2 Done on 2026-12-16: the test-suite audit was deleted, its done packages checked and its open Package 6 items left to 2.7.

0.3 **A choice for the owner: hold features out of the sections being split.**
While a section of a controller is being moved (for example the filter while Phase 3.5–3.6 runs), a feature that would add to that section waits, or is written in the new type.
Without this, each split chases a moving target: `ContentPaneController` gained 1,263 lines in the six days before this plan.
This is a way of working for the length of the plan, not a decision about the app.

## Phase 1: the process docs (large, low risk)

First, because every later change pays for the docs' size and for copies that disagree.
This phase is now [lighter-docs.md](lighter-docs.md), which also covers the behavior docs, the memory, plans, records and comments.
Its D1 to D4 are what this phase was: the contradictions fixed, one home per rule, CLAUDE.md to about 650 words, changes.md split by when it is read, history to git and `records/`.
One correction from it: text in decisions.md read only when proposing an entry moves to a file of its own, not to the end of decisions.md, as the Read tool loads a whole file.

## Phase 2: tests that survive refactoring (large, low risk)

Before the splits, so each split moves fewer tests.

**What `main` did since this plan (2026-12-17, commits `d9fb4f78`, `1350d276`, `5e3fd691`, `3104d8df`, `90b56186`, `16d85b64`).**
- `TimerScheduling` gained `sleep(for: Duration) async -> Bool` and `schedule(after: Duration)`.
- The Viewer's rests run on timers the window holds (`viewerTimers`, `viewerNow`, `viewerFollowTimer`, `viewerWatchFolder`), given to each viewer by `setTimers` when it is made.
- Fourteen "work in flight" checks were added (`hasPendingBackgroundReads`, `hasPendingLoads`, `InfoController.isAsking`, `diskChecksInFlight` and others), and tests pair them with `drainMainQueue`.
- Fixed waits in Tests went from 318 to 178, and those of 100 ms or more from 183 to 63.
- A CI step, `test-sleeps` (`scripts/lib/test-sleeps.sh`, caps in `scripts/lib/test-sleeps-allowed.txt`), fails when a sleep right before a check comes back; 32 such sleeps are capped in 25 files.

So 2.1 to 2.3 are partly done; what is left of each is below.

2.1 **One main-actor clock (done).**
`TimerScheduling` is the clock, with `sleep(for:)` and `schedule(after:)` now.
What is left:
- **"Now" on the clock (done).**
  `TimerScheduling` has `now`; the Viewer's `now` closures, `viewerNow` and `AvailableSpace.uptime` are gone.
- **One clock per window, read when used (done).**
  `ExplorerServices.timers` is the clock, and each window's `clock` (`WindowClock`) asks the services for it at every timer, sleep and look at the time.
  The panes, lists, path bars and their editors, search, drag and drop, the toolbar, the Info panel and every viewer hold it from when they are made, so a clock a test puts in (`useClock`) reaches the parts made before it; `viewerTimers` is gone.
  `WindowClockTests` checks each part holds it and that a clock put in later is the one used.
  Not per window, as they aren't: `MainWindowController.dialogTimers` (a static the tests set) and `AvailableSpace.shared` (one for the app).
- **One test clock (done for `TimerScheduling`).**
  `ManualTimers`, `VirtualTimers` and `StepTimers` (79 test files) are one `TestTimers` in `BrowseyTestSupport`, with `time`, `now`, `date`, `pending`, `pendingDelays` and `advanceAndDrain`.
  The seven clocks of other protocols (`StateTimer`, `FolderWatchScheduler`, the coordinator's `ManualClock` and others) sit on it when their files are next touched.
- `AppClock` stays the source of "now" for what is shown (`BROWSEY_NOW`), and `StateTimer` stays for work off the main actor.
- `FolderWatchScheduler`, `CoordinatorClock`, `SidebarModel.schedule` and `VolumeWatcher.dispatchSchedule` get thin adapters when their files are next touched.

2.2 **The app's own rests go through it (done).**
- Previews' rests (the front watch, late shapes, near and far shapes, the facts read first, the sharpen after a resize) are on the list's clock, and "when it last scrolled" is the clock's time; the caches' clean-up 20 s after launch stays on a background queue, as it is the app's.
- The path bar's wait for a double-click (`segmentClickDelay`) is on the path bar row's clock.
- The toolbar's history hold is tested on a `TestTimers` (`ToolbarStateGUITests`), not slept.
- Follow has its own `MainWindowController.followDelay`; the test that slept past it moves its clock instead.
- Kept as they are, with why: `CopyContentsAction.slowDelay` and `undoLookCardAfter` are given by the tests already; the drag's wait for the disks and the Icons' fit pass waiting out a scroll poll real things; `SystemFileClipboard`'s write limit is the app's, not a window's; the automation runner and the animations wait real time on purpose.

2.3 **One "settled" wait, and the long fixed waits sorted (done).**
- `settled()` and `hasNothingUnderWay` are on `MainWindowController` in the AppKit tests' kit (`WindowTestKit.swift`), not `BrowseyTestSupport`, which can't see the window. It waits until no pane navigates or has a change from outside to read, no list reads in the background, Previews neither reads facts nor places late shapes, no viewer reads its file or asks the disk, the Info panel doesn't read and no write holds the window; then it runs `drainMainQueue`.
- The tests that pair the checks with `drainMainQueue` by hand move to it when touched.
- Of the 95 fixed waits of 100 ms or more, and polls, sorted on 2026-12-17: 16 now wait on a signal (`settled()`, a `waitUntil` on what is checked, or `drainMainQueue` once the work is seen done); 28 stay and say what real thing they wait for (FSEvents, AppKit's menus and animations, a process, the wall clock under test); 49 are short polls in a loop or fakes slow on purpose, left as they are.
- Ten stay only until the app gives a signal or a clock, each a small change for when its file is next touched:
  `SystemFileClipboard`'s write limit (`SystemClipboardBridgeTests`), `PictureLoader.takeRawTurn`'s limit (`PictureLoaderTests`), `DecodeGate`'s stall timer (`DecodeGateTests`), `FolderTurns`' count of starts waiting (`FolderTurnsTests`), `ScreenGeometry.keepsWaitingTabs`' looks (`NativeWindowsTests`), the Info panel's `tagsLoad.readsEnded` (`TagsPopoverTests`), a count of drops under way in `TabDragDrop` (`DragDropMatrixTests`) `AutomationRunner.settle` (`AutomationStepWindowTests`), a link's original looked up off the main thread (`OpenKeyRepeatTests`), and a write's analysis before its card marks the window busy (`OpenKeyRepeatTests`, `DeleteImmediatelyWindowTests`).

  As done, each test waits on what the app now gives:
  - a clock a test puts in: the clipboard's wait limit (`SystemFileClipboard.timers`) and the RAW turn's (`PictureLoader.clock`);
  - the stall checks run by the test (`DecodeGate`'s `startStallTimer`);
  - counts: the pieces waiting their turn (`FolderTurns.waitingCount`), the tag reads ended (`InfoController.tagReadsEnded`), the drops under way (`TabDragDrop.dropsUnderWay`), the runner's settling looks (`AutomationRunner.settleLooks`), the links whose originals are looked up (`MainWindowController.originalLookups`) and the writes asked to start (`ExplorerWriteSession.writesAsked`, which a repeat that starts nothing leaves as it was);
  - word that the waiting tabs' looks have all ended (`keepsWaitingTabs`'s `looksEnded`).

2.4 **A small window driver (done; no mass rewrite, the owner's choice of 2026-12-17).**
`WindowDriver` (`tab.driver`, in `Tests/BrowseyAppKitTests/Windows/`) and `PaneDriver` give a test its hands on a tab: a pane by side, `select(paths:)` and `select(_ names:)`, `focusList`, `open`, `run` and `canRun` (false where a menu item would be dimmed), `press` (a key down as macOS hands it to the window), `folder`, `entries`, `names`, `selectedPaths`, `selectedNames`, `viewer`, `settled` and `until`.
New tests start with it, and a test touched for another reason may move to it.
The ~120 files that reach `content.entries`, `content.select(paths:)`, `selection.paths`, `focusList` and `shownFolderPath` are not rewritten: Phase 3 keeps the listing and the selection on `ContentPaneController`, so moving them would save its splits nothing.
The tests that reach the controller's insides move to the extracted types inside each split step (2.6).

2.5 **Statics put back by one trait (done).**
- `WindowSeams` is a list of 50 seams: the window's statics, drag and drop's, Previews', the pointer's and the Info panel's stand-ins and timings, two shared settings, `PreparingSheet.isEnabled` (which `WritingWindow.open` turned off and never put back) and the app's menu. Every test of `ExplorerWindowlessTests` has it; 109 hand-written restores and the values they saved are gone from 32 files. `WindowSeamsTests` checks seams of each kind come back, also when a test throws.
- The eleven Operations Undo suites run their tests side by side: none shares anything (each its own folder, its own coordinator); five runs of them together passed. `UndoRecordingCoordinatorTests` now waits for an operation's end as the window tells it, as the others do, where it polled with a 4 s deadline that a busy main actor could pass. Six suites stay `.serialized`, each with a comment saying why: disk images ejected in turn, main-actor turns counted, drawing, menus, windows.

2.6 **The tests a split reaches are found by what it moves, not by type.**
A map from extracted types to their controller would choose nothing:
- `affected-tests.sh` leaves out a type more than a quarter of a bundle's test files name, as `MainWindowController` is (156 of 380);
- tests outside `Content/` reach the controller through `tab.content` without naming it (it is named in 18 test files, reached in 179);
- a file extracted into `Content/` or `Viewer/` already chooses those folders' tests by area.

So each split step's brief lists the suites that reach the members it moves, found with `rg` (for example `rg -l '\.paneFilters\b|\.applyFilterKey\b' Tests`), and runs them with `--scope` while working.
The full run before landing stays.
No change to the script.

2.7 **The test-suite audit is closed (done).**
- The path bar's double-click cancelling a single click is tested on a `TestTimers` (`PathBarViewTests`), past the click's wait, where it raced a second bar on the real clock.
- A folder with a child that fails, moved to another disk, and a Stop between a copy put in place and its original removed were tested on `main` already (`MoveToAnotherDiskTests`); the Stop's test now pins the outcome (the file moved whole, its original gone, the next not started, the paste partly done) where it took either.
- Items 11 and 16b named code that no longer exists and are dropped; `removeEmptyFolder` and the toolbar's hold were done.

**Done when:** no test waits a fixed time for the app's own timers; the remaining fixed waits each say what real-time thing they wait for; window tests reach through the driver for select, run, read and wait.

**Benefit:** the full run gets shorter as the 63 fixed waits of 100 ms or more that are left go (to be measured before and after with `scripts/ci.sh`'s own times).
Runs should also stall less, since waiting on a signal doesn't depend on how loaded the Mac is.

## Phase 3: ContentPaneController (large, medium risk)

Goal: a controller of about 2,000 lines that owns the listing, the selection and the view mode, with the filter, the reads and the search as types of their own.
The order is easiest and most useful first; each step is one `/change`.

3.0 **One entry point for "the listing changed" (done: `listingChanged(_ ListingChange)`, `ListingChangeTests`, and `show` in stages).**
`show` and its neighbours reset caches by hand at many sites: `filterListingGeneration &+= 1` 6 times, `cachedDateTree = nil` 10, `filterDatesCompletedKey = nil` 9, `invalidateListedIndex()` 7.
The resets differ on purpose by path:
- with `preserveFilterDates` (1041–1050), the filter's dates, its generation and `listingReads` are kept, while `details`, `datesTakenAskedThisListing` and `ratingsAskedThisListing` are reset;
- the fast path that reuses an unchanged order (1077–1095) skips `invalidateListedIndex()`;
- the other path (1097–1109) saves `previousListedIndex` before invalidating it and restores it after `reorder` when the keys didn't change;
- `filesTouched` (1056) compares the old `listed` with the new entries before `listed` changes;
- `showError` (1274–1281) returns early for a folder in the background under a search, bumping nothing.

The steps:
- Characterization tests come first, one for each of these paths, checking which caches survive.
- Then the resets become `listingChanged(_ reason: ListingChange)`, a typed reason that carries these cases (refresh keeping dates, same order, new order, error), sent at the same points in `show` as today: before or after `reorder` as each reset is now.
- `show` (324 lines) is then broken into its stages: read, order, group, filter, place, restore.

Since this plan, `main` (`977a1f2c`, `16d85b64`) added version counters (`listedVersion` and `selectionItemsVersion` on `didSet`, `detailsVersion`, `folderSizesVersion`) and caches (`cachedSelectedEntries`, `cachedSelectionStatus`).
They are more state that the listing's change must reset or bump, so `ListingChange` covers them too; `show` is now about 24 lines longer, at line 928.

Medium; medium risk, as order matters.
It comes first because every extraction after it needs one place to hear "the listing changed".

3.1 **Sidecars: done as a type, not as a file.**
Moved to a file of their own, the sidecars would have opened about 15 private members of the controller to the whole module.
What stands apart is `SharedSidecarReads`: what shared sidecars say they are for, kept by the time and size their entries had, read off the main thread once at a time.
Folding sidecars into the listing stays with the listing, which it is part of (the items shown, those kept shown for the selection, the folder shown again when the choice changes).

3.2 **`RatingReads`** (done: `Content/RatingReads.swift`).
- Moves `ratingsWaiting`, `ratingsKept`, `ratingsAskedThisListing`, `ratingsAskedCount` and `ratingsReading`.
- Needs `sidecarFiles(for:)`, `factsStamp(of:key:)` and `listingChanged`.
- Reports "all read", which the controller turns into `filterChanged(.keptWhereShown)`.
- About 13 references in. Small, low risk.

3.3 **`DatesTakenReads`** (done: `Content/DatesTakenReads.swift`).
- Moves 11 properties (`datesTaken*`, `movieDates*`, `readAgainInZone`).
- Needs the time zone, `listKey`, `factsStamp` and `listingReads`.
- Reports rows to draw again, a regroup or reorder, and `onNeedsReadingAgain`.
- About 16 references in. Small, low risk.

3.4 **`ViewportReads`, one generic type for details and tags** (done as `ViewportFlights`: the reads under way, and the group-by-folder loop, once; the caches stay with the controller, as `details` counts versions on `didSet`).
- Moves about 14 properties and removes the copied pairs `cancelAllViewport{Metadata,Tags}`, `cancelDisjointViewport{…}` (3927–3985) and the group-by-folder loop written twice (4005, 4100).
- `show` touches these caches 7 times directly; after 3.0 it goes through `listingChanged`.
- Medium.

3.5 **`FilterDateReads`** (done as `FilterDates`, `Content/FilterDates.swift`).
- It holds the read under way, the dates kept for a field, folder and zone, the dates found complete and the Date menu's tree, and answers an item's date as far as it is known.
- When to read, and whether a read still answers for what is shown, stay with the controller (`reconcileFilterDateDemand`), as they read the filters, the folder and search; so do the listing's generation and reads, which the rest of the listing uses, and `readingDates`, the filter's state as `readingRatings` is.
- `folderWasUnwatched` is back with the listing.

3.6 **`PaneFilterController`: done in parts, not as one controller.**
- `PaneFilters.narrowingNow` (Foundation, with unit tests) is `effectiveBarFilters`' rule: the tags, ratings and dates chosen narrow only once read.
- `PaneFilterState` holds the bar as the tab keeps it: its filters, whether only a typed name opened it, and the notice held back while several changes are made as one.
- `FilterFacts.of` is `filterFacts` made pure, the tags changed here, the item's date and its rating given.
- Kept in the controller, as a whole `PaneFilterController` would only move the tangle: refiltering (`filterChanged`), which orders, groups and selects; the tag-name demand, which asks the listing to be read again; the chosen titles and the day finder, each a few lines.

3.7 **The status line's text as a pure function (done: `PathBarRowView.StatusLine.of`, with unit tests).**
`updateStatus()` keeps the room left on the disk, setting the path bar and the Info panel's notice.

3.8 **`ContentPaneEvents` in place of 41 closures: done in part.**
- `onDetailsChanged` and `onTagsChanged`, single slots a second listener would have taken, are `PaneListeners`: one action an owner (`listenToDetails`, `listenToTagChanges`).
- The eight view settings' closures in `wireContent` share one `keepViewSetting`: the folder's view's where it keeps the setting, else the pane's own, the tab told but for a size the folder's view kept.
- Not done, by choice: the other closures as one protocol. Each is a callback of its own with its own wiring; a protocol would rename them, take out no copy and fix nothing, and touch every test that sets one.

3.9 **Search as a listing source: not done.**
With the reads, the filter's dates and the listing's changes apart (3.0–3.5), the swap of listings for search results no longer tangles them; the plan kept it for if it still did.

**Tests that move with each step:**
- 3.4: details and tags, 167 references in 24 files.
- 3.5 and 3.6: filter bar, dates and ratings 285 in 16 files; typed filter 268 in 35.
- 3.9: search, 94 in 16.
- `LeadStaysInViewTests` (254) and `FilterBarFiltersTests` (193) are the largest.

**Docs to keep true:** behavior docs describe behavior, not this code, so they stay true; the records and plans that name its functions (outside-reviews-2026-12-12.md:14, viewer-sidecar-changes.md:20, sidecar-lookup.md:25, preview-requests-and-shapes/README.md) are records and are left.

## Phase 4: the Viewer (large, medium risk)

Goal: a `ViewerController` that routes, with a body per kind of file, and a `ViewerCoordinator` that the window owns.
It keeps the Viewer's promises (docs/behavior/views/viewer.md, viewer-pictures.md and viewer-documents.md):
- one viewer kept per pane, so a Space after the first builds nothing;
- parts made when first needed;
- the Viewer view in one frame;
- Follow and its delay;
- Read/Edit and Source/Preview belonging to the pane;
- every way off unsaved edits asking first;
- the next file opening at the zoom of the one before;
- Markdown's Preview made off the main thread;
- ⌘F in each kind's own bar;
- ⌘C and right-click following what is selected;
- stepping never skipping an item;
- the keyboard going into the text.

4.1 **The name.**
- Done: `TextViewer` became `Viewer`: the folders in `Sources/` and `Tests/` together (`affected-tests.sh` matches by folder), `TextViewerController` → `ViewerController`, and `TextViewerSettings`, `TextViewerTheme` and `TextViewerAppearance` to match.
- **Kept as they are:** `PreferenceKey.textViewerSettings` and its JSON key `"textViewerSettings"` (read by `PreferencesSanitizer.swift:455`, fixed by `Tests/Recorded/3.0.0/app-state-cases.json` and `Tests/Golden/prefs-sanitize.json`); the property `AppPreferences.textViewerSettings`, unless a `CodingKey` keeps the key; the 50 accessibility identifiers `"textViewer.*"` (tests and `tools/capture/elements.json` use them).
- Mechanical, one commit, at a quiet moment, as it touches everything open on the Viewer.
- Small, low risk.

4.2 **Sections where they belong.**
The MARKs don't match their code:
- the lifecycle (`show`, `putAway`, `reload`, `apply`, `showBody`) sits under "Copy and Select All" (1191–1788, 598 lines);
- Markdown's Preview sits under "The card";
- find sits under "The bar".

The file is cut into extensions by real section, with no logic changed, so the following steps' diffs are readable.
Small.

As done: the extensions stay in `ViewerController.swift`, where `private` still reaches them, as files of their own would have opened about 120 private members to the module before 4.3 to 4.5 move them into types.
The class keeps its stored properties (those that sat among the sections came up to the others), `init`, `loadView` and `viewDidDisappear`; 21 extensions follow, each under its own MARK: the parts made when first needed, the file shown, the card and the message, the keyboard, Copy and Select All, pages, zoom, Markdown's Preview and its links, the Preview of HTML, SVG, CSV and JSON, Read or Edit and Source or Preview, saving, the file on disk in place of the edits (Revert, Use File on Disk), the bar and the viewer's keys, Esc, find, changes on disk, look, header and footer, full screen, layout.
Every line of the class is in it once, as before (checked line by line, the MARKs and braces aside).

4.3 is two steps, as "Changes on disk" serves every kind of file, not only text.

4.3a **`ViewerFileTracking`**, for every kind of file: `watch`, `changedOnDisk`, `DiskCheck`, `fileLeft`, `follow(_ moves:)`, `fileMoved`, `gone` and the file's identity (2974–3235).
It reports to the bodies:
- a picture's sidecars that may have changed (`watch` → `sidecarMayHaveChanged`, 2988, 3015–3018);
- the pictures shown together or in Compare that moved (`followPicturesBeside`, `several`, `pictures.moved(from:to:)`, 3161–3227);
- a file to read again (`reload()` for pictures, PDFs, media, HTML and text).

Tests that move with it: a rename of a picture shown in Compare, a sidecar changed beside a picture, a PDF deleted while shown.
`main` (`d9fb4f78`) gave the controller a `watchFolder` seam and `diskChecksInFlight`; both move into `ViewerFileTracking`.
Medium.

As done (`Viewer/ViewerFileTracking.swift`): it holds the file shown as it was read (`file`, at the path it has now, with its identity), whether it went, its watch and the disk checks, and decides what a change on disk, a move by another app or by Browsey, or a file gone means.
What it finds goes to the viewer through `ViewerFileTrackingHost`, the controller in its "Changes on disk" extension: another version (read again, or the bar over the edits), gone, back, moved (the path shown, the picture, a save under way through `saveTargetMoved`, the document's hook in 4.3b), a sidecar that may have changed, the pictures beside and several shown.
The controller keeps forwards for what the window and tests read (`file`, `gone`, `watchFolder`, `diskChecksInFlight`, `watchBegun`, `follow`); `isSidecarName` is the tracking's, and its test says so.
The saves tell it what they need: `setAsideChecksBegun` as one begins, `written(identity:)` as one ends, `changedOnDisk` after.
The tests that move with it are new ones on the type itself, with a viewer of their own (`ViewerFileTrackingTests`): a sidecar changed beside a picture, a PDF deleted while shown, a rename by another app, a picture in Compare renamed by Browsey, several shown, a save holding the look back.
The window's tests of the same (`ViewerPlaceTests`, `ViewerSaveWindowTests`, the sidecars' in `PictureToolsWindowTests`) stay where they are, as they check the window around it; `ViewerWindowTests` had none of these.

4.3b **`ViewerTextDocument`**: editing, whether it is dirty, saving, the conflict bar and Revert (2180–2496, 3237–3282).
- About 20 properties (`isEditing`, `isDirty`, `savedText`, `textBase`, `knownModified`, `saving`, `conflictBar`, `writeFile` …).
- What a save shares with the rest crosses `await`s, and the split keeps it:
  - `save()` (2213, 2223) and `useFileOnDisk()` (3247–3259) check the controller's `loadNumber` when they resume, so the document gets a generation from the controller and checks it the same way;
  - `fileMoved(from:to:)` (3224) changes `saving?.path` while a save runs, so 4.3a calls the document's own `fileMoved` hook;
  - `saveEnded` (2373), `changedOnDisk` (3105, 3117) and `follow` (3197) change `file?.identity` and `gone`, which 4.3a owns and the document reads.
- `setPreview`, `showKeepingPlace`, `place(atLine:)` and `setLanguage` (2082–2178) work with Markdown's Preview and the body shown, so they go with 4.4 and 4.5, not here.
- It is the only part of the Viewer that writes files.
  `ViewerSaveWindowTests` and `ViewerPlaceTests` cover it, and it gains a rename during a save and a Use File on Disk after the next file opened.
- Large; **critical**, as a mistake loses an edit or writes the wrong file.

As done (`Viewer/ViewerTextDocument.swift`): it holds Read or Edit (`isEditing`), whether there are edits, the text as saved and what the edits are measured against (`savedText`, `textBase`), the version on disk (`knownModified`), the save under way and the saves begun, `writeFile` and `slowSaveDelay`, the conflict bar, the questions open per window; and does Save, the leave question, Don't Save, Revert, Keep Mine and Use Their Version.
- Every `await` it crosses checks the file is still the one shown as before: it reads the controller's `loadNumber` as `ViewerTextDocumentHost.showingNumber` where the controller read `loadNumber` (`save`'s question, `revertToSaved`'s wait, `useFileOnDisk`'s wait and read).
- Where the file is and whether it went are the tracking's, which the document holds: a save sets its checks aside as it begins, says what it wrote as it ends (`written(identity:)`), and asks it to look after; the tracking's `saveTargetMoved` reaches the document's own hook while a save runs.
- What it can't do itself goes through the host: the text put back with its place (`showSavedText`, as `setText` and the coloring are the text body's), the format read, the Preview drawn again, the message that the file went, the bar placed and laid out.
- The controller keeps forwards for the window and the tests (`isEditing`, `isDirty`, `knownModified`, `isSaving`, `canSave`, `save`, `saveAndWait`, `confirmLeave`, `revertToSaved`, `writeFile`, `slowSaveDelay`); `textDidChange` stays its own, as the text view's delegate, and tells the document; `setEditing` stays with it too, as it switches what shows.
- `ViewerSaveWindowTests` gains a rename by another app during a save, followed once the save ends, and a Use Their Version whose read ends after the next file opened, let go (it fails with the generation check taken out).
- `ViewerWindowTests` had no test of the document alone: its tests of Edit and ⌘S check the keys and the window around them, and stay.

Found in review of 4.3a and 4.3b (Gemini and Fable), fixed in a checkpoint of its own:
- The controller had lost its `isolated deinit` with the watch's stop; it is back, empty, so the viewer and its views are still let go on the main actor.
- `useTheirVersionReadAfterTheNextFileOpenedIsLetGo` could check before the viewer had the read under load: the read now comes back on the main actor, and the test waits for that (it fails with the generation check taken out).
- The tracking test named for Compare and "nothing asked of the disk" checked neither: it is named for what it checks, a rename by Browsey followed by the write's word and the pictures beside told.
- `setAsideChecksBegun` has a test on the type: a look at the disk under way as a save begins is set aside (it fails with the call made a no-op).
- `ViewerFileTracking.watch` stops the watch before it, so a caller can't leave one running; today's callers had stopped it already.
- `ViewerFileTrackingHost.isDirty` went, as the tracking never read it.

4.4 **Markdown's Preview to a type of its own**: about 16 properties (`previewView`, `previewScroll`, `previewFind`, `previewImages`, `previewMaking` …) and 1847–2004.
Medium.

As done (`Viewer/ViewerMarkdownPreview.swift`): it holds the Preview's view and scroll view, its find, the `make` seam, the pictures read and their read, what shows and what is being made, the Preview made as the Viewer view came up, and the heading gone to or waited for; it makes the Preview off the main thread as before (`render`, `BlockingWork.runUnlessCancelled`), reads the pictures, and goes to a heading.
- It is made with the viewer, as its views were, and set up in `loadView` as they were; nothing is made earlier or later.
- What it asks of the viewer goes through `ViewerMarkdownPreviewHost`: which file shows (`showingNumber`, the old `loadNumber` checks), the text's changes, the theme and size, the clock, the source and the file's URL.
- The viewer tells it as a file is to show (`willShow`), read (`fileRead`), read again (`fileReadAgain`), let go (`forgetFile`) and put away; it keeps forwards for the window and the tests (`previewView`, `previewFind`, `previewText`, `makePreview`, `showHeading`).
- Kept in the controller, for 4.5: whether the Preview shows (`showBody`), the switch between the source and the Preview with its place (`showKeepingPlace`, `place(atLine:)`, `switchPlace`), and following a link (`follow(link:)`), which is the window's but for a heading.
- The five tests of the Preview alone moved from `ViewerWindowTests` to `ViewerMarkdownPreviewWindowTests`, with their `PreviewGates`; the tests of its keys and of Source or Preview stay, as they check the window around it.

4.5 **`ViewerBody`**, one protocol for what a kind of file shows.
- The name `ViewerContent` is already a Foundation enum.
- It covers: its view, show and clear, `finder: ViewerFinding?`, zoom steps, the view that takes the keyboard, Copy and Select All, pages, its context menu, and its kind for the bar.
- Bodies: Text (with 4.3b and 4.4), RichPreview (wraps `ViewerRichPreview`), Picture (wraps `ViewerPictures`), Document (PDF, Quick Look), Media, Card.
- `showBody`'s switch, `shownBody` (65 uses) and `*IfMade` (85) become dispatch.
- It follows `ViewerFinding`, which does this already for find.
- Once the text body's owner is settled, what 4.3 left writable across the module narrows: `tracking.file`, `document.isEditing`, `savedText` and `knownModified` set by the controller as plain properties, and the controller's `tracking` and `document` themselves.
- Large, medium risk.

As done (`Viewer/ViewerBody.swift`): `ViewerBody` is one protocol for a way of showing a file, with what doesn't apply answering no or nil, and `ViewerBodyKind` the old `Body` enum.
- Bodies: text (`ViewerTextBody`), Markdown's Preview (`ViewerMarkdownPreview` itself), the Preview of HTML, SVG, CSV and JSON, pictures, PDF, Quick Look, movies and sounds, the card and the message; PDF and Quick Look are two bodies, not one Document, as they share no code.
- The bodies made when first needed (PDF, rich Preview, media, card) hold their `ifMade` and make it as before, from a function of the controller's that wires it; the controller's `…IfMade` are forwards.
- Dispatch now: `showBody` (each body shown or hidden in the order they were, then what the others showed let go once the find's marks are, in place of the switch), the keyboard's view, Select All, pages, find, the zoom commands and presets, the zoom kept for the next file (`keptZoom` keyed by the kind), the bars' zoom, the bar's kind and the layout of the parts. Quick Look's fit to width is its body's.
- Kept as checks of the kind (`shownBody == .image` and the like, 51): what is a picture's or the text's own (picture tools, sidecars, the arrows' glide, the find bar's policy as a body shows, Read or Edit), where a protocol member would name one body.
- Narrowed: the tracking takes and forgets its file by `took(_:)` and `forgetFile()`, the document sets Read or Edit, the text read and its date by methods, and `tracking` and `document` are private to the controller.
- Tests: the PDF and Quick Look tests of `ViewerWindowTests` moved to `ViewerDocumentWindowTests` (14, with `PageServer` and the spreadsheet writer), the picture and sound tests to `ViewerPictureAndSoundWindowTests` (4); the files they write are in `ViewerTestFiles.swift`, which `ViewerWindowTests` uses too.

4.6 **`ViewerCoordinator`, owned by the window**, takes from `MainWindowController+Viewer*.swift`:
- `makeViewer`'s wiring (450–765, 49 callbacks);
- Follow (`viewerFollowNumber`, `followingTo`, `followedTo`, `followedSourceLead`), on the clock of 2.1;
- opening and read-ahead;
- keeping and restoring viewers with the tab (`keptViewers`, `closedSecondViewer`);
- stepping, the filmstrip, and the glue of Compare and Several;
- `ViewerStrip` (1057–1211), to a file of its own;
- `viewerPageRequest`, which four places in two files bump by hand, becoming a token type (`begin`, `invalidate`, `isCurrent`).

The window's new Viewer timers (`viewerTimers`, `viewerNow`, `viewerFollowTimer`, `viewerWatchFolder`, from `main`'s `d9fb4f78`) move into the coordinator too; Follow already runs on a timer token, which replaces `viewerFollowNumber`.

`BrowserPane`'s 18 Viewer properties become one `PaneViewerState`, which stays on the pane.
Follow's `followingTo` and `followedTo` live there too.
`attemptNavigation` reads and clears them as it arrives (`BrowserPane.swift:1425–1429`), so the coordinator sets them and navigation reads them, rather than the coordinator owning them.

What it leaves behind:
- window events, which it forwards;
- menu validation;
- routing to `commandViewer`;
- the question about unsaved edits when a window closes, which calls into the coordinator.

Large, medium risk.

Done in part, and stopped there, as the rest would have grown the step past twice its size:
- `ViewerStrip` is in a file of its own.
- `viewerPageRequest` is `ViewerPageRequests`, a token with `begin`, `invalidate` and `isCurrent`.
- `ViewerCoordinator` (`Viewer/ViewerCoordinator.swift`), owned by the window as `viewerCoordinator`, holds the window's Viewer state (Follow's run and its timer, the folder watch the viewers use, the viewers kept with the tab, the second pane's viewer ⌘\ closed, the page requests) and Follow's scheduling; the window keeps `followSelection(of:)` and `followDelay` as forwards. Follow keeps its number beside its timer token: the token is cancelled as a new selection comes, and the number still stops a callback already on its way, which the token alone doesn't promise.
Left, each to be a step of its own with the owner's yes:
- the rest of `MainWindowController+Viewer*.swift` and `+Compare.swift` into the coordinator (`makeViewer`'s wiring, opening and read-ahead, keeping and restoring viewers, stepping, the filmstrip, Compare and Several): 88 functions and about 2,400 lines, which tests call 414 times; done with forwards first, as the plan says, it about doubles what moves;
- `PaneViewerState` on the pane: 17 properties, 113 references in the sources and 55 in the tests, some by names another type has too (`viewBeforeViewer` of a folder's view's settings, `viewerOpening` of a scenario's step), so it can't be done by a search and replace.

Found in review of the whole phase (round 2, Gemini and Fable), fixed in a checkpoint of its own:
- Follow's timer outlived a window closed as a selection waited to be followed: `ViewerCoordinator.windowClosing()` lets go of it and of the page requests, and the coordinator's `isolated deinit` cancels the timer (a test arms Follow, closes, and nothing is followed; it fails without the fix).
- Markdown's Preview went on being made, and its pictures read, off the main thread for a viewer gone: its `isolated deinit` cancels them, as showing another file does (a test closes over a Preview being made; it fails without the deinit). The pictures' read has no test of its own: holding one needs files read by `MarkdownImages` on a thread of its own, with no signal to wait on.
- `layoutViews` makes no array of the bodies' views: it sets each made body's frame in the same loop.
- `ViewerFileTracking.watch` clears the watch it stops before it sets the next, as `letGo()` does.
- `ViewerCoordinator`'s comment named a type that isn't there.
Left on purpose: `follower(of:)` doesn't check the pane is still the window's (the second pane closed and opened again within 80 ms), narrowed by the first fix; `showBody`'s loop reorders three steps no path reaches, and the keyboard's view and the pages go by the body shown, which its visibility always matches.

**Speed, before and after (2026-12-18, optimized build with `DEBUG`, base and the last checkpoint run in turn, 5 runs each, medians):** nothing slower than base's own spread but noise, rerun to tell.
- Opening the Viewer (Space), first and kept: a picture 225 / 59 ms before, 215 / 62 ms after; a 4 MB text 180 / 114 and 180 / 110; Markdown 140 / 67 and 139 / 71; a PDF 116 / 58 and 105 / 56; in the second pane 180 / 50 and 201 / 55, each within base's spread.
- Next Item held 60 times every 33 ms: over pictures 23.7 ms a frame and 33.4 between frames, before and after; over texts 0.8 and 10.2, before and after; all 60 steps each time.
- The filmstrip scrolled: 1.6 ms a frame, before and after. Follow, stepped 60 times: 9.5 ms between frames, before and after.
- A kept viewer opening on a picture comes in one look or two (a frame of the view before slips in while the picture is made), as whether the display's frame falls before the main thread's work; both builds do both, the time the picture shows the same. The CPU-time tests of the Viewer pass as on base.
- One allocation a step that 4.5 had added (the bodies' list, and the zoom steps' array) was taken out before the last runs.

**Tests that move:**
- 2,452 references to 141 members in 54 files.
- 854 of them go to parts a split moves (`pictures` 318, `textView` 182, `findBar` 45, `filmstrip` 41, `pdfView` 39).
- `ViewerWindowTests` (596 references, 3,279 lines) is the largest and is split along with 4.3 to 4.5.

## Phase 5: MainWindowController (large, medium risk)

Goal: helpers depend on narrow protocols rather than the class, and the three longest functions become tables and value types.
- 5.1 and 5.2 can start after Phase 2.
- 5.3 waits for 3.8 (which removes most of `wireContent`'s reasons to reach the class) and 4.6.

5.1 **The easy helpers first.**
`TabUndoHistory` and `TabActivity` use about 4 members each (`window`, the two toolbar lists, a few preferences), so they get a small protocol, which proves the pattern.
`TabUndoHistory.swift:94–103` also holds an `extension MainWindowController` (`performFileUndo`), which stays on the window.
Small.

As done (`Toolbar/ToolbarListHost.swift`): `ToolbarListHost` is what the two lists use of their tab: its window, its preferences, the history the toolbar follows (`toolbarUndoHistory`), and the clipboard's and the Undo History's lists to close (`closeClipboardList`, `closeUndoHistoryList`);
the window conforms.
- Which list closes which is as it was: the Undo History closes the clipboard's, Activity both.
- `TabActivity` takes its `ActivityCenter` (the app's own unless a test gives one), so a test lists what it likes without touching the app's.
- `ToolbarListHostTests` open each list over a stand-in for the tab, a window never shown: nothing opens with nothing to list, each closes the lists it closed before, the Undo History follows the history, Escape closes them.
- It cost a protocol of five members, two lines in each list and the center's seam.

5.2 **Clipboard methods to where they belong.**
- The clipboard methods now written as `extension MainWindowController` inside `TabClipboard.swift` and `ClipboardShelfActions.swift` move into `TabClipboard`, with the state they use (`clipboardSidecars`, `settlingSidecarIntents`).
- The gates stay three: helpers need different subsets.
  `TabClipboard.swift:336`, `BrowserPane.swift:821` and `ContextMenuCoordinator.swift:236` check `isWriteLocked` alone; `TabUndoHistory.swift:98` doesn't check it; `TabDragDrop.swift:115–116` also checks an attached sheet and `CopyPasteDialogs.isOpen(in:)`.
- The toolbar lists' mutual `.close()` calls stay as they are.
  `TabUndoHistory.swift:47` closes the clipboard list but not Activity, while `TabActivity.swift:33–34` closes both.
  Making them alike would change what people see, so it is the owner's to say, as a change of its own.
- Small.

As done: `TabClipboard` holds the clipboard's commands as well as its marks and list: the look at the system's clipboard before a Paste, an Add or the list (`afterLookingAtSystemClipboard`, `clipboardTookIn`), Paste's destination and what Copy records of each item (`pasteDestinationPath`, `clipboardSourceEntries`), Paste's keys as the menus show them, Clear, Reveal, Copy Again for Other Apps, the right-click menu's Copy, Cut, Paste and clipboard commands (`TabClipboard.swift`);
the Adds, Remove, the switch between copied and cut, Use This One Instead, Put Back and the toast of a list replaced, with the sidecars a clipboard command takes along (`clipboardSidecars`, `settlingSidecarIntents`, `ClipboardShelfActions.swift`).
- They were functions, not state: what holds the sidecars stays with the window (`sidecarsCarried`, `sidecarsWithPictures`, which the writes use too), and the clipboard asks it.
- No forwards are left on the window: its callers (the command switch, the write commands, the context menus, the write actions, the app's look at the system's clipboard, a scenario's) and the tests (`tab.clipboardUI.…`, 16 lines in 8 files) call the clipboard's own.
- The three gates and the lists' `.close()` calls are as they were.

5.3 **`TabContext`** for `TabClipboard`, `TabDragDrop` and `TabSearch`, after 5.2.
It is not small: about 25 members.
- the window: `window`, `windowID`, `activate`;
- the active pane: `activePane`, `panes`, `focusedPane`, `searchRootPath`, `trashHomePath`;
- services: `services`, `preferences`, `writeActions`;
- the gates: `isWriteLocked`, `isDialogOpen`, `isCustomizingToolbar`;
- the views: `explorerToolbar`, `sidebarController`, `searchField`, the toolbar lists;
- the clipboard: `afterLookingAtSystemClipboard`, `pasteKeyLabel`;
- the Viewer: `viewerOfView`, `viewerViewMayGo`;
- notices: `clipboardChanged`, `userInteracted`, `holdFolderChanges`, `searchStateChanged`;
- from the tab group, only what the helpers use: `tabChanged()`, `isSelectedTab`, `writeSession`, and the panes of the selected tab (`TabDragDrop.swift:261`, `:654`; `TabSearch.swift:139–142`, `:516`, `:538`).
  `ExplorerTabGroup` itself keeps taking the concrete class, and needs no rewrite.

It builds on `ExplorerWindowContext` (about 25 members, held by `ExplorerToolbar`), and may be that protocol grown, rather than a second one.
What it buys is helpers testable without a window, and a list of what they depend on.
It doesn't make the window smaller.
`BrowserPane` (24 members) and `ContextMenuCoordinator` (53; it holds an `unowned` and a `weak liveTab` both) come after, or are left if the gain is small.
Large; weigh it after 5.1 shows what the pattern costs.

Not done, weighed after 5.1 and 5.2:
- A `TabContext` would still hand out the window's concrete parts: the panes and their content, the sidebar, the toolbar, the write actions and the tab group (`TabClipboard` tells each pane's content its marks, `TabDragDrop` gives the tab and its pane to the drag under way and reads every window's tabs, `TabSearch` holds its `BrowserPane` and uses it 52 times), none of which can be made without a window, so the helpers would stay untestable without one.
- Making them testable needs protocols for those parts too, well past twice this step's size.
- Growing `ExplorerWindowContext` would widen what every pane that holds it sees of the window, where this phase narrows it.
- The one form that would buy testability is a narrow host for `TabClipboard` alone, its needs of the panes turned into members that give values ("show these marks", "the selected entries"): about 150 lines and its tests, not covering drags or search.
  It is the owner's to choose, later.

As done, the narrow host the owner chose (`Clipboard/ClipboardHost.swift`): `TabClipboard` holds a `ClipboardHost`, not the window.
- It is what the clipboard uses of its tab: the window, its ID and preferences, the app's clipboard, the icons, the toolbar's button, the folder on screen and the search, the selection and the list's entries, the tree's selected folder, the write gate and the file operations, and the sidecars a picture takes along;
  the requests are to show the marks (every pane's rows and the sidebar's), to say the clipboard changed, to close the Undo History, to select items in the list, to open a folder, and to hear of the folder opening.
- The window conforms, each member a line or two over what it was called before;
  `TabDragDrop` and `TabSearch` still take the window.
- `ClipboardHostTests` run the clipboard over a stand-in with no window: the marks and their flash, what Copy records from the list and from the tree, where Paste goes, Clear, and Reveal in place or once the folder has opened.

5.4 **`performCommand` by area.**
- 92 case labels over all 181 `AppCommand`s become handlers by area:
  - view and look (71 commands);
  - panes and panels (21);
  - navigation (18);
  - tabs and windows (13);
  - item actions (11);
  - selection and edit (7);
  - search (5);
  - app (4);
  - Viewer and clipboard (4);
  - **the 27 write commands** (2871–2883).
- The write commands' handler is not dead code.
  `performWriteCommand` takes them first, except while the toolbar is being customized (2574).
  Then they reach the switch, and Undo, Redo, Cut, Copy and Paste are sent to the responder chain (`NSApp.sendAction`).
- Exhaustiveness stays with the compiler: one switch maps each `AppCommand` to its area, with no `default:`, and each area's handler switches only over its own.
  A test runs ⌘Z and ⌘C while the toolbar is being customized.
- What runs before and around the switch keeps its order:
  1. the pending filter;
  2. the toolbar-customizing gate;
  3. the dialog gate;
  4. field edits up the responder chain;
  5. `ShortcutPolicy.canHandle`;
  6. `keepsListKeyboard`, whose `defer { giveListKeyboardBack(pane) }` wraps the whole of `performCommand` (2518–2521);
  7. Copy in the Viewer (async, with the page request);
  8. `performWriteCommand`'s first refusal.
- Medium.

As done: `CommandArea` (`Windows/CommandArea.swift`) maps each command to its area in one switch with no `default`, so a command added doesn't build without one;
`performCommand` switches over the area and calls its handler, each switching over its own commands, their cases moved as they were (checked line by line).
- The areas: view and look (71), panes and panels (21), navigation (18), tabs and windows (14, `closePane` among them), items (10), selection and edit (7, Rename and Edit among them), search (5), the app (4, Customize Toolbar among them), the Viewer and the clipboard (4) and the writes (27).
- What runs before and around the switch is untouched: the eight steps above, in their order, in `perform` and at the head of `performCommand`.
- The writes' handler sends Cut, Copy and Paste up the responder chain through `sendEditAction`, a seam tests replace.
  Undo and Redo never reach it while the toolbar is customized: the keys' policy holds them back under the sheet (`locationSheetOpen`), as every command but Cut, Copy, Paste and Select All.
- Tests: `CommandAreaTests` (the writes' area is what `performWriteCommand` takes, but Rename; every area has commands) and `CustomizingToolbarCommandsTests`: under the real Customize Toolbar sheet, ⌘Z waits and undoes nothing, ⌘C goes up the responder chain and leaves the clipboard as it was, and once the sheet ends ⌘C copies.
  It fails with the toolbar gate taken out of step 8, and with the writes' handler sending nothing.

Found in review of 5.1 to 5.4 (Neon and Fable), fixed in a checkpoint of its own; neither found anything that changes what people see:
- A handler's `default: break` let a command given an area but no case in that area's handler build and do nothing, where the one switch had failed the build.
  Each `default:` is an `assertionFailure` naming the command and the handler, and a test reads the window's source and checks that each handler has a case for every command of its area and for no other (it fails with Go ▸ Trash taken out of the navigation handler); running every command for real to find a gap would open windows, sheets and Settings.
- Rename has a case in the selection handler that can't be reached today: `performWriteCommand` always takes it, and while the toolbar is customized `perform` stops it at its gate.
  The case is kept, and the test's comment says so.
- `TabActivity` hears what runs change from its own center only (`object: center`), so a test's center and the app's don't reach each other's lists.

5.5 **`NavigationRequest`.**
`attemptNavigation`'s 13 parameters (6 Bools and 3 optionals used as flags) become a struct:
- path, `history`, `open`, `cause`, `readFailure`, `goToFailure`, `arrivalID`;
- `options: NavigationOptions`, an option set of `keepingSearch`, `quiet`, `keepingSelection`, `reordered`, `restoringView`, `arrives`;
- presets for the combinations its 10 call sites use: `.followDisk`, `.reloadInPlace`, `.comeBack`, `.reorder`.

Its 319 lines split into the first read, the arrival and the failure paths.
Tests call `go(to:)` and `navigate(to:)` 254 times; those signatures stay.
Medium.

As done (`Windows/NavigationRequest.swift`): `attemptNavigation(_ request: NavigationRequest)` takes the struct and options above, each option saying what it keeps;
the presets are `followDisk` (the pane follows the disk or reads its folder again: the startup folder, Home in its place, the folder above one gone), `reloadInPlace` (a pane come back reads its folder where it stands), `reorder` (an order, hidden files, Folders First) and `comeBack(to:)` (a drag's springs undone, a command).
- `navigate(to:)` builds its request from its own parameters, and `go(to:)` and `navigate(to:)` keep their signatures;
  so does `openNearestExistingFolder`, which builds a `followDisk`.
- The body is four functions of the pane, their lines moved as they were (checked line by line): `attemptNavigation` (the first read of a pane not yet read, the question about unsaved edits, the token, the window view's arrival, and the `defer` that ends `isNavigating`, which still wraps all of it), `readToNavigate` (the history moved for Back and Forward, the folder left remembered, the read, the saved spellings taken over, the read again in the view's order; nil when a newer navigation took over), `navigationFailed` (Go To's message, the folder on screen left showing why, or the folder opened with the error) and `arrive` (all the rest).
  What the first read noted for the arrival is a `NavigationRead`.
- A navigation reads, waits and arrives as before: no new hop, the same reads, nothing new per item.
- `NavigationRequestTests` pin each preset's history, options, read failure and cause.

**Speed, before and after (2026-12-17, optimized build with `DEBUG`, base and the last checkpoint run in turn, medians):** nothing slower.
- Three runs each of a scenario over the window's paths (files-3000 opened, ↓ held, Page Down and Up held, size held, Copy of 300 files held and pasted, Back and Forward held 24 times, into and out of a folder, Next Tab held, a search typed) and of `scripts/stalls.sh` in Icons, List and Compact List: the same within base's spread, or flagged only where a block fewer moved a median or the runner's 40 ms settle split a step's time.
- Back into files-3000 alone, 60 a side: drawn 58.1 ms before, 55.8 after; the main thread's busy 106.5 and 105.6; its biggest block 59.2 and 59.8.
- Copy of 300 files held 20 times: busy 300 and 286 ms; Back held: 824 and 802; launch drawn 602 to 659 ms by view, before and after alike.
- The CPU-time tests that reach the window (sidecars, the selection's size, search, what a write leaves) take the same time; one search test that was slower in a run beside its suite took 0.142 to 0.145 s alone, before and after.

**Tests that move:** 11,371 `tab.` references to 245 members in 217 files.
`perform`, `canPerform` and `content` are 39% of them and go through the driver (2.4).
The static seams are already restored by `WindowSeams` (2.5).

## Phase 6: the path type, starting in the write engine (large, critical)

A track of its own: it touches the core modules, not the controllers, so it can run beside Phases 3–5 (one test run at a time still holds).

6.0 **[one-path-type.md](../records/one-path-type.md) is brought up to date** before any code (done on 2026-12-17, counts taken again at `c7356b8e`):
- its counts (1,641 → 2,229 `String` declarations; 647 → 1,444 `DiskPath` references; `NodePath.` 356 → 540);
- `pathsMatchIgnoringEncoding`, which it says is used only for the tree's kept root and is used in 9 places (CommandAvailability, SidebarModel, TabDragDrop ×2, MainWindowController+Writes ×2, MainWindowController+Sidecars, AfterWrite ×2);
- about 15 test file systems, not five;
- its baseline run behind `scripts/with-test-lock.sh`;
- the order below, Operations first, in place of its family order.

Since this plan, `main` (`7f52bc79`) added a CI step, `url-constructors`, that fails on a direct `URL(fileURLWithPath:)` or `NSURL` in Sources, and `CommandAvailability` compares the other pane's paths as `DiskPath`.
The 9 loose matches and the 6 Character-based helpers are unchanged.

**Its three questions go to the owner before 6.E:**
- Do names get a type of their own ([file-name-type.md](file-name-type.md))?
- Does the engine name what it made as the disk spells it?
- Is "no folder" `DiskPath?` or an empty path?

6.A **`DiskPath`'s missing API** (done on 2026-12-17).
- `name`, `parent` and `appending` by bytes, as fast as Operations' own `dirnameOf`/`basenameOf` (`ExecutionPaths.swift:7–37`, kept because "a paste of 100,000 items asks for it at each"), with a `CPUTime.measureThread` guard.
- `ext`, `isRoot`, and a `debugDescription` that shows scalars, so composed and decomposed names print differently.
- The six name helpers that split by Character (`ProgressCardText.leafName`, `InfoPanelModel.parentPath`, `DiskImageNames.lastComponent`, `ApplicationPaths.basename`/`dirname`, `ExplorerTabs.parentDirectoryPath`) are wrong for a name that starts with a combining mark.
  They move to it, each with a test of such a name.
  Each keeps what it returns for "/" today, which is not what `DiskPath` returns:
  - `ProgressCardText.leafName("/")` is `"/"`, where `DiskPath("/").name` is `""`;
  - `InfoPanelModel.parentPath("/")` and `ExplorerTabs.parentDirectoryPath("/")` are `nil`, where `DiskPath("/").parent` is `"/"`.
  So each wraps `DiskPath` with its own answer for the root, tested.
- Small, low risk.
- As done: `dirnameOf`/`basenameOf` call `DiskPath`'s `parent` and `name`, so the bytes are cut in one place.
  `ExplorerTabs.parentDirectoryPath` also keeps taking "" and a path with no leading slash from the top of the disk ("" goes up to "/"), as the toolbar's Up and `pathAndAncestors` rely on it.
  A path with a doubled slash, which no listing gives, now has `NodePath`'s parent in `InfoPanelModel`, `ApplicationPaths` and `ExplorerTabs` (`"/a//b"` is in `"/a/"`, `"//a"` in `"//"`), where they took the doubled slash out.

6.B **The journal's entries become `DiskPath`** (done on 2026-12-17; `WriteJournal.swift:12–85`: `ReplaceJournalEntry`, `PartialFileJournalEntry`, `BatchRenameJournalEntry.Item`, `WriteJournalEntry.hiddenPath`; about 120 uses in StagedPlacement, BatchRenameExecution, WriteRecovery, CopyPasteRecovery, ExecutionFiles and ExecutionMoves).
- The file on disk doesn't change: `JournalJSON` writes `.string` and reading wraps it.
- **The guard this step needs first:** `JournalJSON.value(_:)` (`FileWriteJournal.swift:270–278`) takes `Any` and writes `"null"` for a type it doesn't know.
  A `DiskPath` field passed without `.string` would compile with no warning and write `null` for that path, and recovery would then lose it.
  So before any field changes, `value(_:)` gains a `DiskPath` case, or better, the entries are built from a closed enum of JSON values, so the compiler refuses an unknown type.
- `writesEntriesInTheJournalsFormat` and `writesARenameOfSeveralInTheJournalsFormat` (`FileWriteJournalTests.swift:297`, `:318`) already pin the text.
  They are checked to cover all three kinds of entry.
- A new test reads a frozen journal from today's build (composed, decomposed and astral names, an unknown kind) and checks that recovery acts on it.
- Medium; critical.

6.C **The Undo log and plan become `DiskPath`** (done on 2026-12-17): `UndoStep` and its kin, `Planned*`, `ChangedItem`, `TakenName`, `UndoBatchRenameItem`.
- Undo's 11 `sameText` and 21 `Exact` become `==`.
- The borders are at `UndoQuestion.ChangedItem` (Foundation) and where AppKit shows `UndoHistoryRow`, which is in Operations (`Undo/UndoHistoryRows.swift:6`) and can convert in this step.
- Not saved to disk: kept in memory, with hand-written coding only so the `exec-*` goldens keep their keys, which stay.
- Checked by the `exec-undo` golden, `UndoFuzzTests` at a fixed seed before and after, and `UndoAccentTwins`.
- Medium; critical.
- As done:
  - Neither border carries a path: `UndoQuestion.ChangedItem` holds a name, and `UndoHistoryRow` text. The history's rows take the home folder as `DiskPath`, so AppKit passes `DiskPath.home` where it gave its string.
  - Every comparison converted was by bytes already (`sameText` compares scalars, `NameKeys.Exact` bytes), so none became stricter; the names Undo compares (`listsTwoItems`, a batch item's name, Finder's own files) stay `sameText`, and the place keys that model a disk's folding (`placeKey`, `isInside`) stay loose through `.string`, said in their comments.
  - `PermissionsVisit` and `TagsVisit` key their items by `DiskPath`; the Undo log's own types were equal across two spellings before, and are two steps now (`UndoLogCodingTests`).
  - Found in review: `UndoPlan.isInside` compared its folded keys by `Character`, so an item of a removed folder whose name starts with a combining mark wasn't inside it, and its name-taken question wasn't asked (the item was still numbered, so nothing was lost). It compares by bytes now.
  - Left for 6.D, as they take the file system's closures: the id and stamp helpers in `UndoLog.swift` (`readItemId`, `readFolderId`, `FolderIds`, `readItemRef`, `StampReader`, `readItemStamp`, `stampWithoutId`), and `UndoRunOptions`' `diskHasTrash` and `onStepStart`.
  - 84 lines marked `// path-border`: most where Undo calls the file system (6.D), the others where the engine's other parts make a step from text (6.D, 6.E) or a result reaches AppKit (`TagsWriteRun` and `PermissionsWriteRun` hold the Undo items: two lines).

6.D **Operations' file-system protocols take `DiskPath`** (done on 2026-12-17).
- 40 requirements: 37 methods (Identity 5, Analysis 5, WriteService 20, LocalWrite 4, BatchRename 3), plus `BatchRenameFileSystem`'s three closures that take a path (`readFolder`, `readFlags`, `caseSensitivity`, `BatchRenameExecution.swift:62–66`).
  About 15 test file systems conform to them.
- `IdentityFileSystem.readlink` returns a link's target, which may be relative, so it stays `String`, as one-path-type.md:88 says.
- B's and C's borders go.
- A test file system keyed by `String` would hide twins, so each one is checked holding both spellings through paste, rename, Trash and Undo.
- Large, mechanical; critical.
- As done:
  - `realpath` answers a `DiskPath`, as it is where a path is born, and so does `trash` (the Trash's own answer). The system calls under the native file systems (`NativeFS`, `NativeRemoval`, `NativeArchive`, `NativeItemSize`, `StoppableCopy`, the errors' text) are leaves: they take `.string`, unmarked.
  - Converted with the protocols, as they take the file system's calls: the id and stamp helpers in `UndoLog.swift`, `FolderMetadata`, `removeEmptyFolder` and `PermissionsWrite`'s `read` and `write`. Left for 6.E, as their callers hold text: `isLocked`, `findLockedRefusal`, `folderIsGoneForGood`, `isPathTaken`, `isPackageFolder`, `TrashItem`'s calls, `BatchRenameInspect`'s and `ExecutionContext.getFlags`. `CopyPasteNames.CaseProbingFileSystem` is Foundation's (6.F).
  - The borders of 6.B and 6.C at the file system went (15 are left in `Undo/`: its results and events, Finder's tags, and the paste's `unlockForMove`, `ownExtendedAttributes` and `findLockedRefusal`); the engine's other parts now bridge at each call into the file system, by a `let` naming the path on a line of its own where a function asks several times. 213 lines are marked in `Sources/`, 2 of them in AppKit.
  - The test file systems: the forwarders over the disk and the ones the tests answer for by closure take `DiskPath` and hand their hooks text (the hooks are set in about 400 places); those that keep items by path keep them by `DiskPath` (`PlanDisk`, the two `PathSet…` disks, `LargeFolderFileSystem`, `MockAnalysisFileSystem`'s real paths, `MemoryDisk`'s locked and folder paths). `MockIdentityFileSystem` and `MockWriteServiceFileSystem` were exact already and fold names as APFS does; `MemoryDisk`'s failures stay keyed by the call's text.
  - `TwinsThroughTheWritesTests` holds both spellings on `MockWriteServiceFileSystem`, folding nothing, through a paste, a rename and a Trash, each undone: only the item asked for moves, and Undo puts back only it.

6.E **The rest of Operations**: Execution, Analysis, Policy, BatchRename, WriteService and Coordinator (done on 2026-12-17).
- The last `sameText`, `startsWith` and `Exact(path)` go.
- The borders are where results and events reach AppKit.
- Checked by the `exec` and `analysis` goldens and by the release-only 150,000-file paste and accent parity runs on disk images.
- Large; critical.
- As done:
  - First, the owner's answer that the engine names what it made as the disk spells it (`MadeNames`, in `docs/behavior/file-operations.md`): on APFS as made, on HFS+ decomposed (Foundation's file-system representation, checked on the image to match what HFS+ lists), on FAT32 and exFAT asked of the disk; a name of only ASCII is never looked at, and each folder's kind of disk is read once per write. Measured on a paste of top-level files, with and without it: APFS 3,000 files, 1.30–1.40 s both ways; 300 files on HFS+ 0.20–0.22 s, FAT32 2.5–3.2 s, exFAT 1.27–1.43 s, the same with or without, plain or accented. The pane's own respelling at a write's end (`BrowserPane.nameOnDisk`) goes; drops and the Viewer still call `namedAsOnDisk()`, as they read what another app wrote.
  - The models and the coordinator's API hold `DiskPath`: the review's request, report, nodes and issues, the runtime question, the items, results and events of a paste and of a local write, the rename of several (request, inspection, recovery), `NewFolderCopy`, and every `WriteCoordinator` call that takes a path. `DiskPath` codes as a bare string, so the `exec-*` and `analysis-*` goldens are as they were.
  - The engine's own comparisons: `sameText` 57 → 18, `startsWith` 14 → 6, `NameKeys.Exact` 191 → 78. Those left compare names, ids, link targets and the keys built on purpose (`exactDestinationKey`, `placeKey`, `looseKey`). `dirnameOf`, `basenameOf` and the walk's `joinChildPath` go: `DiskPath`'s `parent`, `name` and `appending` cut the bytes the same way (their tests now test those).
  - Foundation gains `DiskPath.resolved` and `DiskPath` forms of five `Paths` rules (`withoutNestedPaths`, `isInsideTrash`, `isTrashFolder`, `protectedPaths`, `systemLocationRefusal`), which hand the text to the same rules.
  - 143 lines are marked `// path-border` in `Sources/` (213 before): 47 in Operations, where it calls Foundation's text APIs (`WriteEffects`, `ClipboardWrite`'s inputs, `CopyPasteNames`, `FinderTags`, `DatesTaken`, `ImageConverter`, `Links`), tells AppKit's caches (`WriteCaches`, `RecoveryCaches.forgetSizes`, `RemovedItem` and `AddedItem`, which are Foundation's) and where a native leaf hands a name back; 96 in AppKit, where results and events are read and the coordinator is called.
  - Two lookups keyed by `String`, which `==` matched across spellings, are byte-exact now: a paste's cache of which folders' disks have a Trash, and Convert Images' list of the folders it writes into. Both only ask the disk once per spelling: a folder written two ways would be asked twice, never treated as another folder's answer.
  - The type costs nothing measured: a paste of 3,000 files on APFS took 1.05–1.27 s after this step and 1.27–1.53 s before it, plain names or accented, three rounds each.
  - Found in review (Gemini, Fable), each shown by a test first:
    - A rename of several that HFS+ kept as it was (only how an accent is encoded changed) was recorded for Undo from and to the same path; its Undo left it on top of the history for good, and every earlier step behind it. Undo now counts an item that ends at its own name as done.
    - Three folders renamed together, each respelled: the item two levels down kept the middle folder's spelling as asked. Each item now takes the spelling of every folder above it (looked up by the paths as made), and an item that failed but moved is named too.
    - A folder merged into one the disk spells otherwise ("Photos" into "photos"; "café" into an exFAT or FAT32 folder held decomposed) was named, with what went into it, as the paste asked. The disk is asked once for the folder merged into, and the merge goes on under its answer.
    - Foundation decomposes two letters HFS+ keeps whole (U+1B06, U+1109A), so a name with one of them was given a spelling the disk doesn't have. One look at the worked-out spelling keeps the name as made when nothing is there.
    - The tree selected a folder it made by the path asked for, not the write's own; and the pane's ask of the disk for a written path with no row is back, for disks taken at their word (a network share).
    - Round 2, each shown by a test first:
      - The first fix's "done, nothing to redo" counted as "can't be done again", so Redo of the whole unit was lost (a sidecar copy Undo took to the Trash stayed there). That is a flag of its own now, set only where the Trash didn't say where it put an item.
      - HFS+'s look-up proved only that some item had the worked-out spelling: beside an item named U+1B05 U+1B35, a write making U+1B06 (kept whole) was named as that other item, and Undo renamed it. HFS+ is asked now, as exFAT and FAT32 are: a paste of 300 accented names took 0.128–0.140 s against 0.126–0.128 s, the same within the noise. A name with both kinds of letter ("café" and U+1B06) is named as the disk holds it too.
      - The pane asked the disk for every item inside a pasted folder; it asks only for what is in its folder.
      - A rename of several given a path spelled otherwise than HFS+ holds it, to the disk's own spelling, still stuck at Undo: "done in place" compares the name the batch asked for, before it is named as the disk holds it.
    - Round 3: an item put back under its very name, spelled otherwise by HFS+, beside a locked item of the step whose name was its own once both were decomposed, was said to wait for that item; "waits" compares the name the batch asked for too, as "done in place" does, so the two never both hold.
    - Left as they are: the results of the items inside a pasted folder keep the spelling they were made by; a failed paste item's path isn't respelled; FAT's answer is taken only when it is another spelling of the same name, not a case-only one; `mountedInsideMessage`'s "/" (a mount point is never inside "/" there); a rename of several takes its paths as given (`BatchRenameOperation:43`); `pathAsOnDisk`'s case compare and a mount point's own name; New Folder with Selection's sidecar copies making a second `RunMadeNames`; `RunMadeNames` holding its lock across the disk's answer; the pane's ask for a path whose folder is spelled otherwise than the pane's (`BrowserPane.writeEndShown`), which names the item but keeps that folder's spelling.
  - Known limits of the test kits, left as they are: `PathSetFileSystem`, `PathSetWriteFileSystem` and `LargeFolderFileSystem` split and join names as `String`; `PlanDisk.counts` is keyed by `String` and `PlanDisk.readdir` returns whole paths; `MemoryDisk`'s failures are keyed by the call's text.

6.F **Later, each its own plan step:** listing and search, Foundation's models, saved state, the rest of AppKit, then the cleanup and the guards, as one-path-type.md has them.
- As done, step 3, listing and search (2026-12-18):
  - The models (`DirectoryEntry`, `TreeChild`, `DirectorySnapshot`, `EntryMetadata`, `MetadataBatch`, `ItemProperties`, `PathSuggestion`, `FolderChange`, `SearchRequest`, `SearchResultItem`, `SearchUpdate.foldersListedWhole`, `SearchResultRename`), `ExplorerFileSystem` (13 requirements; `realpath` answers a `DiskPath`), `DirectoryService`, `ResponseCache`'s keys and calls, `TrashFolders`' listing rules, the folder watch's dependencies and the search walk hold `DiskPath`;
    `relativeParentPath` and what was typed into a path suggestion stay text.
  - In AppKit, the rows stop converting: the content pane's reads of details, tags and search values, the changes a read was told of, the clipboard's marks and the drop target per row, the search session's root, `SearchAfterWrite` and the folders whose sidecars a search pairs.
    `PathReadCache`, `DirectoryListingDiff` and `SearchRefinementItem` in Foundation take `DiskPath` with them;
    `ClipboardMarks` gains `DiskPath` lookups beside its text ones.
  - `SearchResults.relative` cuts at the slash's byte:
    a name that starts with a combining mark was glued to the slash before it.
  - Four matches of a row against text that were loose stay loose, behind `// path-border` (the path bar's selected result, the size column's folder in a menu, a rename refused after its folder was left, Rename of one item not listed), and so do the two that fall back to another spelling by design;
    step 6 decides each with a test of both spellings.
  - 328 lines are marked `// path-border` (143 before): the new ones are where listing meets Foundation's selection, clipboard, tree and icon models and AppKit's panes, windows, drags and Viewer, for steps 4 to 6.
- As done, steps 4 and 5, Foundation's models and saved state, one part (2026-12-18):
  - The clipboard (`ClipboardPick`, `CopyPasteClipboard`'s lists, its summary, menu and system clipboard link), `WriteEffects`' items, `ContextMenuRules`' world and subjects, `ContentSelection`, `DragSelection`, `CommandAvailability`'s entries and `OpenItems`' plans hold `DiskPath`;
    so do the tree (`TreeItemID`'s payloads, its raw text form unchanged; `TreeNodeState`, `SidebarLocation`, `SidebarVolume`, `TreePaths`, `TreeTidy`, `Favorites`, `SidebarKeyboard`, `TreeFilter`), places and ranking (`Place`, `VisitedFolder`, the History and Go menus), `NavigationHistory`, `FolderViewMemory`, the Go To box's rows and `BatchRenameItem`.
  - Saved state: `SavedPath`, `NullEncodedPath` and `SavedPathIfAny` are gone; the fields are `DiskPath`, `@NullEncoded DiskPath?` or `DiskPath?`, written as before (the byte-identical test is kept), and `folder-views.json` keeps its order rule.
    `PreferenceKey.ofPath` is gone: `.of` compares by bytes.
    Favorites, open tabs and panes, `AppPreferences`' paths, folder views, tab views, `ApplicationSelection` and `OpenWithApplication` hold `DiskPath`.
  - Left as text for step 6: the write caches' items and `WriteEffects`' folder-size matchers (they feed folder sizes), the Viewer's lead, `BatchRenameTarget`, the tab and pane snapshots and the panes' own paths.
  - Matches that were loose stay loose by their text, behind `// path-border`: the tree's Open replacing the folder on screen, a favorite's or link's row kept when its folder is read again, the Trash's path in the context menu, Info and permissions, a disk's name for Eject, a tab view's folder in its sheet, the default app in Settings, and Automation's "N more" row.
    Made by bytes, with both sides from the same place: `NavigationHistory`'s `==` (a spring-loaded drag putting the tab back), `TreeNodeState`'s (whether the tree changed), and `GoToBoxState`'s and `TabViewDraft`'s (used by tests only).
    The reviews found more made by bytes the same way, each with both sides from one place: `ExplorerWriteSession`'s `selectionChangedSinceWriteStarted`, `ContextMenuCoordinator`'s folders and archives, `CommandAvailabilityContext`'s memo, the second pane's path in `ExplorerTabs` (around line 409), `SidebarVolume`'s, `ApplicationSelection`'s and `OpenWithApplication`'s `==`, and the other synthesized `==`s, which only tell whether something changed (`CommandEntry`, `Place`, `GoToRow`, `SidebarLocation`, `SidebarOpen`, `SidebarMenuTarget`, `ClipboardItem`, `PaneState`, `TreePresentationItem`).
    A pane's one history step matched against the folder it started on stays loose by its text (`BrowserPane`), for step 6 to decide with a test of both spellings.
  - 726 lines are marked `// path-border` (328 before): Foundation's models now meet AppKit's panes, windows, sidebar, dialogs and menus, which step 6 converts.
- As done, step 6, BrowseyAppKit's remainder (2026-12-18):
  - Panes and windows: `BrowserPane.folderPath` is a `DiskPath`, `shownFolderPath` a `DiskPath?` (nil for no folder, never `DiskPath("")`); the tab and pane snapshots, `TabLabel`, `PathMove`, `StartupTab`, launch, window opening and channels, `FolderWatches`' API, `FolderVisitTracker`, tab labels and titles hold `DiskPath`.
  - Folder sizes end to end, from the jobs and their cache to the window's sizes, the status line and the Size column.
  - Writes: the write session and its ends, `AfterWrite`, `WindowWriteActions`, the paste and drag flows, the clipboard, batch rename's targets and sidecars, Convert Images; the Go To, Move To and Extract To boxes (typed text stays text until `asOnDisk()` respells it), the context menus and their Foundation rules, Quick Look, the tags and permissions popovers.
  - The content pane's folder (`DiskPath?`), the Viewer (its files, strip, pictures, Compare, several shown, text document, web preview, tracking, Show Original), the Info panel (its target, reads, loads, model and keys), search (its root and scopes, nil for none), settings, the sidebar's targets, the toolbar, Activity's disk images, the path bar (`PathBarModel`, nil for no folder) and Use as Tree Root.
  - The loose matches are decided (one-path-type.md, "Deliberately loose comparisons"): most are by bytes; Eject's disk name, the tree's kept root, the unmount notice's /Volumes folder and Copy Contents' look stay loose with their comments.
    A test holds both spellings for: saved spellings taken over (composed, decomposed, part by part, in a home named otherwise, and in a window by a favorite's row), a favorite's row kept on ⌘R, saved tabs under home, the Trash refused, the unmount notice, the clipboard's reveal, Open in Other Pane and Copy and Move to the other pane between twins, a restored Viewer file (both ways, a twin that went, a link, and a file chosen while the disk is asked), the write-end selection and New Folder with Selection's folder, Info's shared folder and its measured home, launch and saved paths by their first byte; a rename refused after its folder's twin was opened, Rename of a row not listed, the path bar's result and its folder menu's tick, the Size column's folder, the tab-view sheet's folder, New Folder's name field, Paste as File's folder on screen and its toast, the sidecars' panes, the snapshot's favorite, a window started from a saved tab on its favorite, the Info panel's preview and Original link, Convert Images' remembered folder, and Copy and Move to the other pane on FAT and exFAT (the release disk-image suites).
    None for two, as none can tell them apart: the drag's sidecars, as they are then looked up by each picture's bytes, so a loose match of its folder only added a lookup that missed; and the Info panel's paint key, which is private and whose one effect, a hold of up to 0.1 s between two items that look alike, can't be seen in the panel. New Folder's name field is tested as the write's end asks the pane (`renamePendingFolder`), as no write can be held between its end and the pane's read.
    The look through what is saved for another spelling of a folder listed is one lookup a saved path, by the text of the folder and those above it (500 visits, 50 Move To folders, 200 views and 30 favorites: 0.5 ms in a debug build, 3.1 ms before), and only for a folder with an accent or in a home named otherwise.
    Two tests that held the old loose answer (New Folder with Selection's folder and the write-end selection, with the folder on screen spelled otherwise than the items') now hold that two spellings are two folders.
  - Byte-level checks where text was read by `Character`: `DiskPath.isAbsolute`, used by Go To's typed paths, launch paths, saved Viewer paths and Convert Images' saved folder; `AfterWrite.isAtOrInside` reads the bytes in place.
  - Left as text, at a FileSystem call step 7 converts: Eject's plan, the preview facts' reader, the thumbnail store, `IconEntry`, the templates watch.
    The sidebar's "no folder" (`SidebarModel.currentPath == ""`) goes to step 7's AppKit half, as it meets `TreePaths.same`, which step 7 deletes.
  - 212 lines are marked `// path-border` (726 before): Foundation 1, FileSystem 19, Operations 27, AppKit 165, nearly all AppKit's at a FileSystem call.
- As done, step 7, the cleanup (2026-12-18): every whole path in `Sources/` is a `DiskPath`, but for the text kept on purpose with its reason (typed or shown text, relative paths, leaves, the app's own files); no `// path-border` line, alias or byte-compare helper is left (one-path-type.md, step 7).
The 9 loose matches are where its "reverse hazard" (a forgiving comparison made strict) is most likely to show.
`JSString.equals` (83 uses) becomes `DiskPath ==` only where it compares paths.
About 10 compare other things and stay: timestamps (`ExplorerWriteSession.swift:331`, `:339`; `CopyPasteClipboard.swift:48`; `ClipboardMarks.swift:94`, `:107`), window ids (`AppState.swift:159`), names (`Places.swift:258`) and shortcuts (`ShortcutCommands.swift:303–308`).
Its whitespace, `toFixed` and `lowercased` stay, as goldens pin them.

**Checks every step:** `git diff --stat Tests/Golden` empty; the fuzz tests at a fixed seed before and after; the accent twin suites; a full `scripts/ci.sh`; `BROWSEY_RELEASE_TESTS=1` for D and E.

## Order and what can run side by side

```
Phase 0 ──► Phase 1 (docs) ───────────────────────────────────────────────────────►
        └─► 4.1 (rename) ──► 2.1–2.4 (clock, settled, driver) ──► 3.0 … 3.9 ──► 3.8 ──► 5.3, 5.4
                                                              └─► 4.2 … 4.6 ──► 4.6 ──┘
                                                              └─► 5.1, 5.2, 5.5
        └─► 6.0, 6.A, 6.B ──► 2.5, 2.7 (Operations tests) ──► 6.C … 6.E ──────────►
```

- **Phase 1** touches only docs, and runs beside everything.
- **4.1 (the rename) goes first among the code steps**: 2.2 edits the Viewer's files (`MainWindowController+Viewer*.swift`, `ViewerImageView`, `PictureSlot`, `PictureWhole`, `ViewerController`), which the rename moves.
  It is one mechanical commit; doing it before 2.2 saves a rebase of every later step.
- **2.1 to 2.4 come before any split**: before 3.0 and 4.2, not only 3.4 and 4.3.
  2.3 and 2.4 edit async workers and 100–120 tests that the splits also change.
- **Phases 3 and 4** can run beside each other, except their steps that touch `MainWindowController.swift` (3.8's `wireContent`, 4.6's `makeViewer`), which run one at a time.
- **Phase 6** shares the Operations tests with 2.5 (the 12 Undo suites marked `.serialized`) and 2.7 (new Operations tests).
  So these go in a set order: 6.0 to 6.B, then 2.5 and 2.7, then 6.C to 6.E.
  6.A and 6.B touch Journal and Foundation only, and can start at once.

## Benefits, complexity and risk

| Phase | What it gives the code | What it gives people who use the app | Size | Risk | Main risk and its guard |
|---|---|---|---|---|---|
| 0 | Debt that is owed is written down; splits stop chasing a moving target | Nothing direct | Small | None | — |
| 1 | About 6,400 words before an ordinary change, from 11,460 ([lighter-docs.md](lighter-docs.md)); no copies to drift; fewer process-only commits | Indirect: more of each change spent on the app | Large (docs only) | Low | Losing a rule in the cut: each rule's new home is checked against the old text, and a dry run of `/change` is compared with the old docs |
| 2 | Refactors no longer break hundreds of tests; about 150 fixed waits go; one clock and one test clock in place of 6 and 9 | Indirect: shorter runs, fewer stalls, so fixes land sooner | Large | Low | A wait made too short hides a fault: `settled()` waits on real signals and `drainMainQueue`, never a shorter time |
| 3 | `ContentPaneController` about 2,000 lines; filter and reads testable alone; one typed reset path instead of hand-written ones at many sites | Fewer regressions in the filter, the dates and the ratings, the most-changed feature area; a second listener for details and tags is possible | Large (10 steps) | Medium | A reset missed or a callback's timing changed: 3.0's characterization tests first and a typed reason; the Info panel's one notice kept (3.7); full CI each step; goldens unchanged; forwards keep tests compiling |
| 4 | The Viewer by kind of file; file tracking shared by every kind; the one part that writes files isolated; Follow and page requests as types | Fewer regressions in the Viewer, a quarter of recent commits and the most fix commits; the unsaved-edits flow easier to keep right | Large (7 steps) | Medium; 4.3b critical | An edit lost or the wrong file written: tracking split from the document first (4.3a), the load generation and the mid-save rename hook kept, `ViewerSaveWindowTests` plus new rename-during-save tests and a QA pass; persisted keys and identifiers kept |
| 5 | Helpers on protocols (about 25 members, not narrow); commands by area with the compiler still checking every case; navigation by value | Indirect: features that touch commands and navigation take less code | Large | Medium | A command lost, especially native edits while the toolbar is customized: no `default:`, the 27 write commands kept as an area, a test of ⌘Z and ⌘C while customizing; the order before the switch kept as written |
| 6 | One path type in the write engine; about 243 hand-written exact comparisons become `==`; loose matches can't grow unseen | Direct but rare: names that start with a combining mark get the right parent and name (6 helpers); fewer chances of acting on an accent twin | Large (5 steps here) | Medium to high; critical | A path written as `null` in the journal: `JournalJSON` made to refuse unknown types before 6.B; byte-exact equality changing a forgiving comparison: the reverse-hazard rule, twin suites, fuzz tests, frozen-journal test, release-only disk-image runs |

**Most of the benefit to users is indirect**: fewer regressions in the areas that change most, and features that cost less to add.
The direct ones are small and rare: the Character-based helpers (6.A), the 9 loose matches (6.F), and the single-slot callbacks (3.8).

**What is left out on purpose:** a file-size lint (budgets are not used here, and the splits do the work); removing features (the product review's suggestions stay the owner's separate choice); splitting BrowseyFoundation into more modules (only if build times hurt); the sidebar, dialogs and drag tracking work already in `tech-debt.md`.
