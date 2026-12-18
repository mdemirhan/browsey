# Engineering work left for later

Changes to how the app is built that were weighed and left, each with why, so the findings are not made again.
None changes what people see.
Not to be done without a plan of its own;
what may simply be taken up when a fix touches it says so.
Open faults are in [known-issues.md](known-issues.md).

## The code's shape

Measured on 2026-12-16; the work for each is planned in [plans/maintainability.md](../plans/maintainability.md).

- **Three controllers are too large to change safely, and their splits are planned.**
  - `ContentPaneController.swift` is about 4,900 lines in one file, with `show` 324 lines long (Phase 3).
  - `ViewerController.swift` is about 3,800 lines, and about 2,700 more lines of Viewer code are in `MainWindowController+Viewer*.swift` (Phase 4).
  - `MainWindowController` is about 12,000 lines across 28 files, whose extensions share its state, so they are not seams (Phase 5).
- **A few test kits still cut paths as text.**
  Every whole path in `Sources/` is a `DiskPath`, but for about 110 `String` declarations kept on purpose: typed or shown text, relative paths, leaves at a system call, the app's own files ([records/one-path-type.md](../records/one-path-type.md)).
  Three comparisons stay loose by design, each with its comment (`NameKeys.pathsMatchIgnoringEncoding`: the tree's kept root, `ExplorerWindows.mountedSpelling`, `Volume.isMounted(at:)`).
  The stand-ins of `BrowseyOperationsTests` give their hooks `DiskPath`; the path-set disks still split and join names as text, and many recorders keep a path's text to compare with a literal.
  An unknown home folder is still an empty path, not `nil`, in places (`InfoPanelContent`, `InfoPreview`, `GoToBoxState`, `GoToFolderBox`, `BatchRenamePreviewView`, the Trash in `Places`).
- **Six timer abstractions, and eight test clocks.**
  One each in Foundation, FileSystem, Operations and AppKit, and more;
  the three test clocks of `TimerScheduling` are one `TestTimers` in `BrowseyTestSupport`, and the seven others (for `StateTimer`, `FolderWatchScheduler`, the coordinator's clock and others) are to sit on it when their files are next touched (Phase 2).
- **`JSString` and `NodePath` are named after the port they came from.**
  Phase 6 replaces `JSString.equals` (83 uses) with `DiskPath ==` where it compares paths.
- **Thread safety by an `NSLock` beside a `nonisolated(unsafe) static var`.**
  The core modules (Foundation, FileSystem, Operations) have 43 `@unchecked Sendable` and 17 `nonisolated(unsafe)`.
  A file moves to `Mutex` when a change touches it.
- **Three files of BrowseyFileSystem draw**: `SystemPickers`, `FileDrag` and `LinkBadge` import AppKit, though the module reads the disk and windows belong to BrowseyAppKit.

## AppKit in place of the app's own

- **The sidebar as a real source-list outline** (about 1,000 lines): a redesign with every sidebar interaction test redone.
- **The in-window dialog framework replaced by `NSAlert` and sheets.**
  High risk;
  about 3,800 lines of tests drive it.
  The cheap part is done: alerts and sheets share one base for their panel, footer, button row and Tab order, and use the system's checkboxes and pop-up buttons.
- **The clipboard popover as an `NSTableView`;
  the path bar as `NSPathControl`.**
  Worth doing once the system controls elsewhere show how they sit;
  not specified yet.
- **Menu enablement by `validateMenuItem` instead of pushed state.**
  The cheap part is done: the menu bar is updated in place, not rebuilt.
- **Drag tracking by AppKit's callbacks** (`draggingEnded`, the system's spring-loading) instead of timers.
  Needs hand tests of drags from other apps first.

## The write engine

- **One write slot instead of two, and the early-event buffers.**
  Sound today;
  the order of "operation ended" against "next write may start" is delicate.
  The write service releases its slot before emitting its terminal event, leaving only the early-event buffers and the progress hop to the main queue (about 1 µs an event).
- **File ids of 2^53 or more treated as unknown.**
  Needs a check on a FAT disk of which ids are really shared.

## Lists

- **Items added or removed shown in place while grouped, and a change of order.**
  Since 2026-11-28 items that come and go while the others keep their order are put in and taken out in place in the List, the Icons view and the Compact List (`ListChange`, up to 200 at a time), and a change to an item's details draws only its row.
  Grouped, in the Previews view, with a rename under way or for a new order, every row is still drawn again (the scroll and the selection kept, each preview checked again): drawing every row held the main thread 26 to 60 ms in a folder of 3,000 items (median, by view; 76 ms at worst, 2026-11-22), about 200 ms in the packed views of 10,000.
  Groups need their headers moved with the items, and the List's rows aren't its entries there.

## Small things left as they are

- **The response cache's 3-second lifetime, the hand-written app-state writer, the visited-folders ranking constants, the path bar's 250 ms single-click delay, matching AppKit's private views by class name.**
  The response cache never merged identical requests in flight: two listings of one folder asked at once both read it.
- **The app log file.**
  Nothing in the app reads it;
  keep it if people are asked to send it.
- **Small helpers that are similar but not identical** (parent path, leaf name, trimming with different whitespace sets, exact path equality, key codes, "hold until released" test gates, the review-resolve-execute test harness, three seeded generators in tests).
  Take one only when a bug fix touches it.
  The identical copies were merged;
  these differ and stay apart: the drag rules' volume root (it counts UTF-16 units), the disk-image name trim and the application path trim (different whitespace sets), and `Date.epochMilliseconds`, which rounds in BrowseyFoundation and rounds down in BrowseyFileSystem.

- **The previews' requests, as left by the preview-requests work** ([the record](../records/preview-requests-and-shapes/README.md), "Left"):
  the Viewer's opening and its filmstrip each check the same small icons once (sharing a listing would need a handoff between them);
  the strip checks twice on a Refresh in the Viewer, the controller's own check covering a strip shown later;
  a check begun again while a file keeps changing during slow reads adds to a chain of requests as long as the request lasts;
  the strip may ask for its first places before it is centred on a step taken before its first layout, its layout asking for the right ones;
  `columnsChanged` makes items before the view goes back where it was, which take their requests back as they leave.
  Take one up when a change touches it.

## Faults found in the code that people don't see

- **A tab added unread with the Info panel open asks for its item.**
  Merge All Windows and the tabs brought back at launch wait unread until they are shown;
  with the Info panel open, each still asks the disk for its folder's details as it is added.
- **A state file that can't be written as JSON** logs the failure again at every later save (`AppStateStore`).
- **Each key press in the sidebar builds the tree's rows again** (`SidebarModel.keyContext`).
- **In the code**: `Metrics` has members only its tests read;
  `WriteOperationOutcome`/`WriteOperationProgress` might give way to `WriteOperationEvent`;
  `SidebarIcons.symbol` and `drawFavorite` repeat `SymbolGlyph`, but draw a translucent color differently.

- **Folder sizes: small faults left when reuse was built** ([records/folder-sizes.md](../records/folder-sizes.md), "Left open").
  A folder corrected by a measurement again holds sizes of two measurements, so measuring the same folder inside a second time forgets the folders above rather than correcting them;
  a reused size's `partial` marks stay above it until a size is asked for (nothing shows `partial` yet);
  two jobs, two full walks, for one folder when a window starts it from within a promoted walk's end;
  tagging a "._" disk's own top folder checks `/Volumes`, and a tag on a link to an item on such a disk checks the link's folder;
  `FolderSizeJobs.stopAll` leaves a preempted active job queued.
  Take one up when a change touches it.
- **A tab dragged onto another window's tab bar leaves the tab it covers measuring** until switched to (`replaceTabs` doesn't send the covered tab to the back);
  a walk in a back tab gives way to the front one, so it costs a walk, not a wait.
