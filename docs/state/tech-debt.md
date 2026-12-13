# Engineering work left for later

Changes to how the app is built that were weighed and left, each with why, so the findings are not made again.
None changes what people see.
Not to be done without a plan of its own;
what may simply be taken up when a fix touches it says so.
Open faults are in [known-issues.md](known-issues.md).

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

- **One write slot instead of two kept in step by a polling loop, and the early-event buffers.**
  Sound today;
  the order of "operation ended" against "next write may start" is delicate.
  When stalls were measured, the paste's `usleep(50)` loop at its end and the progress hop to the main queue (about 1 µs an event) were left with it.
- **File ids of 2^53 or more treated as unknown.**
  Needs a check on a FAT disk of which ids are really shared.

## Lists

- **Items added or removed shown in place while grouped, and a change of order.**
  Since 2026-11-28 items that come and go while the others keep their order are put in and taken out in place in the List, the Icons view and the Compact List (`ListChange`, up to 200 at a time), and a change to an item's details draws only its row.
  Grouped, in the Previews view, with a rename under way or for a new order, every row is still drawn again (the scroll and the selection kept, each preview checked again): drawing every row held the main thread 26 to 60 ms in a folder of 3,000 items (median, by view; 76 ms at worst, 2026-11-22), about 200 ms in the packed views of 10,000.
  Groups need their headers moved with the items, and the List's rows aren't its entries there.

- **The window's commands worked out over the whole selection at every change of it.**
  The menu bar, the toolbar's buttons and the status line each build what the command rules read (`commandContext`, a few passes over the selection and the list) at each change, and the lead moving counts as one.
  Measured on 2026-12-05 in an optimized build, a folder of 5,000 pictures in the Viewer view: a step of the lead costs about 33 ms of the main thread with all 5,000 selected and about 20 ms with 500, against about 19 ms for a step of one file alone, as before Several; the rules' answers are kept while what they read stays the same (`CommandAvailabilityMemo`), which took the 5,000 from about 105 ms.
  Building the context once per change for all who read it, and the status line's sums only where the selection's items change, is the rest.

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

## Appearance

- **Increase Contrast for the app's own colors** (the owner, 2026-12-07: later, not declined).
  System controls and colors follow it already; the app's own palette (borders, secondary text, the surfaces it draws itself) is chosen by light or dark alone (`WindowMetrics.appearance(of:)`), so with Increase Contrast on they keep their usual contrast.
  Reduce Transparency needs nothing: the glass and the materials are the system's, which it makes opaque.

## Tests

- **The six in-memory file systems in the tests.**
  Moving them onto real temporary folders is about 1,900 lines of test changes, with medium confidence.
  The file-system protocols' members are all required, so every test double implements them all.
