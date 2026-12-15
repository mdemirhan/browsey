# Folder sizes, design 1: automatic measurements reuse the sizes kept inside

Built and landed (2026-12-15, `/change large`, the owner away). Chosen by the owner (2026-12-15) from three designs weighed side by side (with [folder-sizes-updated.md](folder-sizes-updated.md) and [folder-sizes-forget-only.md](folder-sizes-forget-only.md)); reviewed four times by Gemini Neon and ChatGPT Astra.

## Scenarios

What someone does and sees when it works (Info panel open, Calculate folder sizes automatically on, unless said):

1. The home folder measured, a file pasted into `~/Documents/Work`, back to `~`: its size comes back after a few listings and a walk of what was pasted, not a walk of the whole home folder.
2. The same with a Duplicate in `~/Documents`, and a paste straight into `~`: the folders beside it keep their sizes (the List's Size column), and `~` comes back as quickly.
3. A file moved to the Trash from `~/Downloads`: `~` keeps its size at once, with no walk, after a paste as after a full measurement.
4. Calculate Size or the refresh button on `~` walks all of it, whatever is stored; a change made outside the app is counted then.
5. Calculate Size on `~` while the Info panel measures it by itself stops that measurement and walks all of it; Calculate Size on three selected folders while one of them is measured by itself is one run, one row in Activity, one Stop.
6. A folder renamed in `~/Documents`: `~` and `~/Documents` keep their sizes.
7. A tag added, or Locked turned on, in the home folder: no size is forgotten.
8. `~/Documents` measured again with the refresh button in one window: another window showing `~` doesn't keep showing a size the store no longer has.
9. The Info panel closed (the default): after a paste, the status bar shows Calculate size, as today; after a delete, it keeps the size, as today.

What must stay as it is: a size asked for is a full walk; Stop means stop; nothing is measured that wasn't asked for or measured by the Info panel by itself; the windows' rules for showing a measurement (the stop ring, Waiting…, the status bar keeping its line still).

## Parts

1. The walker takes a table of stored sizes and reports which it used (`foldersize.c`, `browsey_foldersize.h`, `NativeFolderSize`).
2. The store gives the frontier and restamps (`FolderSizeCache`); the jobs pass the table to automatic walks, keep each walk's kind, answer asked requests only from full walks, restamp, and say which sizes a measurement forgot (`FolderSizeJobs`, `FolderSizeAdjust`).
3. The windows: the run of several folders, `recalculate` passed through, sizes the store forgot leaving the windows (`WindowFolderSizes`, `FolderSizeService`).
4. The writes: a paste forgets less, the execution says whether it merged; Extract, Compress, Convert Images, Make Alias and batch rename the same; a rename keeps the folders above; tags and Locked or Hidden forget no size (`WriteCoordinator`, `WriteCoordinatorLocal`, `WriteEffects`, `TagsWrite`, `PermissionsWrite`, the execution's result).
5. The behavior docs, the features list if it says otherwise.

## The owner's answers

- "a manual calculate size should always fully calculate. auto calculate however should minimize this time."
- Design 1 chosen of the three, and the decision in decisions.md (2026-12-15).
- The change: `/change large review:astra,neon,fable qa away`, then "remove astra from code reviews. keep it neon high fable medium only".

## Decided while the owner was away

Each with the question as it would have been put, the answer taken and why.

1. *Does the Info panel's and the status bar's Calculate, shown while a size is missing, count as asked for?* Yes: it walks fully, and a size already stored is shown as it is. Both reviewers recommended it, and it is what "a manual calculate size should always fully calculate" says. Revert: give the missing-size Calculate's requests (`ask(.calculate)`) the automatic kind.
2. *The restamp pass runs on the main thread: inline, or spread out?* Inline. Timed in a debug build on a store of folders 10 deep on average: 19 ms over 176,000 sizes (a home folder) and 56 ms over 500,000, after the pass was made to change the number in the node itself rather than rewrite each size (35 ms and 108 ms before); a release build runs such a loop several times faster, and the whole store is gone through only when nearly all of it was taken, once per automatic measurement. Spreading it over several turns would add state for a pause no one would notice. Revert: make `joinMeasurement` work in batches.

## Where the build departed from the plan

- *The folder written into is still told to a walk under way*: not added. The items placed in it are told, and every total that could have seen a hidden folder built during the paste holds one of them, so it isn't stored; the hidden folder's own size, if a walk stored it, is of a folder gone, never shown (as a size stored of a folder removed outside the app).
- The rename and the writes that change no size (tags, Locked, Hidden) reach the folder sizes through two hooks of `WriteCaches` (`renamed`, `forgetListings`), each falling back to forgetting as before when not given.

## Code review

Round 1 (the change as first built, after the pass for what could be simpler): Gemini Neon at high effort (gemini-4-neon-high), Claude Fable at medium (claude-fable-5-2). No blockers.

| # | Raised by | Finding | Checked | Done | Real, contrived or wrong |
|---|---|---|---|---|---|
| 1 | Fable | An Undo or Redo of a merge made under another spelling leaves the stored size under the disk's spelling, which automatic measurements now reuse | read | fixed: the folder holding each folder merged into is forgotten whole (`foldersHoldingMerges`) | real, rare |
| 2 | Neon | A Replace whose pasted name differs in case names only the pasted spelling; the replaced folder's sizes stay under the old one | read, then a test that failed without the fix | fixed: `replacedPaths` names the disk's spelling too | real, uncommon |
| 3 | Neon | A promoted walk ending as it is stopped is out of the queue while it answers another window's measurement, which can start a walk ahead of it | a test that failed without the fix | fixed: re-queued, it makes a walk of a window not in front give way | real, rare, a delay only |
| 4 | Neon | An Undo of a Replace takes the new item off the folder's size but doesn't count the old one put back (older than the change; reuse now keeps it) | a test that failed without the fix | fixed: a removed path an item came back to is forgotten | real, uncommon |
| 5 | Fable | The comment said a promoted measurement runs first | read | comment fixed | real, harmless |
| 6 | Fable | The plan listed the decision's words as open | read | fixed | real, docs |
| 7 | Fable | Tests the plan lists are missing (accented spelling, mounted folder, tag on a "._" disk, planted size end to end) | read | the accented-spelling walker test added; the rest need a disk image or reach no new code | real, tests |
| 8 | Neon | A Replace on a disk without a Trash, staged then skipped at its prompt while a walk measured the folder, leaves the staged copy counted | read | left: for the owner | contrived (three things at once) |
| 9 | Fable | A reused size's `partial` marks stay above it until a size is asked for | read | left: nothing shows `partial` yet | real, harmless today |
| 10 | Fable | Two jobs for one folder when a window starts it from within a promoted walk's end | read | left: two full walks, right sizes | real, harmless |
| 11 | Fable | A tag on a link to an item on a "._" disk checks the link's folder | read | left: older than the change | real, rare |
| 12 | Neon | Tagging a "._" volume's own top folder checks `/Volumes` | read | left | real, rare, low |
| 13 | Neon | `stopAll` leaves a preempted active job queued | read | left: older, harmless | real, harmless |
| 14 | Neon | `noteWalked` for an automatic walk above `~` | read | left: no such walk is made | wrong today |

Round 2 (each reviewer given the other's findings, and the fixes of round 1): both found every fix right and nothing a fix reached that it shouldn't. Both raised the same thing outside the fixes, which is older than the change:

| # | Raised by | Finding | Checked | Done | Real, contrived or wrong |
|---|---|---|---|---|---|
| 15 | Fable, Neon | A window's own copy of a folder merged into under the disk's spelling keeps its size after an Undo or Redo of the merge (the window is told the paths in the pasted spelling); the shared store forgets it, so no automatic total takes it | read | left: older than the change, the window's rule unchanged | real, rare |

No round fixed a blocker, so the reviews end here.

## QA

The QA agent (Claude Opus 5.5) drove the debug build of the change as first built on scratch home folders of 40,000 and 400,000 folders, comparing the Info panel's counts with a count from the shell.

| # | Finding | How often | Done | Real, contrived or wrong |
|---|---|---|---|---|
| Q1 | A paste landing while an automatic walk of `~` ran left `~` one file short, kept as known: the walk's size is given but not kept, but the window kept it, so the Info panel didn't measure again (older than the change) | 1 of 3 | fixed (its own commit, as older than the change): a window asks again about a size it measured by itself that a write changed, so the panel measures it again | real, timing |
| Q2 | A tag on an exFAT disk left the folders' sizes shown: the store forgot them, but a tag isn't told to the windows as a write (older than the change) | 2 of 2 | fixed (the same commit): a write that forgets sizes has every window ask for them again | real |
| Q3 | A rename with the Info panel open still forgets `~` and `~/Documents`, then a short walk: the panel measures the renamed folder, whose size before isn't known | 2 of 2 | left: the limit written in point 7; closed panel or a selection moved on keeps them | real, as designed |

Checked again on a build with the fixes: Q2 fixed (both runs); Q1 right in four tries, though none clearly landed the paste inside the walk (the debug build lets a step run only as the walk ends); its fix is held by a test that fails without it.

Couldn't be driven: Replace if Newer's button, the Tags popover's rows (Tag Key used), Stop while a walk ran (the debug build's main thread stalls while storing 400,000 sizes, older than the change). Not tried: quitting and opening again, two panes, a tab view, Undo of a rename on its own.

## Today

- **A write by the app forgets sizes.**
  The paths it reports (`WriteEffects.pathsChangedByWrite`) are each forgotten, with every folder holding them up to `/` and every size stored inside them (`FolderSizeCache.forgetAffected`, from `FolderSizeJobs.forget`).
  A paste, Duplicate, Copy To or Move To reports the folder written into (`destinationDirectoryPath`, `WriteCoordinator.swift:355`), and an archive extract or compress and a one-folder batch rename report it as `targetPath`: so everything stored inside that folder is forgotten, not only the items written.
  A paste into `~` forgets every size stored under the home folder; a Duplicate in `~/Documents` forgets all of `~/Documents`.
  A copy reports its sources too, so the items copied lose their sizes though only read.
  A rename (`targetPath` = the item) and New Folder forget only the item and the folders above it.
- **Deletes are adjusted, not forgotten**: the folders holding the item take its size off where their measurement is known to have counted it (`FolderSizeAdjust.adjustForRemovals`, which needs every folder from the item up to share the measurement number, `countedIn`).
  An item moved to the home folder's Trash leaves `~`'s total as it was when the measurement counted the Trash (with Full Disk Access), takes it off when the Trash couldn't be read, and forgets `~` when that isn't known.
- **With Calculate folder sizes automatically on and the Info panel open, a missing size of the home folder, a folder in it or a bundle is measured by itself after 0.5 s, by a walk of everything in it** (`NativeFolderSize.getFolderSize` is given the path and nothing else).
  Going back to `~` after a write walks about 176,000 folders though nearly all their sizes are stored.
- **A change made outside the app forgets nothing** (decisions.md, "Trade-offs accepted"); today it is caught only when some walk passes over it, such as the full walk after one of the app's own writes.
- **Each window keeps its own copy of the sizes it shows** (`WindowFolderSizes`), forgetting what a write touched (`forgetChangedSizes`) and asking the shared store again for the folders holding it.

## What it would do

1. **An automatic measurement takes stored sizes instead of walking them.**
   Going down from the folder, a sub-folder whose size is stored is counted with that size and not walked.
   After a paste into `~/Documents/Work`, `~` is measured from three listings (`~`, `~/Documents`, `~/Documents/Work`) and a walk of what was pasted.
2. **A write forgets less** (paste, Duplicate, Copy To, Move To, with no item failed or stopped and nothing merged; an item skipped for a conflict changed nothing, though the paste reports itself `.partial` for it, `ExecutionMoves.swift:529`):
   the folder written into loses its own size and those of the folders above it, but not the sizes inside it; each item written is forgotten at and inside, as now; a copy's sources aren't forgotten (only a move's are); what a Replace sent to the Trash and the path it replaced (`replacedPaths`) are forgotten at and inside.
   A paste that merged a folder (Merge, Add Missing, Replace if Newer into a folder), or in which an item failed or was stopped, keeps today's rule (the folder written into forgotten whole): a merge into `Photos` by the name `photos` on a disk that doesn't tell case apart reports `photos`, and the stored `Photos` would stay.
   Extract, Compress, Convert Images, Make Alias, Make Symbolic Link and a batch rename in one folder take the same narrower rule: each lists every item it made or renamed.
   The windows' own copies (`forgetChangedSizes`) keep today's rule: a window that drops a size it didn't need to takes it again from the shared store, with no walk.
3. **A size asked for walks everything**: Calculate Size, the context menu and the refresh buttons (`recalculate`).
   The missing-size Calculate (Info panel and status bar) fills in what has no size, with full walks; a size already stored is shown, however it was made.
4. **A size asked for is answered only by a full walk.**
   Each walk is fixed at its start as full or reusing (reusing only when automatic and given something to reuse).
   A reusing walk answers only automatic requests: its own result and the measurements waiting for a folder inside it (`answerWaiting`).
   A request asked for that joins or promotes a job whose walk is reusing stops that walk (`preemptActive`, on the same job, the front window's included) and the job runs again as a full walk; a reusing walk that succeeds just as it is stopped is not taken as the answer.
   A walk given nothing to reuse is already full, and is joined with no restart.
5. **Deletes keep adjusting the sizes above them** after a walk that reused stored sizes, as after a full one (How, "Parts reused join the new measurement").
6. **An automatic walk that gave way starts again from where it was**: the folders it finished were stored as it went.
7. **A rename within one folder keeps the sizes of the folders above it**: a rename changes no total above it. The sizes at and inside the old and the new name are forgotten, as now. A walk that ran while the rename did may have missed the item between the two names: the sizes of the folders above stored while the rename ran are forgotten (`forgetRecordedHolding`, as for deletes), and a walk under way is told (`changedUnderWalk`). A batch rename that copied shared sidecars adds files, and forgets the folders above. The benefit has a limit: when the Info panel then measures the renamed folder by itself, its old size isn't known, so the folders above are forgotten (`adjustForRemeasure`).
8. **Tags, and Locked or Hidden in the permissions popover, forget no size**: they change none (their Undo and Redo still forget, which is safe). Tags on a disk that keeps them in a "._" file beside the item (FAT, exFAT, most shares) still forget, as that file is counted. A change of the read and write settings still forgets: a folder may become readable or not.
9. **A size the shared store forgets leaves every window**: today a window asks again with `.ask` after sizes are stored (`WindowFolderSizes.sizesStored`), and a size no longer in the store stays shown there (`flushProbes` lets go of it only on `.refresh`). A measurement that forgets the folders above it (`adjustForRemeasure`, when it can't adjust them) has every window ask for those again with `.refresh`. Today such a size stays shown in the windows; this fixes that.
10. **What shows doesn't change**: a size missing shows Calculate or Calculating… as today, for much less time.

## How

- **The walker takes stored sizes in place of walking** (`foldersize.c`, `process_dir`, where a sub-folder is found).
  After the mount check and the respelling of an accented name, a sub-folder found in the walk's table with the walk's disk adds its four totals to the folder's direct totals and its `partial` to the folder (`mark_partial`), and isn't queued; it was already counted as a folder.
  The walk owns a copy of the table (its threads may run on briefly after a stop), looked up by hash, and marks each entry it used.
- **The table is the frontier**: the stored sizes whose folder holding them has none, found by going down the store's tree only through folders without a size, trailing slashes and `/` handled as `forgetAtOrInsideOne` handles them, sizes with no disk left out.
  It is made when the walk starts (`runJob`), so a walk started again takes what the last one finished.
- **The walk reports which stored sizes it used.**
  Only those count as walked for the home folder's Trash (`homeTrashCounted`), and only those are restamped.
- **Parts reused join the new measurement.**
  When a reusing walk ends whole (not stopped, failed or changed under by a write), each part it used that is still stored takes the walk's measurement number, and so does each size inside it that carries the part's own number, going down only through such sizes.
  They are changed in place, not marked as stored during a write under way, and sizes stored as wide stats are changed there too.
  A part a stopped walk used keeps its number: a delete under it later forgets the folders above, which is safe.
  This visits the stored sizes inside the parts in memory (for `~` after a paste, most of its 176,000), with no disk access; its time is measured before it is built.
- **Requests** (`FolderSizeJobs`): the walk's kind is kept per run; `join`, `answerWaiting`, `measured` and `finally` read it rather than the queue's current state.
- **Windows** (`WindowFolderSizes`): a run of several folders asked for doesn't skip a folder being measured automatically; it goes first in the run and is promoted through the single-folder path, so the run keeps one Activity row and one Stop. The single-folder join passes `recalculate` through (`:481`).
- **Writes** (`WriteEffects.pathsChangedForFolderSizes`, used by `WriteCoordinator.writeServiceEvent` and `WriteCoordinatorLocal`): the folder-size paths of a write that qualifies, from the result's items, modes, `trashedPaths` and `replacedPaths`; the execution reports whether it merged (`CopyPasteOperationResult.merged`). The listings are let go whole after every write, so they need no paths of their own. A walk under way under the folder written into is told through the items placed in it, which that folder holds: the totals that could have seen a hidden folder built during the paste (the folder written into and those above) hold an item placed, and aren't stored.
- **Quick wins weighed and left optional**: a New Folder or a plain new file adding to the folders above in place (20–40 lines and 50–100 lines; both reviewers: consider, not needed); the store moving a renamed folder's sizes to its new name (100–170 lines; helps only a rename of a large folder).

## What it costs and what it changes

- **Outside changes go on longer unseen.** An automatic measurement sees changes only in the folders it walks; asking for a size (Calculate Size, refresh) is how a size catches up with them.
- **A size made of stored parts is as right as its parts**: each was right when measured or adjusted.
- **The restamp pass**: memory only, but a pass over the stored sizes reused, once per reusing walk.
- **Size**: about 350–500 lines and 450–600 lines of tests (walker with its table, passed from Swift, owned through a stop, and its report: 80–130; frontier and restamp 70; requests 40; windows 40–60; writes 60–80; rename, tags and permissions 40–60). Astra's estimate; Gemini's was 270–350.

## Left on purpose

- A delete of a file another app added, which the reused measurement never counted: too much is taken off. Exists today; best effort.
- A stored size from a since-unmounted volume hiding usable sizes below it from the frontier.
- A stored size of a folder deleted outside the app (an entry no walk overwrites).
- A "made by reuse" mark on stored sizes.
- The narrower rule for the windows' copies.

## Checks

- Native walker tests: a walk given stored sizes gives the totals and `partial` of a full walk, at the root and at a folder in between; a size stored under the disk's spelling of an accented name is used, one under another spelling isn't; mounted folders, links to folders and another disk's sizes aren't used; the used entries are reported.
- `FolderSizeJobs` tests: an automatic measurement after a write walks only what has no stored size; one asked for walks all; one asked for while a reusing walk runs, waits, or has just succeeded gets a full walk; a request asked for, waiting for a folder inside a reusing walk, isn't answered by it (an automatic one is); a walk given nothing is joined.
- A planted wrong size (`~/Library` stored at 1 KB): an automatic measurement counts it; a size asked for gives the real total and stores the real size.
- `FolderSizeAdjustTests`: after a reusing walk, a delete under a part it used adjusts the folders above to a full walk's totals; a size inside a part with another number keeps it.
- Write coordinator tests: a paste into `~`, a Duplicate (the original keeps its size), a mixed copy and move, Keep Both, a Replace that kept the new item under another name, and a merge by another spelling, each fed into a populated store.
- `WindowFolderSizesTests`: Calculate Size on a selection with a folder being measured automatically, its Stop; a size forgotten by another window's measurement leaves this window.
- A rename keeps the folders above; a tag and Locked keep every size; a tag on an exFAT disk image forgets.
- The time from going back to `~` to its size, after a paste and after a rename deep in it, against today's (on demand).

## The decision

In decisions.md under "Trade-offs accepted", in the words the owner said yes to (2026-12-15).
