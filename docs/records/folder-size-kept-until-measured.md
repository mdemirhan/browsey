# A forgotten folder size stays shown until the automatic measurement replaces it (built)

A small change, with a design review by Neon and a code review by Neon, no QA agent (`/change small design:neon review:neon no-qa`, 2026-12-15).

## What the owner asked

After a write forgets a folder's size, going back to that folder shows "Calculate" in the Info panel for half a second, until the automatic measurement starts, then the new size.
The owner: "If for example we go back to ~ and show the old size first if it is there, and then have the refresh button there as usual and have auto measure kick off an auto measure in 0.5 seconds like it does today, would it not be a better experience?"
Then, on the status bar and the panel without automatic measuring: "since status bar itself won't kick off an automatic measurement, showing old size might be misleading, right? and for info bar, showing old size if auto measurement is disabled might also not be a good idea either".

Settled in the discussion:

- A window keeps a folder's last size after a write forgets it, and shows it only while that window's automatic measurement is going to measure that folder.
- It shows wherever that folder's size appears in that window (the Info panel, the status bar, the list's size column), drawn as usual, with the refresh button and then the stop ring as for a re-measure: in the list, "Calculating…" while it is measured, as for a re-measure today.
- Everywhere else as today: Calculate, or "--". A folder the window doesn't measure by itself (automatic sizes off, the panel closed or hidden, outside the home folder and not a bundle, a list row not selected) shows no old size.
- When the measurement is called off (the panel moved on, Stop, a failure, the folder gone), the old size goes.

## Scenarios

1. Info panel open, automatic sizes on. `~` measured. In `~/z-tmp`, a file is pasted: `~/z-tmp` and `~` are forgotten. The panel measures `~/z-tmp`. Back in `~` with nothing selected: the panel and the status bar show `~`'s old size with the refresh button at once; after 0.5 s the measurement starts, and once it has run 0.3 s the stop ring takes the refresh button's place; the new size then replaces the old one. No Calculate is shown at any point.
2. As 1, with automatic sizes off: back in `~`, Calculate, as today.
3. As 1, the Info panel closed: the status bar shows Calculate size for `~`, as today.
4. As 1, but `~/z-tmp` selected in `~` with the panel open: the `z-tmp` row's size column shows its old size until the panel's measurement starts, then "Calculating…", then the new size. Other folder rows whose sizes were forgotten show "--".
5. As 1, moving on from `~` within the 0.5 s: what showed `~`'s old size no longer does (`~` shows Calculate wherever it still shows).
6. As 1, Stop on the stop ring: the old size goes and Calculate shows, as after any Stop.
7. A folder whose size is forgotten because it itself was renamed, moved or deleted keeps nothing.

## Design

