# Folder sizes, design 2: the app's own writes update the sizes in place

Not chosen: the owner chose design 1 (2026-12-15). One of three designs weighed side by side (with [folder-sizes-reused.md](folder-sizes-reused.md) and [folder-sizes-forget-only.md](folder-sizes-forget-only.md)); reviewed twice by Gemini Neon and ChatGPT Astra.
"Today" is in design 1; this design starts from the same code.

## The idea

Every write the app makes tells the stored sizes what it did, item by item: added, removed, or moved.
The folders holding each item take the change on their sizes, as deletes already do (`FolderSizeAdjust.adjustForRemovals`), and the item's own stored sizes move or go with it.
What a write can't describe exactly, or a size whose measurement isn't known to have counted the place changed, is forgotten by today's rule, and measured again when next asked for, by today's full walk.
Measurements don't change: there is no reuse of stored sizes while walking (that is design 1). Both reviewers advised keeping it out: it would bring design 1's machinery too.

## Who sees what

- **The status bar, the List's Size column and the Info panel keep their sizes through the common writes**, Info panel open or not: after a rename, a move within a disk, a New Folder, a file pasted or made, a move to the Trash, the size of `~` and of every folder above the change stays shown, updated at once.
  By default the Info panel is closed and only the status bar shows a folder's size; it never measures by itself, and today it shows Calculate size after nearly every write.
- **After a folder is pasted or extracted into a measured folder**, the folders above show their old size with the stop ring (as during a re-measure) while the pasted folder is walked, then the new size. Stop on the ring forgets them.
- **After a write it can't describe** (below), the folders above show Calculate size or Calculating… as today, and are measured again by a full walk: Calculate size on `~` walks all of it.

## Effects

A write reports its effects for the folder sizes, made where the write runs and still knows what it did (not from the result sent to Undo and the windows, which lists the files inside a pasted folder beside the folder, `CopyPasteExecution.swift:74`, `ExecutionNodes.swift:355`):
`added(path)`, `removed(path, contribution read before)`, `moved(from, to)` on one disk, and `forget` for anything else.
Only the items the person picked carry effects; what is inside a folder placed whole comes with the folder.
The listings and the windows keep today's `changedPaths`.

