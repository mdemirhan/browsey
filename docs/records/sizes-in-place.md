# Folder sizes kept through a rename and a new item

Landed 2026-12-16.

The owner (2026-12-16), after the recommendation to update sizes in place for renames and new items, with a random-sequence test: "yes, plan the rename and new-item updates with random sequence test. review your design and code with neon high. once done, land in main".

Size and risk: small, in one area (folder sizes), but it touches what the write coordinator tells the caches, so the design and the code are reviewed by Neon at high effort, as asked.
No QA agent (none asked), no checkpoint (the owner said to land it once done); what would be the owner's to say is under "For the owner".

## What someone sees

1. A folder with a known size is renamed (inline, or Rename… from the menu).
   Its size stays in the Size column, the Info panel and the status bar under the new name, with no walk; so do the sizes of the folders inside it, and those of the folders above it (as today).
2. Several items in one folder, or in several, are renamed at once (Rename… with several selected), the names swapped among them or not, with no sidecar copied.
   Each folder keeps its size under its new name, and the folders above keep theirs.
3. A rename of several that copies a sidecar (two pictures sharing one, only one renamed), or that ends with any item failed or stopped, forgets as today.
4. New Folder in a folder whose size is known: the new folder shows Zero KB at once, and the folders above it keep their sizes, each one more folder in its count.
5. New File, or Paste as File, in a folder whose size is known: the folders above keep their sizes, each with the file's size and one more file added.
6. Where the app can't tell that a folder above counted the folder written into (it was measured on its own, through a link, on another disk's measurement, or a folder on the way has no size), that folder is forgotten, as today, and measured again when next asked for.
7. Paste, Duplicate, a move, a merge, Undo and Redo forget as today.

## What stays as it is

- A delete or a Trash takes itself off the folders above (`FolderSizeAdjust.adjustForRemovals`); a size measured again gives the folders above the difference (`adjustForRemeasure`).
- A walk that runs while a write lands under it keeps nothing it may have seen part of (`changedUnderWalk`); sizes stored while the write ran, of the folders holding what it changed, are forgotten (`forgetRecordedHolding`).
- A window shows what the store holds: after a write it asks the store again about the folders holding a change and drops what is at or inside one (`WindowFolderSizes.forgetChangedSizes`), so no window code changes.
- decisions.md, 2026-12-15: "the app's own writes forget as little as is safe, and a delete takes itself off the sizes above it", chosen over "every write updating the sizes in place (several times the code, and a wrong size nothing flags when a write misreports it)".
  This change keeps to the first: a rename changes no size, so moving the sizes forgets nothing that is true; a new item is added only where the delete's own test (`countedIn`) says the folder counted the place it went.
  It doesn't reach for every write.

## Design

### Rename: the sizes move with the name

- `FolderSizeCache.rename(_ moves:)` gives each node at `from` the name of `to`, in the same folder: what is inside it stays linked to it, so the folders inside follow at no cost, however many.
  Several moves go in two steps: first each `from` to a name no file can have (it holds a NUL byte), then each of those to its `to`, what was stored at and inside the `to` being forgotten just before (a size left from an item that had the name before, gone outside the app). So a swap (`a` → `b`, `b` → `a`) or a cycle moves each size once, and a `to` is never forgotten while it still holds another move's `from`.
  The node keeps its size, disk and measurement, so a later delete or new item inside it is still taken off or added exactly (`countedIn` walks the same nodes).
  Relabelling keeps the cache's own rules: the node is taken out of the hash table under its old name before the name changes, the old name's bytes are counted dead (or its long name let go) and the slab compacted when due, `structuralVersion` moves on (the parent cursor of `forEachPresent`), and a node with no size of its own but sizes inside it moves too.
  A pair whose two paths aren't in one folder is forgotten at both; when a path of one pair is inside a path of another, all of them are, as where the inner one ends up depends on the order they were renamed in.
