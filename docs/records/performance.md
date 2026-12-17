# Speed in large folders

Phases 1 and 2 built (2026-11-27 and 2026-11-28), and `scripts/stalls.sh` of phase 3; `scripts/frame-times.sh` at the smallest sizes is left ([state/tech-debt.md](../state/tech-debt.md)).
Condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan is in git history at commit 38f234de, as `docs/plans/performance.md`; the probes and prototypes measured are on the branch `claude/perf-investigation`, not to be landed.

The question, from the owner (2026-11-27): opening, scrolling and filtering folders of 1,000 to 10,000 files at the smallest sizes in a maximized window, with no stutter or freeze as far as can be.

## How it was measured

An optimized build with `DEBUG` defined, logging every turn of the main run loop of 8 ms or more.
The owner's profile: a maximized window (1651 × 1040), `1000-files` in the Icons view at 32 pt, `2500-files` in the List with five columns, `5000-files` in the Compact List at 160 pt columns, `10000-files` in the Icons view at 32 pt and the Compact List at 160 pt.
A Mac's numbers move 10 to 20% from run to run, so builds were run in turn, three times where it mattered, and a run right after a build left out (macOS checks a new binary the first time it starts it: 380 ms before the app's code runs, against 10 ms after).

## Where the time went

- Reading a folder is not it: 10,000 files read in 40 to 66 ms, off the main thread.
- Each item on screen cost the main thread 0.2 to 0.35 ms, and a maximized window at the smallest sizes shows 250 to 600 of them; every one was made again on going in, Back, Forward, each filter key, a size change and a view switch.
- Items were heavy (an Icons item about 11 views, a Compact List item 7), icons and names drawn by the CPU, names laid out by TextKit.
- AppKit drew a name scrolling in a strip at a time, about five times in the Compact List and four in the Icons view, each laying the whole name out again.
- Before: a Compact List scroll frame took 13 ms, every frame late at 120 Hz; a filter key 77 to 440 ms.

## Built

Numbered as the plan numbered them; `records/compact-list-names/` cites item 7c.

- **1. Previews loaded several at once, at the size shown.** All previews of `1000-files` in 1.10 s instead of 1.70 s on a first entry. Since replaced by 16 at a time and a share of the Mac's memory ([preview-loads-and-cache/](preview-loads-and-cache/README.md)).
- **2. Name layout remembered**, each cache dropping its least recently used: going back in and Forward 10–15% quicker.
- **4. A filter's list drawn once for the keys typed ahead** (from 500 items): five keys typed faster than the app draws cost 54–70% less. The queue is looked at in a run-loop mode of the app's own: in the default mode the run loop ran other waiting work in the middle of a key. A pause of 60 ms before drawing, tried first, merged nothing and did 15% more work.
- **6. A window opened maximized is zoomed before its folder is laid out**, while hidden: items drawn 12–19% sooner at launch.
- **7a. Icons drawn once** per size, scale and appearance, shared by every item's layer (`IconPictureView`).
- **7b. Markers and the clipboard mark in an item only while they show.** Previews and tag dots stay in every item: added as they came, they made a scroll frame a tenth slower.
- **7c. The Compact List's names drawn once, whole** (`PictureLabel`): a scroll frame from 11 to 1.3 ms, a flick's from 33 to 24. The six ways measured are in [compact-list-names/](compact-list-names/README.md).
- **9. Only the screen made after a reload**, the area grown again as the view scrolls. Preparing the area around the screen right after drawing took a block of its own on every entry and filter key, and was dropped.
- **11. Items that come and go put in and taken out in place** (`ListChange`); grouped, in the Previews view or for a new order every item is still drawn again ([state/tech-debt.md](../state/tech-debt.md), "Lists").
- **12. Reading ahead**: details a screen of rows ahead in the List, tags a page either side in the grids, the Icons view's previews a page ahead.
- **13–16, after the owner tried phase 2** (the List felt the choppiest): the List's row background as its layer's color; the Icons view's names fitted while idle; the Icons view's names drawn whole (7.5 → 1.4 ms a frame); the List's text drawn whole (7.4 → 2.8 ms, a flick 12 → 7.6). Numbers and code in [list-and-icons-text/](list-and-icons-text/README.md).

Phase 2, measured with `scripts/stalls.sh` against `main`, median of three, main thread in ms, before → after:

| Folder and view | First entry: drawn | Going back in | A filter key | Scroll: frame | Flick down / back: frame |
|---|---|---|---|---|---|
| 1000, Icons 32 | 195 → 127 | 305 → 99 | 191 → 87 | 8.1 → 1.3 | 25.1 / 31.0 → 13.9 / 16.8 |
| 2500, List | 94 → 71 | 108 → 56 | 117 → 76 | 7.4 → 2.7 | 13.2 / 13.4 → 7.4 / 7.6 |
| 5000, Compact 160 | 187 → 112 | 330 → 133 | 386 → 230 | 10.8 → 1.3 | 40.2 / 42.9 → 23.9 / 23.8 |
| 10000, Icons 32 | 191 → 151 | 251 → 79 | 220 → 129 | 7.8 → 1.4 | 46.7 / 36.1 → 28.0 / 22.0 |
| 10000, Compact 160 | 199 → 130 | 337 → 126 | 309 → 197 | 11.1 → 1.3 | 42.5 / 44.9 → 25.0 / 24.5 |

A flick (20,000 points in half a second, about 40 a frame) still takes longer than a frame in every view.

Phase 3 built `scripts/stalls.sh` and `StallLog` (written only when `BROWSEY_STALLS_LOG` names a file, in debug builds).

## Not done, and why

- **3. The Compact List laid out again as tags arrive** was not the cause of names drawn several times; the strips were. A name drawn once into a picture and copied for each strip was slower (24 ms a frame against 13.5), the copy happening on the CPU in Core Animation's commit. The picture as a text field's layer contents showed every name twice. Item 7c is the way that worked.
- **5. The sidebar off the first frame**: it already comes after it, as a block of about 60 ms of its own.
- **8. Names fitted ahead off the main thread**: it drew a first entry into `10000-files` later (225 against 159 ms) while waiting for 1,500 names, and saved nothing once only the screen's items are made.
- **10. The Compact List on AppKit's scrolling thread**: set aside by the owner (2026-11-27). Its sideways wheel overrides scrolling, which gives up that thread; keeping both probably means a vertical trackpad swipe no longer moves it sideways, the owner's call.
- **Tooltips without a tracking area per cell, and fewer views in a row**: measured no different. Tooltips cost 13% of a scroll by hand, which only a recording of a real scroll can price.

## What changed beside it

- "Nothing is read before it is needed" was replaced so the folder on screen is read for ahead of the scroll; today's wording is "Work in the background is for what the person is doing or is about to do" ([decisions.md](../decisions.md)).
- "The frame times of scrolling are measured on demand" became "Speed is measured on demand, in the worst cases" ([process/code.md](../process/code.md)).