| Write | Effects |
|---|---|
| Move to Trash, Delete Immediately | `removed`, as today (`RemovedItem`, the size read before, whether it went to the home folder's Trash), plus where in the Trash it went, which `TrashOperation` knows for Undo |
| Rename | `moved`, under the spelling the disk holds (`pathAsOnDisk`, read for Undo today) |
| Move To, cut-paste | `moved` when the item was renamed into place; a picked folder moved by copying that was only partly emptied (an item inside it skipped) is `forget` by today's rule; the execution reports whether it was (`ExecutionNodes.swift:31–45,153–169` falls back to a copy on another disk and copies some quarantined apps on the same disk); otherwise `added` at the destination and `removed` at the source, the source's contribution read before it is removed (`ExecutionMoves.swift:68–94,163–228`), only where the removal succeeded |
| Paste, Duplicate, Copy To | `added` for each picked item placed, at its real destination (Keep Both's name included) |
| Replace | `removed` for the old item (its contribution and spelling read before it is moved away, `ReplacedItem.swift`; to the Trash, for good, or not known), and `added` or `moved` for the new one; a Replace that kept the new item under another name (`StagedPlacement.swift:244–262`) reports both paths |
| New Folder | `added`, an empty folder |
| New File, Paste as File, Compress, Convert Images, Make Alias, Make Symbolic Link | `added`, each item made |
| Extract | `added`, the item placed (a file, a folder, or the folder wrapping several) |
| New Folder with Selection | in this order: `added` for the new folder, empty; `moved` for the items moved into it; `added` for the sidecars copied into it |
| Batch rename | `moved` for each; when the names moved from and to overlap (a swap, a cycle, a folder and one inside it), `forget` for all of them (`BatchRenameExecution.swift:146–152`); `added` for the shared sidecars copied |
| Tags | none, except on a disk that keeps them in a "._" file beside the item (FAT, exFAT, most shares): `forget` |
| Any copy or move to or from a disk that keeps "._" files, or one whose kind isn't known (`NativeRename.swift:75–100`) | `forget` of the folders holding what was written or removed there: such a write may make or remove a "._" file the effects don't name |
| Locked, Hidden | none |
| Read and write settings | `forget`: a folder may become readable or not |
| Undo, Redo | the effects of each step, recorded where the steps run (`UndoExecution.swift:460–480,702–716,898–945`); a file put back from the Trash is a move out of the Trash, with the Trash's rule reversed (taken off the Trash and the folders holding it where their measurement counted the Trash, `FolderSizeAdjust.swift:90–116`); a folder put back from the Trash (its sizes were forgotten when it went) is `forget` of the folders holding where it was and where it is |
| A merge (Merge, Add Missing, Replace if Newer into a folder), a write with an item failed or stopped, a name whose spelling on the disk isn't known | `forget` by today's rule: the folder written into at and inside, the sources and the Trash paths, with the folders above |
| Empty Trash, a write finished after a crash | `forget`, as today |

An item skipped for a conflict changed nothing and has no effect, though the paste reports itself `.partial` for it.

Reading what a write needs (an item's size before it is moved away or replaced, its spelling on the disk) is done where the write runs, off the main thread; the paste's file system (`WriteServiceFileSystem`) gains the item-size read that the local writes have (`LocalWriteFileSystem.itemSize`).

## Applying effects

- **A folder above takes a change only when its measurement counted the place changed**: every folder from the item's parent up to it holds the same measurement number (`countedIn`, as deletes use today). Otherwise it is forgotten.
- **Removed**: as today.
- **Moved**: the stored sizes at and inside `from` move to `to` (`FolderSizeCache.move`, below); folders holding only `from` take the item off, those holding only `to` add it and its `partial`, those holding both are unchanged. A moved folder without a stored size can't be added: the folders holding only `to` are forgotten.
- **Added, not a folder**: read where it now is (`browsey_item_size_of`), after the write; a file or link adds itself and one file, anything else (a socket, a pipe) adds nothing. Files added to one folder are summed before the folders above take them.
- **Added, an empty folder**: one folder; its own size is stored, empty, with the number of the folder holding it.
- **Added, a folder with something in it**: see "Pasted folders".
- **Sizes stored during the write**: for every effect, not only removals as today, a folder above whose size was stored while the write ran is forgotten rather than adjusted (`forgetRecordedHolding`, extended).
- **A walk under way under a change** keeps today's rule (`changedUnderWalk`).
- **Windows**: a folder above that took a change is asked for again (today's `forgetChangedSizes` does that); a size the store forgot is asked for with `.refresh`, so it leaves the window (today a window keeps a size the store no longer has, `WindowFolderSizes.flushProbes`).

## Pasted folders

A folder pasted or extracted into a measured folder has to be walked to know its totals.

- **When**: only if some folder above it has a stored size that would take it; else nothing is walked.
- **Pending**: the folders above that would take it are noted with their measurement numbers, and shown with the stop ring. The walk runs as an automatic job of its own kind (no window owns it, it isn't one of a window's automatic measurements, it gives way as they do), at most 10 at a time across the app: past that, the oldest pending folder's walk is dropped and the folders above it forgotten.
- **When it ends whole**: its sizes are stored; it takes the number of the folder holding it, as do the sizes it stored (it was complete, so they are what it counted); each folder above still on the number noted takes its totals and its `partial`. A folder above on another number by now (measured again meanwhile, which counted the pasted folder already) takes nothing.
- **When it is stopped, fails or is changed under**, or when a later write touches the pasted folder or moves or forgets a folder above it while it is pending: the folders above are forgotten.
- **A full measurement of a folder at or above a pending folder** (asked for, or automatic) counts the pasted folder: when it ends whole, the pending addition is retired for that folder and every folder above it, before the folders above take the measurement's difference (`adjustForRemeasure`), and whichever way that measurement answers (its own result or `answerWaiting`). A test with three levels (refresh `~/Documents` while a folder pasted into `~/Documents/Work` is pending: `~` takes it once).
- **The pending walk doesn't answer a request** for a folder above it (`answerWaiting` skips this kind). A request for the pasted folder itself may share its walk.
- **The ring**: a folder above with several pending additions shows the ring until all of them settle. Pending additions are known to the shared store, so a window opened meanwhile shows the ring too, not the old size as ready. Stop on the ring abandons the pending additions under that folder and forgets the folders above them; a request asked for that shares one of those walks keeps its own. A pending walk that gives way to another walk waits again, as automatic walks do; only Stop, a later write over it, or the limit of 10 abandons it.

## The store's move

`FolderSizeCache.move(from:to:)` re-files the node at `from` under `to`'s parent with `to`'s name; what is inside follows, as children are found by their parent node.
It unlinks the hash entry before the name or parent changes, keeps the sibling links, prunes `from`'s old parent if left empty, keeps nodes with no size of their own but with children, frees the old name in the slab of names (oversized names included), keeps wide stats and the recording mark, bumps `structuralVersion` for the parent cursor, and refuses a move into itself or inside itself.
`to` having stored sizes already means the write wasn't what it said: they are forgotten, with the folders above.
Moves whose paths overlap are never applied one by one (batch rename forgets them).
`releaseStructuralNode` is not used to detach a live subtree.

## What it costs and what it changes

- **Outside changes are seen as today**: never, until measured again.
- **One new walk**: of what a paste or an extract added, when a folder above it is measured. It measures without being asked (decisions.md, "measured when asked"), only what the app itself just wrote.
- **Writes that still mean a full walk of `~`** when asked for: a merge, a write with an item failed or stopped, a change of read and write settings, a moved folder without a stored size, a broken measurement chain (a folder measured again on its own keeps its own number, so a later change under it forgets the folders above), a pasted folder's walk stopped or dropped, memory pressure.
- **Every write must describe what it did, correctly.** One that reports nothing is forgotten, which is safe; one that reports wrongly leaves a wrong size, with nothing to say it is wrong. Each write added later needs its effects.
- **Size**: about 1,050–1,500 lines and 1,200–1,500 lines of tests (Astra's estimate; Gemini's 900–1,200): effects and the reads they need across about fifteen writes and Undo (300–500), the store's move (100–170), additions and moves applied (150), pasted folders pending (150–250), windows and the ring on pending folders, shared through the store (100–150), tags, permissions and "._" disks (30).

## Checks

- A random sequence of the app's writes on a scratch folder (paste, duplicate, move, rename, batch rename with swaps, new folder, trash, delete, undo, redo, replace, merge, a write stopped part way), after each, once pending walks end, the stored sizes compared with a full walk: every stored size is right or forgotten. The undo fuzz test is the model.
- A folder with one file pasted: counted once. Two sibling folders, a mixed copy and move.
- A pasted folder pending: its parent renamed, refreshed, deleted; its walk stopped; eleven pasted at once.
- A pasted folder pending under `~/Documents/Work`: a refresh of `~/Documents` starts, another window asks for `Work` and is answered by that walk (`answerWaiting`), then the `~/Documents` walk is stopped: `~` counts the pasted folder once, stays pending for it, or is forgotten, never its old total shown as ready.
- A folder measured with a child unreadable, then the child removed: nothing taken off that wasn't counted.
- The store's move: a subtree moved keeps every size, under a long name, with wide stats, during a write's recording; a move into itself refused.
- Each write's effects, one test each; Undo's.

## Open for the owner

- Whether walking what a write added, when a folder above is measured, goes against "measured when asked".
- The decision's words, once the design is chosen.
