# Folder sizes, design 3: writes only forget, and automatic measurements reuse what is left

Not chosen: the owner chose design 1 (2026-12-15). One of three designs weighed side by side (with [folder-sizes-reused.md](folder-sizes-reused.md) and [folder-sizes-updated.md](folder-sizes-updated.md)); reviewed twice by Gemini Neon and ChatGPT Astra.
"Today" is in design 1; this design starts from the same code.

## The idea

One rule for every write, deletes included: what a write changed is forgotten, with the folders whose totals it changed; nothing is adjusted in place.
The speed comes from the measuring side, as in design 1: an automatic measurement takes the sizes still stored instead of walking them, and a write forgets as little as is safe.
What design 1 adds to keep deletes adjusting (measurement numbers, the restamp pass, the recording of sizes stored during a write, the walker's report of what it reused) goes, with the code that adjusts deletes and re-measurements today.

## Who sees what

- **Info panel open, automatic sizes on** (on by default; the panel is closed by default): after a write that forgets its size, deletes included, the home folder, a folder in it or a bundle shown there is measured again by a reusing walk (a few listings and a walk of what was written). Today the same after a paste is a full walk of `~`; after a delete, today keeps the size, adjusted, with no walk. A folder outside the home folder shown there stays without a size until asked for, as today after a paste.
- **Info panel closed** (the default; the status bar shows the size): after a delete, the status bar shows Calculate size, where today it keeps the size, adjusted; clicking it walks the folder fully (a size asked for is a full walk). After a paste, the same as today.
- **Measuring a folder again** (refresh on `~/Documents`) forgets the folders above it, `~` included, instead of giving them the difference: with the Info panel closed, `~` then shows Calculate size though nothing changed on disk.

## What it would do

1. **A write forgets what it changed, with the folders holding it**, and as little else as is safe, as in design 1 (point 2 there, and its quick wins): a paste, Duplicate, Copy To, Move To, Extract, Compress, Convert Images, Make Alias, Make Symbolic Link or one-folder batch rename with no item failed or stopped and nothing merged doesn't forget the sizes inside the folder written into, and a copy doesn't forget its sources; a merge, or a write with an item failed or stopped, keeps today's rule.
2. **Deletes forget like every other write**: the item's stored sizes and those of the folders holding it.
3. **A move to the Trash forgets where the item went, not the whole Trash**: the item's path in the Trash (which `TrashOperation` and Undo know, `TrashOperation.swift:179`, `UndoExecution.swift:702–716`, carried into the result) at and inside, with the folders holding it, the Trash and `~` included; the folders already in the Trash keep their sizes. Where the Trash path isn't known, the home folder's Trash is forgotten whole. Empty Trash forgets it whole, as today.
4. **Tags, and Locked or Hidden, forget no size** (design 1's point 8, with its exception for disks that keep tags in "._" files).
5. **An automatic measurement takes stored sizes instead of walking them** (design 1's walker and frontier, without the report of what it used).
6. **A size asked for walks everything, and is answered only by a full walk** (design 1, points 3 and 4: the walk's kind fixed at its start, the front window's reusing walk stopped for a request asked for, `answerWaiting`, the windows' run and `recalculate`).
7. **A measurement of one folder forgets the folders above it** (`adjustForRemeasure` goes), at the end of a successful measurement of the folder asked for, not for the folders finished inside it as it goes; every window is told to ask for those again with `.refresh`, so their old sizes leave the screen (design 1's point 9) and the Info panel measures `~` again by itself where it shows it.

## What goes

| What | Where | With it |
|---|---|---|
| Adjusting removals and re-measurements | `FolderSizeAdjust` (225 lines), the two calls and `previousSizes` in `FolderSizeJobs` | `FolderSizeAdjustTests` (329 lines) |
| The recording of sizes stored during a write | the generation in each node, the counts, marking, rollover and deletion bookkeeping in `FolderSizeCache`; `forgetStoredDuringWrite` | the recording tests and the recording oracle in `FolderSizeCacheTests` |
| Measurement numbers | the field in `FolderSizeStats`, the node and wide stats; the run counter | |
| The home folder's Trash rule | `homeTrashCounted`, `Run.homeTrashWalked`, `noteWalked` | jobs tests |
| Sizes read before a delete | `readItemSize` in the Trash, Delete Immediately and Undo, the home disk lookup in `WriteCoordinatorUndo`, `ItemSize` on `RemovedItem`, `intoHomeTrash`, `browsey_item_size_of` | coordinator tests; the Undo test that swaps a file during that read (`UndoRecordingCoordinatorTests.swift:261–289`) moves its swap to a read that stays, keeping what it checks |

What stays: identity, stamp, permission and no-Trash checks before a delete; `changedUnderWalk`; the write's end telling the free space to read again (`AvailableSpace.shared.readAllAgain()`, called from the same place as the recording's end, `AppWriteOperations.swift:87–90`); the removed paths as changed paths (`WriteCoordinatorLocal.swift:105–109` stops leaving them out).

## What it costs and what it changes

- **A delete is no longer free**: the folders above it are measured again, by a reusing walk where the Info panel measures by itself, else when someone clicks Calculate size, which walks fully.
- **A move to the Trash of a large folder, with Full Disk Access**: its sizes are forgotten at its old path and none are stored at its new one, so the reusing walk walks it again inside the Trash.
- **Measuring a folder again loses the folders above it** until they are measured again.
- **Outside changes go on longer unseen**, as in design 1.
- **A rename forgets the folders above it**, as today: keeping them (design 1's point 7) would need the recording this design removes, as a walk that ran during the rename may have missed the item between its two names.
- **Size**: about 320–450 lines added (design 1's walker without its report, frontier, requests, windows, writes and quick wins, without the restamp; the Trash path carried into results) and about 450 removed; about 350–450 lines of new tests (most of design 1's reuse, request and coordinator tests), and 600–700 lines of tests removed or rewritten. The code left is smaller than today's folder-size code.

## Quick wins weighed and left optional

- **The store moving a renamed folder's sizes, and a trashed folder's sizes into the Trash** (re-filing, no arithmetic; 100–170 lines, design 2's `FolderSizeCache.move`): a large folder renamed or put in the Trash isn't walked again. Gemini: worth it; Astra: consider separately.

## Checks

As design 1's, without the restamp, the walker's report and `FolderSizeAdjustTests`; plus: a delete forgets the folders above it and nothing else; a move to the Trash forgets the item's Trash path and the folders holding it, and the folders already in the Trash keep their sizes; through Undo and Redo; an unknown Trash path forgets the Trash; Empty Trash forgets it whole; a refresh of a child in one window makes the parent leave another window, and the Info panel measures it again.

## Open for the owner

- The decision's words, once the design is chosen.