`WindowFolderSizes` (each window's own copy of the sizes it shows):

- A slot gets `outOfDate`. Where a refresh question finds the store no longer has a size (`flushProbes`, kind `.refresh`), a ready size is kept, marked out of date, instead of dropped. An error or idle entry is dropped as before. What changed itself, and what is inside it (`forgetChangedSizes`, at or inside a change), is dropped as before.
- Any new entry stored for the folder (a size, a measurement, Stop's idle, a failure) clears the mark: `setEntry` makes a new slot.
- `measuredByItself: Set<DiskPath>`, set by the window's `AutoFolderSizeController`: the folders it is going to measure. An out-of-date slot reads as its old size from `entry` and `entryNow` while its folder is in the set, and as `.idle` otherwise. The set changing repaints where an out-of-date slot is in or leaves it.
- `needsMeasuring(path)`: idle, or out of date. `askAgainInside` and the run of several folders treat an out-of-date size as no size.
- A later question that finds the size in the store (another window measured it, `sizesStored`) replaces it as any answer does.

`AutoFolderSizeController`:

- Tells the window its folders on every change of them (`setPaths`), and none once it is halted by a Stop.
- Measures a folder when `needsMeasuring` says so, where it now looks for `.idle`.

The views are not changed: the panel's model (`FolderMeasurementKept`) and the status bar keep a folder's last size while it is measured again once they have seen it ready, and the window's entry reads ready for the 0.5 s before the measurement starts. The list shows "Calculating…" during a measurement, as for any re-measure.

## Left as they are

- The store (`FolderSizeCache`) and the jobs: nothing there changes; what is forgotten stays forgotten.
- A size that changed outside the app, and what writes forget.
- The 0.5 s wait.

## Checks

- Unit tests in `WindowFolderSizesTests` and `AutoFolderSizeControllerTests` for scenarios 1 to 7 at the window's level.
- A hand check in the debug app, in the background: scenario 1 with snapshots of the panel and the status bar.
- `scripts/ci.sh --affected`, then a full `scripts/ci.sh`.

## Design review (Neon, gemini-4-neon-high)

The review read the plan before any code was written; the code was built meanwhile, so each finding was checked against it.
No blockers.

| # | Finding | Checked | Done | Real, contrived or wrong |
|---|---|---|---|---|
| 1 | The status bar and the list read the folder before the Info panel names it; the window's repaint for the change may wait up to 0.1 s, showing Calculate size or "--" meanwhile | read | `measureByItself` repaints at once; test | real |
| 2 | A store answer equal to the old size leaves the slot out of date | read | already in the code, with a test | real |
| 3 | `readySize` gives the old size to sorting, grouping and size bars: a selected row in a list by size jumps three times | read | `readySize` gives none for an out-of-date size; test | real |
| 4 | `entryNow` skips its look in the store for an out-of-date slot | read | it looks first, and keeps the out-of-date size only where the store has none; test | real |
| 5 | The selection's sum is read before the panel names its folders | read | already in the code | real |
| 6 | Stop on one folder in the moment before they are due leaves the others' last sizes until the moment ends | read | the controller looks for a stop before the folders are due; test | real, rare |
| 7 | Line 101 of the controller must keep looking for `.idle` | read | it does | right as built |
| 8 | A folder moved away or replaced while measured has its folders inside kept out of date | read | a third question, `forget`, lets them go; test | real |
| 9 | `cachedEntry` and `partial` read an out-of-date slot | read | `partial` reads what is shown; `cachedEntry` is the tests' look at the cache as it is, left so; the tests that read it after a forget now read `entry` | partly |

Neon suggested keeping forgotten sizes in a separate dictionary rather than a flag on the slot, which makes 2, 3 and 4 right by construction. Not taken: the flag was built and tested when the review came, and those three are a few lines each with a test; the separate dictionary would need its own trimming and its own place in each question.

## Code review (Neon, gemini-4-neon-high)

No blockers.

| # | Finding | Checked | Done | Real, contrived or wrong |
|---|---|---|---|---|
| 1 | Moving on stops the panel's own measurement, whose repaint calls the controller back, which takes it for a Stop (since the stop check moved before `due`): the folders still among them read as no size for a moment in the same turn | read, then a test that fails without the fix | `leave()` holds the controller still, as a start does | real, brought by a design-review fix |
| 2 | A Stop with an out-of-date folder among the folders repaints again from within its repaint (the controller's `halt`): each pane refreshes twice | read, then a test that fails without the fix | `halt` lets the window repaint with the next repaint, not at once | real, harmless |
| 3 | A write naming a folder and an item inside it keeps the folder's size out of date rather than letting it go | read | left: the folder at the same path shows its last size for half a second at most, and only where a new folder took its place | rare, harmless |
| 4 | The test of a folder moved away didn't cover an out-of-date size, nor a weaker question giving way | read | the test does now | real, a test gap |

Round 2 (Neon, the fixes of round 1 and what they reach): every fix found right, nothing outside the fixes.

| # | Finding | Checked | Done | Real, contrived or wrong |
|---|---|---|---|---|
| 5 | A Stop's deferred repaint is still at once, from within the repaint, when a pane before the controller took 0.1 s or more to repaint | read | left: a second refresh at worst, after a stall of a tenth of a second | rare, harmless |

## What was checked

- Unit tests: 13 new in `AutoFolderSizeControllerTests`, each but the first ones of the design checked to fail without its fix; four existing assertions in `FolderSizeRunsTests` and `TwoSpellingsFolderSizesTests` now read the size as the window shows it.
- Hand checks in the debug app, in the background, on a scratch home of 110 items (`build/checks/folder-size-kept/`): scenario 1 (back in the home folder after a paste in `z-tmp`: its last size, 296 KB, with the refresh button at once in the panel and the status bar, then 297 KB, no Calculate between) and scenario 4 (`z-tmp` selected after a paste in `z-tmp/sub`: its row 200 KB, then Calculating…, then 201 KB; the panel and the status bar 200 KB, then 201 KB).
- The full `scripts/ci.sh` on the last tree: 8,524 tests, 74 skipped (release-only, large files, real windows). A full run before the review fixes failed once on `PictureTextTests.theTextInAPictureIsFound`, unrelated: the system's text recognition didn't answer for 60 s; it passed alone and in the next full runs.
- The real-window suites weren't run: the owner was back at the Mac.
