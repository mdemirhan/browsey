# Folder sizes

Condensed on 2026-12-16 from eight records (folder-sizes, -reused, -always, -kept-until-measured, sizes-in-place, -updated, -forget-only, -comparison); each is in git history at commit 38f234de, in `docs/records/` (`folder-sizes.md`, `folder-sizes-reused.md`, `folder-sizes-always.md`, `folder-size-kept-until-measured.md`, `sizes-in-place.md`, `folder-sizes-updated.md`, `folder-sizes-forget-only.md`, `folder-sizes-comparison.md`).

How Browsey came to measure folders as it does: what was decided, in order, with each reason, the measurements still relied on, and why the designs not taken lost, so none is proposed again.
How the app behaves today is in [behavior/file-operations.md](../behavior/file-operations.md) ("Folder sizes");
the decisions that bind are in [decisions.md](../decisions.md), "Trade-offs accepted".
The store's memory and speed are measured in [folder-size-cache/](folder-size-cache/README.md).

## The pieces

- **The walker** (`Sources/CBrowsey/foldersize.c`, `NativeFolderSize`): one walk at a time for the app, on 4 threads, at the utility QoS when the app started it itself.
  It stays on the disk it starts on, hands back every folder inside as it finishes it, and is best effort (below).
  Stop sets a flag the threads look at before each listing: a walk stopped ended within 40–50 ms.
- **The jobs** (`FolderSizeJobs`, one for the app): the queue, and the store (`FolderSizeCache`) of every size measured, for all windows.
- **The window's copy** (`WindowFolderSizes`, one for each window or tab): what that window knows, asked of the jobs as its views draw folders (one request for all the folders of a redraw), a running job looked at every 0.2 s or as soon as it ends, its views repainted at most every 100 ms.
- **Automatic measuring** (`AutoFolderSizeController`, `AutoFolderSize`): the folders the active pane points at, measured once they have stayed 0.5 s; only the home folder, folders in it, and bundles anywhere.
- **The arithmetic** (`FolderSizeAdjust`): a delete taken off the folders above, a size measured again giving them the difference, a new item added.
  Each stored size carries the number of the measurement that made it, and a folder above takes a change only when every folder from the item up to it holds the same number (`countedIn`): only then is it known to have counted the place changed.
  Anything else is forgotten.

## 1. One set of rules for asking, waiting and stopping (2026-11-16 and 2026-11-17)

The behavior had grown one fix at a time.
Read in the code and tried in a debug build, it fell short in these ways:
a folder asked for was thrown away by the next one asked for (Finder measures both);
the front window could wait minutes behind an automatic walk of a home folder in a window or a hidden tab behind it, with a spinner and no word why;
two windows asking for one folder walked it twice;
a window didn't hear of a size another window measured;
waiting looked like running, and a failed walk like one never started;
a folder measured again inside left the folders holding it with their old totals, so a folder could read smaller than what is inside it;
and a walk failed whole when a sub-folder was replaced, went with its parent, or a listing broke part way, which happens most in `~` and `~/Library`, the folders measured most.

The owner's decisions:

1. **A size asked for is never stopped by another request**; a second one waits its turn.
   Asked means any route a person takes (Calculate Size, the Calculate link, the refresh button).
   At most 10 asked requests wait, for the whole app, a run of several folders counting as one, so a selection of 200 folders is measured whole; past that the oldest waiting is dropped, never the one running.
2. **Automatic walks of a window not in front give way** to any asked request and to the front window's automatic one, and go back in the queue while their window still describes the folder.
   When the view that asked moves on or closes, its automatic request is taken out of the queue, or stopped if it runs.
3. **A tab behind another tab, or a minimized window, drops its automatic walk**; a window merely behind another keeps its place, after the front window's.
4. **Changes made outside the app leave sizes as they are.**
   Asked to choose between forgetting the sizes of folders the watchers see change, marking them possibly outdated, and this, the owner chose this.