- **Test folder and suite names that no longer match their contents, and duplicate tests of the same behavior.**
- **157 fixed sleeps right before a check, most of them that nothing more happened** (counted 2026-12-13: a line in `Tests/` that is a `Task.sleep`, `Thread.sleep` or `usleep` on its own, not a polling loop, whose next line that isn't blank is an `#expect`;
  the same count gives 116 on 2026-12-07, which this entry gave as 119, and 139 before that day).
  Where the work waited for is all counted (a picture loader with nothing to do, a read that says it came back), the check now waits for that and then for the main queue to run what was queued on it (`drainMainQueue` in the test support), in no fixed time: 22 so far.
  Of the 119 counted on 2026-12-07, what is left needs a seam of its own: 45 wait out the viewer's own timers (a picture's rest, the settle after a zoom or a move, Scores' and Live Text's rests), which a clock given to the viewer would replace; 48 give a read on another thread (a folder's listing, the tree, Info, search, a write's end) time to come back, its answer taken or dropped where no count says it has; 12 are the text viewer's and 5 the tests of real windows'; 9 are about time itself (a thread's time budget, a clock that must move, a stall told by its length, a tool that must not start).
  The 43 added since: 15 hold a text viewer's save or wait out its watch's late events; 14 give a read on another thread or a preview's request time to come back; 5 give the system clipboard's look time; 5 are a picture loader's, 2 of which now wait for its `workCount` and the other 3 can too; 3 wait out the viewer's menus and the filmstrip; 1 a closed Move To box's check.
- **The goldens that depend on the machine** (`kind-strings.json`, `folder-size-trees.json`, `search-sort.json`);
  **tests that depend on installed apps, the system appearance or the keyboard layout.**
  A larger piece of work with little payoff per test.
- **The size of the screenshots in `docs/screenshots`** (about 8 MB).

## Optimizations weighed and not made

Each was measured or weighed, and left as it is for the reason beside it.
Looked at again only when the reason stops holding.

- **The owner of a search (`owner:`) is asked on the main thread as the search is read.**
  Asked in the background, a name not answered yet would have to be taken as a user, and Return would search for it instead of saying it can't be read;
  only a Mac joined to a company's directory waits for it, once a name.
- **The state store holds its lock while it makes each file's text and writes it.**
  A save of the real files takes about 1 to 3 ms, at most twice a minute, and writing outside the lock would need a queue of its own, a count so an older write can't land after a newer one, and quit waiting for a write under way: more to go wrong than the milliseconds it would spare.
  Looked at again only if `scripts/stalls.sh` shows the main thread waiting on that lock.
- **A click on a folded row's trail in the folder tree looks once on the disk, as it is pressed**, for the folder it opens, and for its parent when that folder is gone.
  The selection lands with the click, and the folder opened next is read on the same disk at once anyway, so a disk that doesn't answer holds the window there whatever this look does.
- **A paste looks at the destination for every item, inside a folder that has no conflict too.**
  Skipping the look inside a folder copied whole, where nothing can be in the way, was measured at 50 to 60 ms saved for 100,000 files on APFS, against a change to the code that decides what conflicts.
  Looked at again only if a measurement on an SMB share shows a real slowdown.
- **Undo looks for what it must ask twice, as it starts and again just before it acts.**
  The second look is what refuses to number a name taken in between;
  skipping it when the first found nothing would turn an Undo refused whole into one done in part, for a speed not measured.
- **Convert Images converts four pictures at once (two for AVIF).**
  Eight at once, measured on an idle Mac with eight 45 MP photos, took half the time of four for JPEG (0.48 s against 0.95 s, about the same memory) and gained nothing for HEIC (0.77 s against 0.70 s, 260 MB more).
- **A shared sidecar's intent on the clipboard is settled from the pane that shows its folder.**
  Keeping each sidecar's pictures on the clipboard would settle it there too, at the cost of a field on every item kept and saved.
- **A picture in the previews' disk cache waits its turn among those made four at once, as one made anew does.**
  A lane of their own would show the kept half of a folder part kept in about 20 ms rather than 0.05 to 1 s (measured on 24 MP JPEGs, HEICs and PNGs), but the screen would be whole no sooner, and the lane would have to keep everything the queue does (stopping, reading ahead, aliases, a file changed since).
- **The Viewer's first Space isn't made ahead.**
  Making it ahead was tried and taken out: less machinery for the first Space's 130 ms.
- **The Viewer makes only the file shown whole, not the next one ahead.**
  Making the next whole too (the two next from 32 GB) rendered each RAW again as it became the next (0.2 to 0.65 s, 1 to 3.4 GB at its peak, holding the one turn RAWs are rendered in), for a step zoomed in that lands sharp rather than sharp about 0.3 s later.
- **Markdown's Source or Preview is kept by the pane only**, not by a folder's view or a tab view: the pane already remembers it, and the options sheets would grow for a case that may not come up (a code folder opening HTML and JSON as source while a notes folder opens Markdown as its Preview).
- **A spreadsheet's sheet isn't loaded again as it opens**, which made every spreadsheet load twice, and ⌘C over a spreadsheet with nothing selected copies the file rather than nothing.
- **The filmstrip's pictures are Quick Look's at every size**: ImageIO, measured on 2,000 RAWs of 50 MP at 160 points, was no clear gain in the strip's fill time, with a late frame in each scroll and four times the memory a picture.
  A strip larger than 128 points is to be measured with care first.
  Both are in [records/filmstrip-pictures/README.md](../records/filmstrip-pictures/README.md).