- `FolderSizeJobs.renamed(_ moves:)`: as today, the sizes stored during the write of the folders holding either name are forgotten, and a walk under way that holds either is told (`noteChangedUnderActiveWalk`).
  So are the sizes stored during the write at and inside either name (`forgetRecordedAtOrInside`): a walk may have finished the folder after the rename on the disk and before the store heard of it, missing what moved away under it, or seeing the names already swapped.
  A Calculate Size waiting its turn lets go of the size its folder had before (`previousSizes`) when a write touches it, so it can't take the difference from a folder that had the name before.
  Then the sizes are moved, instead of forgotten at and inside both names.
- `WriteEffects.renamesWithinFolders(action:items:)` replaces `renameWithinOneFolder`: for a Rename or Rename… of several, every item finished, each `from` and `to` in the same folder, no two items from one path or to one path, none copied (`mode == .copy`), and no item inside another's old path. Anything else is nil, and forgets as today: an item skipped may have been moved aside a while and put back (a name that clashed), which nothing in the result says.
- The sidecar copies a rename makes are already marked `mode: .copy` (`CopiesBeside`), so they are told apart from renames by what they are.
- `WriteCaches.renamed` takes the list of moves.

### New Folder, New File, Paste as File: the item is added above

- The operation reads the new item's size (`readItemSize`) on the disk, in the step that already reads its id for Undo, and hands it to `emit` as `addedItems` (`AddedItem`: its path and `ItemSize`).
- The coordinator, for a finished write whose only item is the one added, calls `WriteCaches.added`; otherwise it forgets as today. `added` not given: `forget` with the paths.
- `FolderSizeJobs.added(_:)`: the sizes stored during the write of the folders holding it are forgotten (they may count it already), as is a Calculate Size's size from before (above), then `FolderSizeAdjust.adjustForAdditions`, and a walk under way that holds it is told.
- `adjustForAdditions`: what is stored at and inside its path is forgotten (left from an item that had the name before). A new folder is stored as empty (zero bytes, no files, no folders) under the measurement of the folder holding it, when that folder has a size from the same disk, so the folders above count it as one more folder and a later change inside it can be added or taken off. Then each folder above with a size takes the item's contribution where `countedIn` is yes and the folder's disk is the item's, is left alone where it is no (the measurement stopped at another disk), and is forgotten otherwise: where it is unknown, as for a delete, and where a disk was mounted on the folder since it was measured.
  Without the new folder's own size, the automatic measurement would measure it, find no size before, and forget every folder above (`adjustForRemeasure` with no old size), undoing the gain.

### Not in this change

- Paste and Duplicate of files.
  A pasted file's size is known only by reading it after the copy, in the copy engine, for each item pasted: an extra read per item there (a round trip each on a network share), in the write engine.
  Since 2026-12-15 forgetting the folders above a pasted file costs a short walk, as the automatic measurement takes the sizes inside them it still has, so what this would save is small.
  Left for the owner to ask for.
- A move, a merge, Undo and Redo (as recommended): they forget as today.

## The random-sequence test