5. **Waiting shows "Waiting…"**, apart from running: a dimmed spinner with Stop and "Waiting for another folder" in the Info panel and Info Row, "Waiting…" in the List and the status bar.
6. **A size that left out folders it can't read doesn't say so**, as Finder doesn't.
7. **Hard links and iCloud files are counted as they were**: hard links each time they are met; how iCloud files not on the Mac are counted, and how Finder counts either, was not checked.
8. **Calculating a size is best effort**: what is gone, changed or can't be read while the walk runs is left out and the size shown; a measurement fails only when the folder itself can't be measured.
   The code knows a complete size from a partial one and why (*changed*, *no access*, *read error*), with nothing shown for now.
   The reasons are kept apart because *no access* is ordinary (a home folder without Full Disk Access meets protected app containers on every walk), so a note on every home folder's size is not wanted, whatever is done with them later.

With them came: a request for a folder already running or waiting joins that job, from any window; a request for a folder inside one being walked is answered by that walk; every window repaints when a size arrives; a failed folder shows "Couldn't Calculate" with Try Again and is not measured again by itself in that session, so a folder that always fails doesn't keep walking; and a size measured again inside a folder gives the folders holding it the difference (`adjustForRemeasure`), or forgets them where that can't be done exactly.
One walk at a time stays: a second walk on the same disk mostly slows the first, and the walker already uses 4 threads.

