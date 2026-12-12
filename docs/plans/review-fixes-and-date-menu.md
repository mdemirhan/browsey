# Review fixes and the Date menu rebuilt (2026-12-12)

The fixes agreed by three reviewers (Claude Opus 5.5, Gemini 4 Neon High, GPT 6.3 Astra High) of the ten commits from `0d3e0737` to `7cd09d92`, and the Date menu as the owner settled it the same day.
Numbers (#1, #31, F1) are the review's.

What the owner asked of the work, which holds for every part:

- No hacks and no shortcuts; nothing fragile in the code, the tests, the design or the logic.
- Good tests and scenarios for every part.
- No loss of speed. Anything that would cost speed, or a hard constraint, or much work for little gain, is asked about first.
- The UI smooth, consistent and elegant; every UI change seen laid out right by hand at least once.
- Once built, tested and reviewed, every scenario tried by hand, in depth: long navigations, state, items moving.
- Then landed on `main`, and the app updated.

## A. Small fixes, each independent

### A1. Clipboard
- **#1.** A child left off because it was inside a folder on the clipboard is reported as left off for that reason only while that folder is still on it. When Use These replaced the folder, the child is reported as left off, without the folder named (`ClipboardAdd.swift`, `report.insideListed`), and it is not added: adding it would need the clash check run again.
- **#2.** When an absorption falls through and the child already on the clipboard shares a name with an item this Add brings: under Don't Add the item being added is marked to rename on paste (Keep Both's rule: what was there keeps its name); under Use These the child is (the added item is meant to keep its name). Either way the item marked is in `report.keptBoth`, so the toast names it. `docs/behavior/file-operations.md` says so.

### A2. Folder sizes: the new cache stays, and why is written down
- A comment at the head of `FolderSizeCache.swift`: why the arena, with the numbers measured (1,000,000 folders: 507 MB to 85 MB in use, 572 to 93 MB footprint; filling 3.3 times faster; one lookup 25 to 35% slower, the batch probe the app uses a little faster), and what each of its parts buys.
- `docs/records/folder-size-cache/`: the measurement, its method, what could skew it, and the benchmark's source, as `docs/records/raw-reads-at-once/` keeps its stress tool.
- **#32.** The seeded comparison with a dictionary also runs a large pool, enough to reach growth and rehash, a second node chunk, the name slab's compaction and the empty reset in the middle of a sequence (about a second).
- **#33.** The test comment that compares with "the original" describes the contract instead.

### A3. Folder watching
- **A window coming back reads its folders as a tab coming back does.**
  Today a window off screen for 1.5 s (`3582649e`) comes back with the heaviest refresh there is (`FolderWatches.firstRead`, `changedNames = nil`): the cached listing, its parent's and every item's details thrown away, the folder read, every row's details and every preview checked again.
  It is to read the folder again and compare it with what is shown, item by item (date and size), and draw again and check the previews of what changed only, as `BrowserPane.cameBack` does.
  Every way a paused window resumes takes this one path: shown again, and each safety valve (focus, click, scroll, key, drag-enter).
  The valves stay a single check that does nothing unless the window is paused.
  ⌘R stays a full refresh: there the person asked for everything read again.
  A test guards it: ⌘R, in a window paused or not, throws the cached listing away and checks every row's details and every preview again.
  `f309039f`'s pane flag, which reads the folder after a navigation that failed, stays, asking for this lighter read.
  Measured before and after on a 20,000-item folder in Previews: the main thread's time and the disk reads of a return.
- **F1.** The pane's reconciliation flag is cleared by the read that answered it, even when a partial change arrived meanwhile, and by a navigation that showed the flagged folder from a read begun after the flag was set (`BrowserPane.quietRead`, `navigationSettledIfSo`).
- **F3.** Tests for a successful navigation, two navigations in a row, a navigation back to the same folder, and F1.
- **#8.** `FolderWatches.compareModifiedTime` checks the stream's generation and read count after its await, so a late comparison never overwrites a newer baseline.
- **#9.** `FolderChangeGate` keeps its folder and changed paths as `DiskPath`, byte for byte, as the decision on paths wants.
- **#5.** The comment at `ExplorerTabGroup.swift` that says ⌘R resumes "without duplicating the reload" says what happens.
- **#6.** A test of real windows: a window minimized pauses its watch after the grace period; restored, it resumes and reads its folder once.
- **#4, F4.** `docs/state/battery.md` keeps its October measurement in the past tense; `docs/behavior/` says what pausing, resuming, the cache cleared on pause and the valves do.

### A4. Docs
- **#29.** `docs/behavior/names-and-search.md`: the items' tags are read while the bar's Tags menu is open or a tag is chosen.

## B. The Date filter's data, kept from `7cd09d92`, with its faults fixed

- **#11.** The time zone counts for Date Taken only, in the read's identity, its completion and what is kept; a read whose answer is turned away clears its in-flight state whenever its generation is still the current one.
- **#19.** A full invalidation (`changedPaths == nil`) drops the pane's Date Taken answers; `DatesTaken`'s own cache checks each file's version cheaply.
- **#20.** A tab coming back reads Last Opened (and a link's dates) again while a Date choice or the Date menu needs them.
- **#21.** A view change that folds or unfolds sidecars starts a new listing generation for the Date filter, as a refold through `show` does.
- **#22.** Saved Date and Rating values this build doesn't understand are kept as they were read, as 3.2.1 kept them; they match nothing and, alone, suspend that menu's matching.
- **#23.** Choices that are all unfamiliar start no reads.
- **#18.** Last Opened is taken from a listing only when that listing was read grouped by it (the listing says what it was read for, as it does its Date Taken time zone).
- **#26.** `filterDates` answers Date Added with the date added.
- **#27.** An empty saved date field is Date Modified, by both ways of reading.
- **#12.** The date field is the pane's (the owner, 2026-12-12): kept with the pane, its tab, at quit, by tab views; taken by a new tab and by a pane opened from it, with the choices empty. Recorded in `docs/behavior/names-and-search.md` with the date.

## C. Date Taken is only when it was taken

The decision of 2026-12-12: "Date Taken is when a picture or movie was taken, read from the file, never a date the file system keeps, everywhere it shows."

- A picture's is its EXIF `DateTimeOriginal`, else `DateTimeDigitized`, read as today.
- A movie's is its capture date from the file's metadata, read with AVFoundation from the header only, never downloading a file in iCloud: QuickTime's `com.apple.quicktime.creationdate` where the file has it (with its offset, read as the camera's clock, as a picture's is), else the movie header's creation time.
- Anything else has none: folders, packages, documents, sidecars, pictures and movies without the date, and files in iCloud only (not downloaded).
- The List's column is empty for an item with none.
- Sorting by Date Taken puts items with none last, in either direction, by name among themselves.
- Grouping by Date Taken puts them in one group, last, called "No Date Taken".
- The Date filter's row for them is "No Date Taken".
- Batch Rename's date taken leaves a file with none under its name, and the sheet lists it as left.
- The facts kept on disk for previews hold a Date Taken only where the file has one (their format's version goes up if they held a fallback).
- **#25** goes, as grouping and filtering read one value.
- `docs/behavior/views.md` (Date Taken), the Info panel's and the rename's docs, the guide and `docs/features.md` say so.

## D. The Date menu

### Rows
1. **Recent**: Today, Yesterday, Previous 7 Days, Previous 30 Days, for every date field, each shown only when it holds items. They are Finder's and 3.x's groups, each its own span (Previous 7 Days is the six days before Yesterday, Previous 30 Days the 23 before those), and 3.x's saved choices of them are these rows.
2. **The calendar**, newest first, its top level picked from how many periods hold items (items with a date only, years 1 to 9999):
   - **Days** when the dated items fall on 14 days or fewer, whatever the gaps;
   - else **Months** when they fall in 18 months or fewer;
   - else **Years**.
   No weeks and no hours (the owner, 2026-12-12).
3. **The row for items without the date**, last: No Date Taken, Never Opened, No Date Added, or No Date.

Labels: a day is "Sat, Jan 29", with the year when it isn't this year's; a month at the top level is "January" when every month offered is this year's, else "January 2022" on every row; a month under its year is "January"; a year is "2022".
Counts are what they are today: the items each row would leave, after the other menus and the typed filter.

### The tree
- A year opens to its months, a month to its days.
- A row has a chevron only when what it opens to has two or more rows; a level of one row is passed through (a year of one month opens to that month's days).
- The tree and which rows open are worked out from all the folder's items, never from what is typed, so typing changes counts, not rows.
- A row's children are worked out when it is first opened, and kept with the listing.
- Which rows are open is never saved: it starts with the rows above a chosen period that holds items here open, and ends when the menu closes, the folder changes or the field changes.
- The chevron opens and closes; the rest of the row checks and unchecks.
- Keys: ↑ ↓ move through the rows shown, → opens a row (or moves into it when open), ← closes it (or moves to its parent), Return checks.
- The menu's search, where it shows, looks through the top level's rows, as today.

### What is chosen: periods, and exceptions
A calendar choice is a rule on a period, "in" or "out" (an exception).
An item's date falls in a year, a month and a day; the deepest rule among those three decides, and none means out.
So "2022 except June" is two rules, and means the same in every folder.

- A row is checked when its own period is in, and no rule under it that holds items here says otherwise; mixed (−) when some rule under it differs; unchecked when out with none under it.
- Clicking an unchecked or mixed row: every rule at and under it goes, and it is added as "in" unless what is above it already puts it in.
- Clicking a checked row: every rule at and under it goes, and it is added as "out" when what is above it puts it in.
- The Recent rows and the row without a date are choices of their own, not rules in the tree: an item is shown when the tree puts it in or any of them holds it.
- Clear takes every choice off.
- 3.x's saved month and year choices keep their meaning and show under Selected or Not in This Folder, as today.
- The saved list is bounded as today; a choice that would pass the bound is refused with a message rather than cut at the next launch (#35).
- **#37.** A link that leads nowhere is dated by its own dates, as the List's columns show it.

### Speed
- The folder's dates are grouped by day once per listing (one pass over the kept times, no `Calendar` call per item: the day of each time is found from the zone's offsets over the span, and months and years from the days).
- Nothing is read for the menu while it is closed and nothing is chosen.
- A key typed in the folder's filter never reads a date nor rebuilds the tree.
- A CPU-time test guards the grouping of a large folder (`CPUTime.measureThread`).

### Docs and tests
- The date tests are rewritten for this design (#16, #28), with every boundary (14 and 15 days, 18 and 19 months), the tree, passing through a level, the rules, the keys, DST and leap days.
- `docs/behavior/names-and-search.md`, `docs/features.md` (#14, as `site/README.md`'s "Writing" asks), the guide's `finding-files.html`, `culling.html` and `photos.html` (#13), and the help's pictures script.

## E. Finishing

- Each part: `scripts/lint.sh`, `swift build --build-tests`, `scripts/ci.sh --affected`.
- The Date menu and every UI change seen in a debug build by a scratch scenario (`tools/capture/README.md`).
- A full `scripts/ci.sh`, then reviews by GPT 6.3 Astra High and Gemini 4 Neon High through `scripts/codex-review.sh` and `scripts/gemini-review.sh`, a second round when they find much.
- Every scenario tried by hand, in depth.
- Landed on `main` by rebase, and the app built and installed.

## Left as is
#15, #17, #24, #30, #34; #36 was withdrawn; #7 is fixed by `f309039f`.