On a real disk, in a temporary folder of a few dozen folders and files: a seeded random sequence of renames of one item, renames of several (swaps among them), New Folder, New File, deletes and measurements again of a folder inside, each done on the disk and told to the store as the app tells it.
After each step, every size the store holds is checked against a fresh walk of the whole folder: a size may be missing, never wrong.
It also checks that what should be kept is (a renamed folder's size, the folders above a new item when nothing on the way was measured on its own), so it can't pass by forgetting everything.
Renames that change only the case of a name, and measurements that take the sizes stored inside (as the app's automatic ones do), are among its steps.
It runs six fixed seeds of forty steps; a failure names its seed and step.

It drives the store (`FolderSizeCache`, `FolderSizeAdjust`) as `FolderSizeJobs` does, not through `FolderSizeWrites`, which tells every store in the process, and so the stores of tests running beside it.
What it can't reach: everything it does is the app's own, so every size stays true, and a guard that matters only after a change outside the app (a size left at the new name, a folder above whose measurement may not have counted the item) changes nothing it sees.
Those guards, and what a walk under way and a Calculate Size waiting its turn do, have tests of their own (`FolderSizeAdditionTests`, `FolderSizeCacheTests`, `FolderSizeJobsTests`), each checked to fail with its guard taken out.

## For the owner

- The paste and duplicate part, left out above: recommended to leave out.
- decisions.md's 2026-12-15 entry says a delete takes itself off the sizes above, and nothing of renames or new items. It isn't contradicted, so it isn't changed; words that would say it, for the owner's yes if wanted: "…the app's own writes forget as little as is safe: a delete takes itself off the sizes above it, a new item adds itself, and a rename keeps the sizes under the new name".

## Reviews

| Round | Reviewer | Finding | Confirmed | Done | Verdict |
|---|---|---|---|---|---|
| Design | Neon | 1. Sizes a walk stored during the rename, at or inside the old name, would be moved: cut short, or swapped twice | Read, then reproduced (two tests) | `forgetRecordedAtOrInside` before moving | Real |
| Design | Neon | 2. A Calculate Size waiting its turn takes the size from before for the difference, after the name went to another folder | Reproduced (180 for 100) | `previousSizes` let go for what a write touches | Real |
| Design | Neon | 3. Forgetting each `to` before the two steps would lose swapped sizes | Read: the code forgets each `to` in the second step | Plan worded exactly; distinct destinations required | Plan wording |
| Design | Neon | 4. An item skipped may have been moved aside and put back, unseen | Read; older than the change (a skipped item was never forgotten) | Any item skipped forgets as before | Real, rare |
| Design | Neon | 5. The relabel's invariants (hash, slab, `structuralVersion`, nodes with no size) | Read: all kept in the code | Written in the plan | Already right |
| Design | Neon | 6. A disk mounted on a measured folder outside the app: a new item on it added to the disk below | Reproduced | Forgotten where the folder's disk isn't the item's | Real, rare |
| Design | Neon | Sidecar copies already `mode: .copy`; other readers of a mode read a paste's | Read | Plan corrected | Right |
| Design | Neon | Check the new item's kind after it is made (replaced by another app between) | Read | Left: within microseconds, by another app | Contrived |
| Design | Neon | On HFS+, a name typed with a composed accent is stored decomposed: a miss, never wrong | Read | Left | Harmless |
| Design | Neon | A rename of several in one folder forgets the window's sizes of its siblings (the result's folder) | Read; older | Left: the store keeps them, one look up | Harmless |
| Design | Neon | Sequence test: add walks that reuse stored sizes, case-only renames, 3-cycles | Read | Added (3-cycles were in) | Taken |
| Code | Neon | 1. A Calculate Size ending during a rename gives the folders above a difference that isn't noted as stored during the write, so the rename keeps it | Reproduced (the folder above at 960 for 1,000) | The difference is noted as stored (`store` for `set` in `adjustForRemeasure`) | Real; older for one rename, newly reached by a rename of several |
| Code | Neon | `madeOnly` doesn't check the items made are as many as said | Read | Checked | Cheap guard |
| Code | Neon | `FolderSizeCache.rename` given a pair it can't place among others moves the rest | Read; no caller does | Every pair forgotten then | Cheap guard |
| Code | Neon | `renamesWithinFolders` checks nesting among old paths only, and gives none for no items | Read | Among all paths; nil for no items | Cheap guard |
| Code | Neon | The sequence test would trap if deletes emptied the folder | Read | Guarded | Test only |
| Code | Neon | `forgetRecordedAtOrInside` doesn't read "/a/" as "/a" | Read; no caller passes one | Left | Harmless |

## Checks

- Every new test was seen to fail first: against the code before its fix, or with the guard it covers taken out (the cache's forgetting at the new name, the additions' unknown and disk checks, the asides for several, the new folder's own size and its measurement).
- `scripts/ci.sh --affected` and the full `scripts/ci.sh` passed before the code review (8,561 tests, 66 skipped: the GUI, large-file and release-only tests); both again on the final code.
- Speed: nothing measured. A rename relabels one node where it forgot a whole subtree; New Folder and New File read the new item once more, off the main thread, in the step that already reads it for Undo.
- No hand check: nothing changes on screen but a size that stays, which the store's tests cover; the windows already ask the store again after every write.