- **A window view's window is kept alive after it closes** by its `readyToShow` closure, and `forgetsSecondPane` isn't in the keys' order ([records/window-view-own-tabs.md](../records/window-view-own-tabs.md)).
- **The file operations review's low findings left in the code** ([records/file-operations-review.md](../records/file-operations-review.md)):
  a hidden staging name is budgeted in UTF-8 bytes, so a name of letters that decompose into more UTF-16 units than they take bytes can pass HFS+'s limit, which counts decomposed units (L9);
  an unreadable journal is set aside as `.unreadable-<ms>` without a word to anyone (L10);
  Replace Text recomposes the untouched part of a name, which byte-comparing tools see (`BatchRename.replaceText` works on the NFC form, L14);
  inline rename drops a change that is only the accent's encoding, as `InlineRenameRules.decide` compares with `==` (L15);
  a staging folder is made before its journal entry, so a crash between leaves an empty hidden folder (`reserveStagingFolder` then `journal.add`, L17).
- **Opening any text file in the Viewer logs "This NSLayoutConstraint is being configured with a constant that exceeds internal limits"** (seen 2026-12-12, and before that day's changes);
  harmless so far, its source not found.

## Appearance

- **Increase Contrast for the app's own colors** (later, not declined).
  System controls and colors follow it already; the app's own palette (borders, secondary text, the surfaces it draws itself) is chosen by light or dark alone (`WindowMetrics.appearance(of:)`), so with Increase Contrast on they keep their usual contrast.
  Reduce Transparency needs nothing: the glass and the materials are the system's, which it makes opaque.

## Tests

- **The six in-memory file systems in the tests.**
  Moving them onto real temporary folders is about 1,900 lines of test changes, with medium confidence.
  The file-system protocols' members are all required, so every test double implements them all.
- **Test folder and suite names that no longer match their contents, and duplicate tests of the same behavior.**
- **32 fixed sleeps right before a check** (enforced by `scripts/lib/test-sleeps.sh` and `scripts/lib/test-sleeps-allowed.txt` across 25 test files so the count can only go down; counted as a standalone `Task.sleep`, `Thread.sleep`, or `usleep` whose next non-blank, non-comment line is `#expect`).
  What remains are genuine wall-clock, OS-daemon, real-window GUI, or external-process waits (`ThreadTimeBudgetTests`, `BlockingWorkTests`, `StoppableCopyTests`, `HdiutilProcessTests`, `NativeFolderSizeTests`, `DecodeGateTests`, `ToolbarStateGUITests`, `OpenKeyRepeatTests`, `FolderWatchPauseGUITests`, `NativeWindowsTests`, `ViewerPreviewsWindowTests`, `SystemMenuTests`, and small single-sleep negative checks).
- **Tests the saved views' plan listed that were never written** ([records/tab-and-window-views.md](../records/tab-and-window-views.md), "Not done").
  A fuzz test of random steps (a tab view applied, folders gone to and back, search, Refresh, a folder view saved or removed, Duplicate Pane), each checking that every setting shown has the one source `PaneViewResolution` gives;
  tests of real windows for the Tab View and Window View sheets (their height with each view, 1 and 25 tabs), the Views window's panes, and ⌥⌘1 and ⌃⌘1 pressed;
  windowless tests of a held tab beeping, the gone-folder notice, and Back after a tab view's folders in two panes.
- **The goldens that depend on the machine** (`kind-strings.json`, `folder-size-trees.json`, `search-sort.json`);
  **tests that depend on installed apps, the system appearance or the keyboard layout.**
  A larger piece of work with little payoff per test.
- **The size of the screenshots in `docs/screenshots`** (about 8 MB).
- **One menu test may depend on the tests before it** (`TemplatesInWindowTests.saveAsTemplateRunsWhereverItsItemIsOn` behaves the same way): `CommandRoutesTests`' check that the menu reads the window it is asked about was seen to fail when all of BrowseyAppKitTests ran in one process (the menu falls back to the window in front).
  `scripts/ci.sh` runs it in its own group, where it passes;
  it hasn't been tried in one process since the tests were regrouped.

## Speed left unmeasured

- **`scripts/frame-times.sh` doesn't measure the smallest sizes.**
  It scrolls each view at its default size and its largest;
  the smallest (32 pt icons, 160 pt columns) in a window as large as the screen, where scrolling stutters most, is what [process/code.md](../process/code.md) ("Speed is measured on demand, in the worst cases") asks of it, and is left from phase 3 of [records/performance.md](../records/performance.md).
  Until then `scripts/stalls.sh` covers those sizes for opening, going back in and filtering, not frame by frame.
- **What reading XMP costs on a network share, and while another app rewrites a sidecar, was never timed.**
  The culling work measured folders with sidecars on the startup disk only ([records/photo-culling-speed.md](../records/photo-culling-speed.md), "Not measured").
- **One face-quality request took 465 ms once** (`VNDetectFaceCaptureQualityRequest`, a 24 MP JPEG with many faces), against 2 to 5 ms every other time;
  nothing says it was looked into ([records/viewer-focus-and-scores.md](../records/viewer-focus-and-scores.md)).

## Optimizations weighed and not made

Each measured or weighed and left, with its reason: [records/optimizations-not-made.md](../records/optimizations-not-made.md).