All of it was built, in seven steps, each tried in the app on the home folder with two windows.
What runs in the background got one place (the owner's ask, 2026-11-17): first a toolbar item of its own, which the owner turned down on trying it (its symbol, and the toolbar moving as it came and went);
then, from mock-ups the owner chose from, a ring at the end of the title's room, part of the title, so nothing moves and it can't be removed.
Its list (`TabActivity`, `ActivityView`) shows the file operation and the sizes asked for, an automatic walk only while it holds one up, each with Stop.
A Window ▸ Activity command was left out: the owner chose the button only, as the Undo History list it is like has none.
Two windows can't run file operations at once (one runs for the whole app, another is refused with a notice), so the list holds one at most.

## 2. Automatic measurements reuse the sizes stored inside (2026-12-15)

**Before:** a write by the app forgot every size at and inside the folder it wrote into, with every folder above it: a paste into `~` forgot all of the home folder, a Duplicate in `~/Documents` all of `~/Documents`, and a copy forgot its sources though it only read them.
Only deletes were adjusted.
With the Info panel open, going back to `~` after a paste then walked about 176,000 folders, though nearly all their sizes were stored.

The owner: "a manual calculate size should always fully calculate. auto calculate however should minimize this time."
Three designs were written and reviewed four times by Gemini Neon and ChatGPT Astra; the owner chose design 1, Reuse, and the decision is in decisions.md, "Trade-offs accepted".

### What was built

- **An automatic measurement takes stored sizes instead of walking them.**
  Going down from the folder, a sub-folder whose size is stored with the walk's disk adds its totals and its `partial` and isn't walked.
  The table given to the walker is the frontier: the stored sizes whose folder holding them has none, made when the walk starts, so a walk started again takes what the last one finished.
  The walk owns a copy of it (its threads may run on briefly after a stop) and reports which entries it used.
  After a paste into `~/Documents/Work`, `~` is measured from three listings and a walk of what was pasted.
- **A size asked for walks everything, and is answered only by a full walk.**
  Each walk is fixed at its start as full or reusing.
  A reusing walk answers only automatic requests; an asked request that joins one stops it, and the job runs again as a full walk.
  The Calculate shown while a size is missing counts as asked (decided while the owner was away, as both reviewers recommended): it walks fully, and a size already stored is shown as it is.
- **Parts reused join the new measurement** (the restamp): when a reusing walk ends whole, each part it used, and each size inside carrying the part's own number, takes the walk's measurement number, so deletes keep adjusting the folders above.
  A part a stopped walk used keeps its number: a later delete under it forgets the folders above, which is safe.
- **A write forgets less.**
  A paste, Duplicate, Copy To or Move To with no item failed or stopped and nothing merged forgets the folder written into and those above it, but not the sizes inside it, and each item written at and inside; a copy's sources keep theirs.
  Extract, Compress, Convert Images, Make Alias, Make Symbolic Link and a batch rename in one folder take the same rule.
  A merge, or a write with an item failed or stopped, still forgets the folder written into whole: a merge into `Photos` by the name `photos` on a disk that ignores case reports `photos`, and the stored `Photos` would stay.
- **Tags, Locked and Hidden forget no size**, except tags on a disk that keeps them in a "._" file beside the item (FAT, exFAT, most shares), as that file is counted.
  A change of read and write settings still forgets: a folder may become readable or not.
- **A size the store forgets leaves every window**, which had kept showing it.

### The restamp's time (still relied on)

The restamp runs on the main thread, with `FolderSizeJobs`.
Timed in a debug build on a store of folders 10 deep on average: **19 ms over 176,000 sizes (a home folder) and 56 ms over 500,000**, after the pass was made to change the number in the node rather than rewrite each size (35 and 108 ms before).
A release build runs such a loop several times faster, and the whole store is gone through only when nearly all of it was reused, once per automatic measurement.
So it runs inline, decided while the owner was away: spreading it over several turns would add state for a pause no one would notice.
If it ever must be spread, `joinMeasurement` is what works in batches.

### What it costs, accepted

- Changes made outside the app go on longer unseen: an automatic measurement sees them only in the folders it walks.
  Before, a write under `~` happened to walk all of it, catching caches, Mail and Xcode changing; now `~/Library`'s stored size is reused until someone asks for `~`'s size.
  Asking for a size is how it catches up.
- A size made of stored parts is as right as its parts.
- Left on purpose: a delete of a file another app added, which the reused measurement never counted, takes too much off (best effort, as before);
  a stored size from a disk since unmounted hides usable sizes below it from the frontier;
  a stored size of a folder deleted outside the app stays (no walk overwrites it);
  no "made by reuse" mark on stored sizes;
  the windows' own copies keep the wider rule, as a window that drops a size it didn't need takes it again from the store with no walk.

### Why the other two designs lost

The criteria were agreed before scoring: complexity, practicality, the default setup (Info panel closed, counting most), the Info panel open, robustness (what a fault leaves: a size measured again, or a wrong one stored silently), and maintainability (what the next person adding a write must get right).
5 is excellent, 3 a real trade-off, 1 a serious disadvantage.
Final scores (Claude / Gemini / Astra):

| Criterion | 1 Reuse | 2 Update in place | 3 Forget only |
|---|---|---|---|
| Complexity | 3 / 3 / 3 | 1 / 1 / 2 | 4 / 4 / 4 |
| Practicality | 4 / 4 / 4 | 2 / 2 / 2 | 4 / 4 / 4 |
| Default setup (Info panel closed) | 3 / 3 / 3 | 4 / 4 / 4 | 2 / 2 / 2 |
| Info panel open | 5 / 5 / 4 | 3 / 3 / 4 | 4 / 4 / 3 |
| Robustness | 4 / 4 / 4 | 2 / 2 / 3 | 5 / 5 / 5 |
| Maintainability | 3 / 3 / 3 | 2 / 2 / 2 | 4 / 4 / 4 |

All three reviewers ranked 1, 3, 2.
Estimated size: Reuse 350–500 lines and 450–600 of tests; Update in place 1,050–1,500 and 1,200–1,500; Forget only 320–450 added and about 450 removed.

**Design 2, every write updates the sizes in place**, lost on cost and on what a fault leaves.
Every write (about fifteen, and each step of Undo and Redo) would report its effects item by item (added, removed, moved), read where the write runs: an item's size before it is moved away or replaced, its spelling on the disk.
A folder pasted or extracted into a measured folder would need a walk of its own that no one asked for, with pending additions shown by the stop ring, at most 10 at a time, retired when a full measurement above counts the folder first.
The store would need to move a subtree under a new name.
A write that reports nothing is forgotten, which is safe; one that reports wrongly leaves a wrong size with nothing to flag it, and every write added later must get its effects right.
Its gain is sizes staying in the status bar through every common write with the Info panel closed.
It would come first only if that were valued above three times the code, coupling to every write, and walks no one asked for.

**Design 3, every write only forgets**, deletes included, with the delete arithmetic, the measurement numbers and the recording of sizes stored during a write removed, and automatic measurements reusing as in design 1.
It is the smallest and most robust, but each delete would lose the size shown: with the Info panel closed the status bar would show Calculate size after every delete, and measuring a folder again would forget the folders above it though nothing changed.
A large flat folder shows the cost (Astra): deleting one photo from a folder of 100,000 files lists all 100,000 again, as reuse skips folders, not files; designs 1 and 2 adjust at once.
A rename would still forget the folders above, as keeping them needs the recording it removes.
It would come first only if the smallest code were valued above the size staying after a delete, or if the restamp had proved too slow to run inline (it didn't, above).

## 3. A forgotten size stays shown until the automatic measurement replaces it (2026-12-15)

After a write forgot a folder's size, going back to it showed "Calculate" in the Info panel for half a second, until the automatic measurement started.
The owner asked for the old size with the refresh button meanwhile, and then pointed out that where nothing will measure the folder by itself (the status bar alone, automatic sizes off) an old size would mislead.

Decided in the discussion:
a window keeps a folder's last size after a write forgets it, and shows it only while that window's automatic measurement is going to measure that folder, wherever its size shows in that window, with the refresh button and then the stop ring as for a measurement again.
Everywhere else, Calculate or "--".
When the measurement is called off (the panel moves on, Stop, a failure, the folder gone), the old size goes.
A folder that was itself renamed, moved or deleted keeps nothing.

Built in `WindowFolderSizes`: a ready size the store no longer has is kept marked out of date, and reads as its old size only while its folder is in `measuredByItself`, the set `AutoFolderSizeController` gives it; any new entry clears the mark.
An out-of-date size is no size to sorting, grouping and the size bars (`readySize`), so a selected row in a list by size doesn't jump three times, and to the run of several folders (`needsMeasuring`).
The store and the jobs didn't change: what is forgotten stays forgotten.
A separate dictionary of forgotten sizes, suggested by the design review, was not taken: the flag was built and tested by then, and the dictionary would need its own trimming and its own place in each question.

## 4. Sizes kept through a rename and a new item (2026-12-16)

The owner asked for renames and new items to update the sizes in place, with a random-sequence test.
It keeps to the 2026-12-15 decision: a rename changes no size, so moving the sizes forgets nothing true, and a new item is added only where `countedIn` says the folder counted the place it went.
decisions.md's entry was then reworded to name renames and new items.

- **A rename moves the sizes with the name** (`FolderSizeCache.rename`): each node at the old path takes the new name in the same folder, so the folders inside follow at no cost and keep their measurement numbers, and a later delete or new item inside is still exact.
  Several moves go in two steps, first each to a name no file can have (it holds a NUL byte), then each to its new name, so a swap or a cycle moves each size once.
  A pair not in one folder, or one path inside another's, is forgotten at both.
  Only a rename of several in which every item finished, none was copied (a shared sidecar copied beside a renamed picture adds a file) and none nests in another moves sizes (`WriteEffects.renamesWithinFolders`); anything else forgets, as an item skipped may have been moved aside and put back, which nothing in the result says.
  Sizes a walk stored while the rename ran, at or inside either name, are forgotten first, and a Calculate Size waiting its turn lets go of the size from before (`previousSizes`), so it can't take the difference from a folder that had the name before.
- **New Folder, New File and Paste as File add the item to the folders above** (`adjustForAdditions`): the item's size is read in the step that already reads its id for Undo.
  A new folder is stored as empty under the measurement of the folder holding it; without that, the automatic measurement would measure it, find no size before, and forget every folder above, undoing the gain.
  A folder above whose disk isn't the item's is forgotten (a disk mounted on it since).
- **Not done: Paste and Duplicate of files.**
  A pasted file's size is known only by reading it after the copy, one read per item in the write engine (a round trip each on a network share), and since reuse, forgetting the folders above a pasted file costs only a short walk.
  decisions.md says so ("Paste, Duplicate and moves still forget").
  A move, a merge, Undo and Redo forget as before.

The random-sequence test drives the store as `FolderSizeJobs` does, on a real disk in a temporary folder: renames of one and of several (swaps, cycles, case-only), New Folder, New File, deletes and measurements again, each checked against a fresh walk: a size may be missing, never wrong.
It also checks that what should be kept is, so it can't pass by forgetting everything.

## 5. Always, While the Info Panel Is Open, Never (2026-12-16)

The owner asked for three choices in place of the on/off setting, and for its text to say plainly that it worked only with the Info panel open.
Always measures what the Info panel would (option A): the selected folders, or the folder on screen when nothing is selected, whose walk fills its Size column, only in the active pane ("It is the setting for the whole app"), with the same limit (the home folder, folders in it, apps anywhere).
Two decisions.md entries followed, in the owner's words: "Folder sizes are best effort, and not kept live" lost "measured when asked", and "What the app measures by itself is what the active pane points at, never every folder it lists" is new.

- **Two saved fields, not one three-way value**: `autoCalculateFolderSizes` stays ("measured by itself at all") and `autoCalculateFolderSizesAlways` is new.
  A file written by a 3.x release is read by every later 3.x, and an older build writes back what it doesn't know as it read it: 3.3 reads only the first field, so Always means the panel's to it and Never off, and what 3.3 changes the new build follows.
  A single new value would leave 3.3 reading a stale field the new build no longer writes.
- With the panel closed, Get Info's item doesn't count (the closed panel no longer shows it), nor the folder on screen over search results or a Trash listing other disks, where the status bar shows no size and no Stop.
  A tab not yet read (restored at launch, merged in) measures nothing.
- **Not built: a folder inside one being measured keeping its last size.**
  Both design reviewers found it needs more than it gives (a repaint when the folders measured change, for the folders inside them; the last folder inside flashing "--" as its parent's walk ends), so the row reads "--" for that moment, as with the panel open.
- **Always's costs**, raised by the reviewers and accepted while the owner was away, as Always is chosen by hand: a walk of the home folder at each launch into it, rows reordering in a list sorted by Size as sizes arrive, and a front window's walk not giving way to an unrelated Calculate Size.
- **Measured** with `scripts/stalls.sh` (the List, `~/zz-test-templates`, two runs each), While the Info Panel Is Open against Always: the biggest main-thread block at launch 493 against 489 ms; going in, back, Back and Forward and filtering the same or less.
  Launch settles at 3.2 s instead of 0.7 s with Always, as the walk of the folder on screen fills the sizes in, with no larger block.
- Many quick folders measured one after another (53 apps selected) never showed the stop ring, each ending before its 0.3 s; the next folder of a run now starts as the one before ends, so the ring shows through the run and Stop ends it.
- The double-click fault the reviews found here (rows moving between the two presses as sizes arrive, opening the other item) was older and was fixed on its own: a second press on another item is a click of its own, the pane counting a run's presses itself.

## Left open

- A folder corrected by a measurement again holds sizes of two measurements, so measuring the same folder inside a second time forgets the folders holding it rather than correcting them; they are measured again when next asked for.
- A Replace on a disk without a Trash, staged then skipped at its prompt while a walk measured the folder, leaves the staged copy counted (contrived: three things at once).
- A reused size's `partial` marks stay above it until a size is asked for (nothing shows `partial` yet).
- Two jobs for one folder when a window starts it from within a promoted walk's end: two full walks, right sizes.
- Tagging a "._" disk's own top folder checks `/Volumes`; a tag on a link to an item on such a disk checks the link's folder.
- With Always and the panel closed, a bundle opened as a folder outside the home folder isn't measured until the panel opens (its kind isn't read); several folders selected while the Viewer shows several, or Compare, are not measured; a very large selection is sorted at each update.
- The tracked ones are in [state/tech-debt.md](../state/tech-debt.md) and [state/known-issues.md](../state/known-issues.md) (Stop just as a walk finishes; only the home folder's Trash measured).
