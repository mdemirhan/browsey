# The write engine's durability

How the write engine keeps a crash or a power cut from losing a file: when it writes copies and its journal out to the disk, what that costs, and how a copy a crash left is taken away after the start.
What the person meets of each is in [behavior/file-operations.md](../behavior/file-operations.md).

> **Not a decision.** This file records how the write engine keeps files safe and why;
> it binds nothing.
> The owner's decisions are only in [docs/decisions.md](../decisions.md).

## Copies written out before their originals go

- **A move to another disk flushes its copies before it deletes the originals.**
  Copied, an item may be only in memory or in the drive's cache;
  deleted then, a power cut leaves it nowhere.
- **Files moved one by one, and those of a folder merged into one that is there, are flushed once, at the end of the paste**, however it ends: one flush for each disk they went to (`sync_volume_np`, some 30 ms).
  Their originals go only then, each after the same checks, so a crash part way leaves files in both places and loses none.
- **A folder is flushed once, whole, when it is in place;
  a file put in place of another is flushed on its own** (`F_FULLFSYNC`).
- **A disk that can't be told to flush** (some network disks) is left to itself.
  A copy that fails to be flushed keeps its original and says so.
- **Why at the end and not each file as it is copied**: a flush of each file took 4 ms, against the 0.07 ms a small file takes to copy.

## The journal written out

- **The journal entry that guards a moved item's only copy is flushed**, once per Replace;
  other journal entries aren't, for speed.
- **A rename of several items flushes the entry written before items in the way are moved aside under hidden names**, once for each folder depth that has such names (about 9 ms each), as a power cut could otherwise leave one of them under a hidden name nothing tells of.
  Written again after its depth, it isn't flushed.
- **A rename of several items records one disk in its entry**, which after a crash tells an item whose disk is away from one that is done with.
  An entry written by a build from before renames were held to one disk is recovered as it was then: its items are kept only while another disk is where the first item's folder was.
- **A copy made under a hidden name is written in the journal only when it is 32 MB or more**, as a paste's is;
  a sidecar's copy, made by a rename or New Folder with Selection, never is.
  A crash in the moment between the copy and its rename (about 0.15 ms) leaves a few hidden kilobytes beside the picture, while journaling each copy (measured 0.28 ms on top of the copy's 0.2 ms) would double the time of a rename that makes hundreds.
  One journal write for all of a write's copies, about 0.3 ms a write, would cover them.
- The gaps that remain are in [known-issues.md](../state/known-issues.md).

## A move to another disk, not finished by recovery

- **The journal's mark that a copy is whole is written while the copy is in its disk's cache**, as that disk is written out only after the copy has its name (`removeMovedSources`).
  Its journal is on the startup disk, so after a power cut, or with the other disk pulled out, the journal can say whole while the disk kept less.
  Recovery once put such a copy in place and said "It is in “dst” now, and the original is still in “src” too", or took the item it was to replace for it, and the person could take the whole original for a leftover (reproduced at the recovery level, 2026-12-12).
- **So recovery never puts a move's copy in place** (`movingCopy`, now on a file put in place of another by a move too).
  A copy still under its hidden name means its original hadn't gone: originals go only after the disk is written out with the copy under its name.
  A copy the journal says was whole goes to the Trash, under a visible name; one not yet whole goes quietly; either is kept beside its place under a visible name when its original is gone from its source.
  Something at its place with its original still at its source is only told of.
- **Weighed and not taken:**
  - Flushing the other disk before the copy is marked whole, as well as before its originals go: certain, but one more flush for each folder moved, measured on this Mac at 42 ms to the startup disk, 10 ms to an APFS disk image and, on exFAT and FAT images, 0.09 ms for each file on the disk, whatever is waiting (180 to 195 ms at 2,000 files).
  - Recording the boot each entry was written in, and being careful only after a restart: it misses a disk pulled out while the Mac stays up, which loses the same writes.
- **What it costs:** a Browsey crash in the moment between a copy marked whole and its rename leaves the move undone, its copy in the Trash, where it once finished it.

## A copy a crash left, removed after the start

- **What must come first is done before any window can write**: a moved item put in place or back, a complete copy put in place, part of a large file removed.
- **A Replace's or a folder's unfinished copy whose original is in place is left at the start**, and removed by the retry a minute later, off the main thread and while nothing else is written.
  Removing a folder of thousands of files on a slow or network disk held the start, with no window, for minutes.
  The copy's hidden name is its own, so nothing written meanwhile meets it;
  it takes its room on the disk a minute longer.
- **The removal gives way.**
  A write the person asks for meanwhile stops it and starts at once, with no "busy" alert (a paste stops it as its review starts), and quitting stops it without waiting for it.
  What is left of the copy stays under its hidden name with its journal entry, and a later retry, or the one after the next start, finishes it.
  So nothing else is written while it removes, but for the one item it is on when stopped, inside the copy's own hidden folder, which nothing the person asks for writes into unless they act on the hidden copy or the folder holding it.
  A removal that couldn't be stopped refused every write with a "busy" alert naming work no window showed, and held Quit up to 15 s.
- **Before any of a complete copy goes, the journal marks it as not whole**, so what a stop leaves is never put in place.
  A retry that can't write that mark (most often a full disk, which the copy may be what fills) removes the copy without giving way.
- **What was decided at start holds on the retry and at the next start**, the copy marked as not whole in the journal: a copy whose place was taken then is removed, though its place was emptied since, as an item taken away from there meanwhile isn't the Replace's own going to the Trash.
