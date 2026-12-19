# File operations and the clipboard: how they work

Copy, move and Replace, what protects files while they run, Undo, folder sizes, the clipboard, Paste as File, Copy Contents, Share, Convert Images, tags, sidecars, and aliases and symbolic links.

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../decisions.md).

## Copies, moves and Replace

### What a write made is named as its disk holds it

A paste, a rename, a rename of several, New Folder, New Folder with Selection, New File, Paste as File, Duplicate, Make Alias, Convert Images, Compress, Extract and Undo name each item they made as its disk keeps the name: as made on APFS; on Mac OS Extended (HFS+), exFAT and FAT32 as the disk answers for that item (HFS+ decomposes accents by a table of its own; exFAT and FAT32 keep the spelling the item was made by).
So what a write made is selected and named in its row, and Undo finds it, however its disk stores an accent.
A name with nothing beyond ASCII is never looked at again, and on APFS nothing is asked; on HFS+, exFAT and FAT32 the disk is asked once for each such name (`MadeNames`).
A folder merged into one already there that the disk spells otherwise (another case, another encoding of an accent) is named, with what went into it, as the disk spells it: the disk is asked once for each folder merged into.
A disk of any other kind (a network share) is taken at its word; the pane then asks the disk what it names a path the write gave in its folder that no row is spelled as, so it is still selected.
So it does for a path in a folder the write spells with an accent encoded otherwise than the folder on screen: the disk is asked for the item, folder and name, and it is selected and named in its row when the disk says it is in the folder on screen, and not where the other spelling is another folder (a twin a share or FAT32 keeps).

### A full disk ends a paste

The first "no space" error stops the run, the rest is "Not started", and a partly copied folder is not put in place.
There is no free-space check before a paste starts yet: [plans/free-space-check.md](../plans/free-space-check.md).

### A file moved to another disk goes even if the disk refused an extended attribute

A refused attribute is skipped on purpose (most files carry `com.apple.provenance`, and FAT and exFAT refuse many);
only a resource fork that can't be written fails the copy.
An attribute that fails for lack of room or a disk error (`ENOSPC`, `EDQUOT`, `EIO`) fails the copy too: on a full FAT or exFAT disk the "._name" file that holds the attributes can't be made, and skipping it would lose a file's tags and comments with its original.
A copy that fails over an attribute or the fork removes the file it had made, so no empty file is left under the item's name.

### A copy is checked for its source's whole resource fork (`browsey_check_resource_fork`)

A copy that reports success with less of the fork than its source fails, with ENOSPC when the destination hasn't the room, EIO otherwise, and is removed as any failed copy.
The check stays as copyfile was once seen to report success with no fork at all on a full disk ([records/behavior-not-built.md](../records/behavior-not-built.md)).

### A move to another disk is written out to that disk before the original is deleted

Copied, an item may be only in memory or in the drive's cache;
deleted then, a power cut leaves it nowhere.
So an original goes only once its copy is written out to the disk it went to, and a crash part way leaves files in both places and loses none.
Files moved one by one, and those of a folder merged into one that is there, are written out together at the end of the paste, however it ends;
a folder is written out once, whole, when it is in place, and a file put in place of another on its own.
A disk that can't be told to flush (some network disks) is left to itself, and a copy that fails to be written out keeps its original and says so.
A file that can't be opened to be flushed (one its owner may not read) is written out with the whole of its disk, and one that isn't there, or any other failure to open it, is a failure to write it out: never its folder's flush in its place, which would leave the file's own data unwritten.
While this runs the progress card says "Finishing…" and the Activity list "Finishing", as Stop no longer stops it and a slow stick can take long;
the paste says so once, before the first flush, and only when it has such originals to remove.
How each is written out, and what it costs: [records/write-engine.md](../records/write-engine.md).

### A folder that goes whole or not at all stops at its first failed item

A folder moved to another disk, and a Replace's new folder, copy nothing more once an item failed, so a 200 GB folder isn't copied for one file too large for the disk;
the hidden copy is cleared away and the result names that item.
It goes whole or not at all, as a folder left half on each disk is harder to follow and to undo.
A plain copy goes on and is put in place with its failures named.

### The journal entry that guards a moved item's only copy is flushed to disk

It is flushed once per Replace;
other journal entries aren't, for speed.
It covers a rename of several items too: the entry written before items in the way are moved aside under hidden names is flushed, as a power cut could otherwise leave one of them under a hidden name nothing tells of.
A move to another disk by copy (a folder, or a file put in place of another) keeps its journal entry until the originals are gone, so after a crash in between recovery says what was left of the original and where.
Which entries are flushed, and what each costs: [records/write-engine.md](../records/write-engine.md).

### A move to another disk cut short is never finished by the next start

This holds for a folder, and for a file put in place of another.
A power cut or the disk pulled out before the copy was written out to it can leave the copy short or missing, though the journal, on the startup disk, says it was whole ([records/behavior-not-built.md](../records/behavior-not-built.md)).
So recovery puts nothing in place, says only what it knows, and settles only the step left half done:

- **The copy is still under its hidden name**, which means its original hadn't gone.
  A copy the journal says was whole goes to the Trash, named "<name> copy", and the person is told: "“F” was being moved into “dst” when Browsey stopped, and wasn’t moved: it is still in “src”. What had been copied is in the Trash."
  When nothing is at the copy's place, a sentence adds that an item it was replacing may be in the Trash: the journal doesn't say whether it was a Replace.
  A copy not yet whole goes quietly, as any copy cut short.
  The Trash, not removal, as the copy may hold the only one of some originals.
- **The Trash refuses it** (a disk without one, a locked copy), **or its original can't be found at its source**: the copy is kept beside its place as "<name> copy", whole as the journal says or not, and the person is told where, and that it may not be complete.
  A folder is made its owner's alone first, as its own access rules come only with its going in place; one whose permissions can't be changed stays hidden and written down, and the person is told.
- **Something is at its place and its original is still at its source**: nothing is moved, and the person is told: "Keep what is in “src” until you’ve checked “F” in “dst”, which may not be complete."
  What is there may be the copy, whole or short, or the item it was to replace.
- **Its source's disk isn't connected**: nothing is touched, and the entry waits for that disk.
  A source whose folder is gone from a disk that is connected (the startup disk, or a disk under /Volumes that is mounted) counts as not found, and the copy is kept beside its place: it would otherwise wait, unseen, for good.
- **The Trash refuses it as the disk has none**: no sentence about a replaced item in the Trash, as on such a disk it went for good, as the person agreed.
- **The folder its copy was in is gone from its disk** (moved or renamed meanwhile): the person is told where to look for the hidden copy, as for a moved item.

This is done at start, before any window can write, as a moved item is put in place: the person could change the original or its folder before the retry a minute later.
A copy whose disk was away at start is seen to by the retry once it is back, and what fails there is told too.
A move whose copy can't take its name after the item it replaces went to the Trash (or was deleted, where there is no Trash and the person agreed) keeps its original, clears its copy away, and says so; it isn't left for the next start to put in place.
The gaps that remain are in [known-issues.md](../state/known-issues.md).

### A journal entry this build can't read is kept, and never acted on

It is kept as a newer version's settings survive a save by an older one ([code.md](../process/code.md)).
An entry of a kind a newer version added, or of a shape it changed, is written back as it was read, after the others, at every save, and recovery and its retries never see it.
An older build would otherwise erase it, leaving the item it guarded under a hidden name nothing tells of.
Inside an entry this build reads, a field it doesn't know is not kept, as for a setting.
Builds from before this keep nothing they don't read.

### A copy a crash left that only needs taking away is removed after the start, not during it

What must come first (a moved item put in place or back, a complete copy put in place, part of a large file removed) is still done before any window can write;
a Replace's or a folder's unfinished copy whose original is in place is removed a minute after the start, off the main thread, as removing a folder of thousands of files on a slow or network disk would hold the start, with no window, for minutes.
The copy's hidden name is its own, so nothing written meanwhile meets it;
it takes its room on the disk a minute longer.
**The removal gives way**: a write the person asks for meanwhile stops it and starts at once, with no "busy" alert, and quitting stops it without waiting for it;
what is left of the copy is finished later, and never put in place.
How it is removed, stopped and finished: [records/write-engine.md](../records/write-engine.md).

### A rename of several items is of one disk

The journal entry that guards a rename records one disk, which after a crash tells an item whose disk is away from one that is done with ([records/behavior-not-built.md](../records/behavior-not-built.md)).
The Rename sheet says "These items are on more than one disk.
Rename them one disk at a time." as soon as it has checked the items, with Rename off and Return doing nothing, the new names still shown;
the rename itself refuses with the same words whatever asked for it, before anything is moved aside, written down for recovery or kept for Undo.
An item is on the disk of the folder it is in, a link to that folder followed;
a folder that can't be read counts for no disk, and its items fail for their own reason.
The sheet judges every item it was opened on, also those the settings would leave unchanged, as it says so before any setting is typed;
the rename judges the items it is asked to rename.
Several folders of one disk are renamed together.

### Stop ends a write still waiting on its disk

Rename, New Folder, New File, Paste as File, Move to Trash, Delete Immediately, New Folder with Selection and the Rename sheet first look at their items on the disk, holding the one write slot so nothing starts meanwhile.
On a share that stopped answering that look can wait for as long as the share takes, and every window's writes are refused as busy.
Stop on the window's card (it shows after a moment, as for any write) ends the wait at once, and so does closing the window: nothing was changed, the slot is free for the other windows, and what the disk answers later is dropped.
Tags and permissions are changed during that look, so Stop doesn't end theirs.

### A write refused while Finder empties the Trash says so

Empty Trash is Finder's: Browsey asks Finder to empty every Trash and holds the one write slot until Finder says it is done, so nothing Browsey puts in a Trash meanwhile is erased with it.
Browsey shows no card for it, as only Finder can stop it; a write asked for meanwhile, in any window, is refused with "Finder is emptying the Trash. Try again when it has finished." in place of the usual busy notice.

### A disk mounted in a folder is never replaced

A folder on another disk than the folder holding it is where a disk is mounted (a share at `~/mnt/server`, a disk image at a mount point of its own).
Replacing it would put the whole disk in the Trash, or, where there is no Trash and "delete for good" was agreed to, delete every file on it.
The paste review doesn't offer Replace for it ("Can’t replace: It is a disk mounted here."), and the paste refuses it again when it gets there, before anything is moved aside, as the disk may have been mounted since;
the pasted item stays where it was.
It costs one look at the holding folder for each folder replaced, and nothing for a file.
The review counts the folder a disk is mounted on as one item of the folder that holds it, and neither its counts nor the paste's look inside go into that disk;
only a pasted folder of the same name is still compared with it, as merging into it needs.
Merging into such a folder works as into any other;
a folder that holds one further in is still offered, as the Trash takes it with the disk inside.
With no Trash, a folder with a disk mounted further in is refused with nothing deleted and a message naming the disk, found by the locked-item look every delete for good makes after its question.

### What a later try of leftover work finds is told as at start

A move found in place, a rename put back, a folder put in place: shown under "Work was cut short when Browsey last stopped", in a dialog of their own.
Each message is told once, so an entry whose record can't be removed doesn't repeat itself every minute.

## The paste review

### A conflict's row says what both items are, whatever is chosen, and what happens to it

It says so in two lines, whatever the choice, Skip included.
The first line is the glyph and the name, indented by depth up to 6 levels, with the folder it is in after it where deeper ("in a/b/c/d/e/f/g"); where both are kept, the name it gets follows in blue ("notes.txt → notes copy.txt").
The second line has three columns under headings over the list: "What happens" in a word, in the color of what happens (Adding green, Skipping gray, Keeping both blue, Merging purple, Replacing red); "From “Downloads”" (or "Being pasted", "Being moved" when the items come from several folders) and "In “Photos”", each item's size and date, a folder its number of items, a package or a symbolic link its kind and date.
The columns start where a top-level name does, for every row, and stop at the widest choice, so they line up with the headings.
Only two plain files are compared: a green ↑ after the newer one's date, a gray "=" after the pasted one's where the two look the same; newer by the paste's own tolerance for dates (the one Replace if Newer uses, a second where the disks give none), so a row and Replace if Newer never disagree.
A third line, across the row, says what the choice does where the word doesn't: where a merge puts what is new ("Adds 4 files and the folder “Day2” to “Photos/Trip” and keeps its 2 other items. 2 with the same name are below.", counting what it adds directly inside it, a new folder named only when it is the only one, and what it keeps as everything only there, nested items included, less what a folder inside of the same name says on its own row (a package on both sides is one item, nothing inside it counted)), what Replace takes, in red ("The folder in “Photos” goes to the Trash with its 5 items. 2 of them aren’t in the one being pasted (“kept.txt” and 1 more)."), what Skip leaves of a folder, why Replace if Newer leaves an item, where a moved item left out stays, and why Replace isn't offered.
A row being replaced is tinted red.
Its choice is at the right, by the first two lines.
The words and every case are in [records/paste-conflict-wording.md](../records/paste-conflict-wording.md) ("Words").

### The "For all conflicts" buttons are Skip, Add Missing, Keep Both, Replace if Newer and Replace All

They come each with a line under them saying what it does, naming the folder pasted into.
The line has "Show N new items" at its right; where the label and the buttons don't fit on one line, the label goes above them.

### The top counts how the files of the same name compare

"Of the 20 files with the same name, 12 look the same, 5 are newer in “Downloads” and 3 are newer in “Photos”." ("newer where they come from" when the items come from several folders), at any depth ("counting those inside folders"), with two or more; "both" or "all 5" where all are of one kind.

### The footer's first number is everything pasted

"14 items will be pasted, 6 of them with a “copy” name, 1 folder merged".

### A name too long for its row is cut in the middle

It is cut as Finder cuts it, so its end and its extension stay.

### The footer counts what Replace takes

It walks the choices into merged folders: "3 items in “Photos” will go to the Trash, 1 of them a folder with 5 items. Undo puts them back."
Undo is named only where it can take the Replace back: not for a move to another disk, nor where the folder pasted into has no Trash.
There, every line says what Replace deletes, and that the person is asked first, as the paste asks before deleting anything for good.

### The sheet grows with the window

It is as wide as the window less 48, up to 900.

### Return presses the sheet's start button wherever the keyboard is in it

This includes the "For all conflicts" bar, as in a macOS dialog; on another button or a link Return presses that, and on a row's choice menu it does nothing.
Never when the start replaces something, which takes a click.

### The list makes views only for the rows on screen

It makes them for a margin of 400 pt around them too, reusing them as it scrolls; every row is measured, by a view kept out of the window, so the list is as long as all its rows.
Thousands of row views held the main thread for seconds ([records/behavior-measurements.md](../records/behavior-measurements.md)).
"Show all" lists the rest after the first 300.
Tab goes round the bar, the rows' choices in the list's order, "Show all" and the buttons: into the list it lands on the first row's choice, Shift-Tab on the last's, scrolled into view.
The keyboard stays with its row as rows come and go above it, and goes back to the start button when its row, or "Show all", is gone.
A row's choice menu is measured once for each set of choices.

### One file already there is asked about in a wide alert

It asks as Finder asks: the same facts as lines, then what Keep Both and Replace do.

### What the review asks of the disk off the main thread

Whether the folder pasted into has a Trash, on a thread of its own beside the analysis; Cancel ends the review without waiting for it.

## Replace if Newer

### Replace if Newer brings a copy up to date, and is offered only where dates can be trusted

A "For all conflicts" answer for copies and moves: folders merge, and a file replaces the one there only when its modification date is later by more than the disks can blur;
every other file is left as it is.
Copies keep their dates, so running it again replaces nothing.

- **The tolerance is the coarsest of the disks involved**: APFS 1 ms, exFAT 10 ms (measured), HFS+ 1 s, SMB shares 2 s.
- **It isn't offered at all on FAT**, which keeps local time with no time zone, so a daylight-saving change or a trip shifts every date by an hour, **nor on any other disk** (NFS, AFP, WebDAV, NTFS, unknown).
  The button is absent, and Help says why.
- **Packages aren't compared.**
  A package's date is its outer folder's, which stays as it was when something deeper inside changes, so a virtual machine or a Photos library changed in place would look no newer.
  Such a package is left as it is, with "Not pasted: Replace if Newer doesn’t compare packages.", and a move leaves the source package where it was;
  Replace can still be chosen on its row.
- **A clash of kinds is left as well**, and the result says "Left out: the one there is as new or newer (Replace if Newer)", as what Add Missing leaves says "Left out: an item of that name is there (Add Missing)", not "you chose Skip".
- It decides per file, inside merged folders too, and goes through Replace's own checks;
  a choice made for one row wins.
  What it replaces inside merged folders is undone as any Replace is.

## Undo

### An operation that can't be undone stays in the Undo history

What was done before it can still be undone, so an ordinary move to a USB stick costs no earlier Undo.
A move to another disk, a copy to a disk without a Trash, Empty Trash: each is kept where it happened, with what it was and why it can't be undone, and the Undo History list shows it there, dimmed, with a lock.
An extract of several archives of which one is taken apart on a disk without a Trash can't be undone as a whole, as a paste that puts anything on such a disk can't: an Undo that took the others to the Trash would leave that one and say nothing of it.
Undo that meets one undoes nothing and says so in a toast, once;
the next Undo takes the operation before it, as stepping past it silently would undo something not meant.
Until then Edit ▸ Undo reads "Can't Undo" and stays on.
Once passed, the entry is listed under its own heading, "Can't Be Undone", above the Undo heading, so the Undo heading sits over what Undo takes next.
An operation undone past such an entry must find the very item it acted on, not another of the same name and kind, and is refused otherwise, as the operation in between may have put another item there.
Operations after every such entry, and Redo, still take an item of the same kind under the same name, for a document another app saved by replacing its file;
an item with no id (FAT, exFAT) goes by kind, as there is nothing else to go by.
Undo looks for what it must ask about as it starts and again just before it acts;
the second look refuses to number a name taken in between.

### A merge is undone item by item

A folder pasted into one of its name already there is one Undo, named for the folder picked ("Move of “Photos”"), and each item it put in is undone on its own, as an item picked would be: a copy goes to the Trash, a moved item goes back, a Replace inside puts back what it replaced, and a folder merged inside is a merge of its own.
One changed or gone since is left, and said, and the others are still undone.
A folder a move took every item out of, and so removed, is made again where it was before its items go back, with its tags and Finder's information, its access rules, mode, flags and date;
refused, with its items left where the merge put them, when another item has its name there now or the folder it was in is gone or another.
It has a new file id, which every other Undo and Redo then knows it by.
Redo merges again, and removes that folder once nothing is left in it but Finder's view settings.
Left out: the folder's creation date and Finder's view settings for it, which a merge deletes with the folder;
a merge onto another disk, which can't be undone as any move there can't.

## Folder sizes

How folders are measured, as planned and built, is in [records/folder-sizes.md](../records/folder-sizes.md).

### A folder's size always says its size on disk

It says "2.7 MB (2.7 MB on disk)" too, in the Info panel and wherever a folder's size shows, as a file's Size in the Info panel always does.
It shows even when the two read the same, so every folder has it: one of many small files takes more room than it holds, one of a few large files about the same.

### Calculating a folder's size is best effort

What can't be measured inside the folder (a sub-folder gone, replaced, renamed or unreadable, one reached through a folder swapped for a link, a listing broken part way) is left out, and the size of the rest is shown;
a measurement fails only when the folder itself can't be measured, as in `~` and `~/Library` apps change files all the time.
Folders without permission to read count as empty, as in Finder;
hard links are counted each time they are met, and iCloud files not on the Mac as they are.
The code keeps whether each size is complete and why, with nothing shown for now.

### A folder size asked for is never stopped by another request

Calculate Size on a second folder waits for the first: both were asked for, and Finder measures both.
Only Stop, closing the window or quitting end it early.
A write by the app under it lets it finish;
the folders that hold the change are given their size but not kept, and are measured again when next asked for: one the app measured by itself is asked about again as it ends, so it isn't taken as known, and the Info panel measures it again.
Asking again for a folder being measured or waiting, Recalculate included, joins that measurement, whose answer is as fresh as a new one's;
only an automatic one that is taking sizes stored inside (below) is stopped instead, and the folder walked whole.
At most 10 asked requests wait for the whole app, a run of several folders counting as one;
past that the oldest waiting one is dropped, never the one running, so a burst of requests doesn't keep the Mac walking long after they stopped mattering.

### Calculate Size measures again, one folder or several

It does so though it walks a large selection again.
A folder being measured or waiting is left to finish, but for the one the window measures by itself, which is asked for first in the same run, its walk becoming a walk of everything.
The Info panel's Calculate, shown only while a size is missing, measures only what is missing, walking it whole;
its refresh button measures all again.

### A size asked for walks the whole folder; one the app measures by itself takes the sizes stored inside it

This is in [decisions.md](../decisions.md).
Going down from the folder, a sub-folder whose size is stored, measured on the same disk, is counted with that size and not walked; so after a write in `~/Documents/Work`, going back to `~` lists `~`, `~/Documents` and `~/Documents/Work` and walks what the write made, rather than the whole home folder.
A size asked for (Calculate Size, the refresh buttons, Calculate where a size is missing) gives the walk nothing to take: it walks everything, is never answered by a walk that took stored sizes, and stops one of the same folder that is under way.
A walk that took stored sizes answers only the measurements the app makes by itself, and, once it ends whole, what it took joins its measurement, so a delete under it is still taken off the folders above.
An automatic walk that gave way takes what it stored before it stopped.
A size the store forgets, by a measurement that couldn't give the folders above it the difference or by a write (a tag on a disk that keeps it in a "._" file, which the windows aren't told of as a write), has every window ask for it again, so none goes on showing a size the store no longer has, but for one the window's automatic measurement is about to replace (below).

### The status bar measures folders only when asked, from the size's place

Where a size isn't known, "Calculate size" in the accent stands where the size will be ("17 items · Calculate size"), so the line is no wider than once it is measured: it measures what is missing, the folder on screen with nothing selected, else the selected folders.
A size with a measured folder in it has a small grey refresh button after it ("Calculate Size Again"), which measures them all again.
A size that failed offers Calculate size again, why in its tooltip.
A disk's top folder, and a disk selected, have neither Calculate size nor the refresh button: either would walk the whole disk, and the Info panel says how much of it is used.
Search results and a Trash that lists other disks' items have no size, so nothing there.
The status bar, always on screen, starts no measurement by itself;
only the window's automatic measurement does (below).

#### A measurement keeps the status bar's line still

While the same folder or selection is measured, its size stays as it was, updated in place when the new one comes, and only the 14-point control after it changes: once the measurement has run 0.3 s, the refresh button becomes the stop ring, a thin ring turning around a small ✕ that stands still, as large and as faint as the arrow, in the accent under the pointer, dimmed while it waits for another folder.
So a quick measurement shows only its new size, and nothing else changes.
Where there was no size (Calculate size, or other items), Calculate size stays as it was for that moment, then as plain text with the ring after it;
there is no "Calculating…" or "Waiting…" in the status bar, search results' line included.
A click on the control still standing there in that first moment joins the measurement under way, and starts nothing again.
The ring is the Stop of every measurement, whoever started it, and ends it as any Stop does ("Stop means stop", below).
The Info panel's size row does the same for the item it shows, and its Calculate stays through that first moment too;
the item's last measurement is kept by the panel's model, so its subtitle, Contains and Size's Copy stay as they were until the new one comes, and another item starts from its own state, with nothing of the last one's.
A folder's stored size is read for them at once, in memory, not with the batch the lists ask in on their next turn, so a subfolder of a folder just measured doesn't show Calculate size for a moment before its size on each click.

### Settings → General ▸ Calculate folder sizes automatically

The choices are With Info Panel (at first), Always or Never.
One value for the whole app, as how the app behaves everywhere.
Each window measures by itself what its Info panel describes in the active pane: the folder selected, the folders among several selected from the top of the list down, else, with nothing selected, the folder on screen; only the home folder, folders in it, and bundles anywhere (apps, a Photos library), so a disk is never walked by browsing to its top.
With Info Panel does so while the panel shows, in the window or in its own window;
Always with the panel closed too, so the status bar and the Size column show the sizes: the walk of the folder on screen gives every folder in it a size, so opening `~` fills its Size column;
Never measures nothing by itself, and Calculate Size and the refresh buttons still do.
With the panel closed, Get Info's item is left for the panel's return and the selection measured, as the status bar shows it, and over search results or a Trash listing other disks the folder on screen isn't measured, as the status bar shows no size there, nor a way to stop it.
The other pane waits until it is the active one, so a window walks one folder at a time.
A tab behind another, a minimized window, and a tab not yet shown (restored at launch or merged in, waiting unread) measure nothing.
It is kept as two keys, `autoCalculateFolderSizes` and `autoCalculateFolderSizesAlways` beside it, as a 3.3 build reads only the first: to it Always is "while the panel is open", and what it changes there this build follows; Never writes both off.

### Folder sizes the app measures by itself give way

An automatic walk (the window's own, above) of a window not in front stops for any size asked for and for the front window's automatic one, and waits again while its window still describes that folder;
a tab behind another or a minimized window drops its walk, and a request whose view moved on or closed leaves the queue: a window not looked at shouldn't make the one that is wait.

### With several folders selected, the app measures each by itself

When the window measures by itself (above), the selected folders in the home folder and the bundles anywhere are measured one after another, from the top of the list down, once the selection has stayed 0.5 s: the panel sums the selection, and a selection's size waiting on Calculate would go against the setting.
One automatic walk at a time, so the window still has one automatic request and the rules above hold for each folder.
The next folder starts as the one before ends, as in a run of Calculate Size, so one of them is always being measured until the run ends: the status bar's stop ring shows once the run has gone 0.3 s, however quickly each folder is measured, and stays until the last one ends, and a Stop at any moment ends the run.
A folder being measured stays measured while it stays selected.
Stop on any of the selected folders, one the app measures by itself or one asked for with Calculate Size or the refresh button, ends the rest until the selection changes, and what was stopped isn't started again: Stop means stop, so a size asked for and stopped isn't measured again by itself a moment later.
The same folders in another order (another sort, or a size arriving in a list sorted by size) are no change: a Stop stays, and the rest are measured in the new order without waiting the 0.5 s again.
A selected folder whose size is forgotten after a change under it is measured again by itself, whoever measured it before.

### A size forgotten after a change stays shown until the automatic measurement replaces it

A window keeps a folder's last size when the store forgets it, out of date, and shows it only while that window's automatic measurement is going to measure the folder (above).
It shows wherever that folder's size does in the window (the Info panel, the status bar, the list's Size column), as a size measured again does: so back in `~` after a paste in `~/z-tmp`, `~` shows its last size and the refresh button at once, not Calculate, and the new size takes its place once measured.
Anywhere else it reads as no size, as nothing would replace it: a list row not selected (a folder inside the one being measured among them, as its measurement may end without it), the panel closed unless the choice is Always, a hidden tab, Never, a folder outside the home folder.
It goes once the measurement is called off (the panel moved on, Stop on any of its folders, a failure) or the folder itself changed, and a size the store has again replaces it.

### The folder sizes measured are all kept, with no cap, until macOS says memory is very short

Then every one is let go and each folder is measured again when next asked for.
A size let go leaves the folders inside a measured one without sizes until it is measured again, so none goes on a warning, and no count or age lets one go, though a measurement of the home folder keeps hundreds of thousands.

### Folder sizes changed outside the app stay as they were measured

They stay until measured again;
the app's own writes still adjust or forget them.
An item dragged to another app (Finder, the Trash in the Dock), once gone, is taken as a delete of an item whose size isn't known: the folders that held it, and the Trash for a drag there, are forgotten and measured again.
An automatic measurement walks only what has no size stored, so it doesn't catch such a change elsewhere: asking for the size does.

### The app's own writes forget only the folder sizes they changed

A delete takes the item off the folders above where their measurement is known to have counted it, and forgets them otherwise.
New Folder, New File and Paste as File add the item to the folders above in the same way, on the item's disk, and a new folder is stored as empty, so it shows Zero KB at once and what is made in it next is added too.
A rename, or a rename of several with every item renamed and no sidecar copied, keeps each folder's size, and those of the folders inside it, under its new name, names swapped among them or not, and keeps the folders above, whose totals it doesn't change.
What a walk stored while the rename ran, at, inside or above either name, is forgotten rather than kept or moved, as it may have missed the item between its two names, or seen the names already swapped.
A Calculate Size waiting its turn doesn't then take the size from before for the difference it gives the folders above.
A paste, Duplicate, Copy To, Move To, Extract, Compress, Convert Images, Make Alias or Make Symbolic Link, or a rename of several with an item skipped or a sidecar copied, with no item failed or stopped and no folder merged into one already there, forgets what it placed or renamed and the folders holding it, not the sizes of what was already in the folder it wrote in;
a copy keeps its originals' sizes, and an item skipped for a conflict changed nothing.
A merge (Merge, Add Missing, Replace if Newer of a folder), or a write with an item failed or stopped, forgets the folder written into whole: a merge into `Photos` by the name `photos` on a disk that doesn't tell case apart says `photos`, and the size stored as `Photos` would stay.
Its Undo, and its Redo, forget the folder holding the one merged into.
A folder a write takes items out of before it puts the folder in the Trash (an Undo of New Folder with Selection) is forgotten, not added to the Trash's size, as its size still counts them: the Trash is measured again.
A tag, Locked or Hidden forgets no size, except a tag on a disk that keeps it in a "._" file beside the item (FAT, exFAT, most shares), whose size a folder counts;
a change of the read and write settings forgets, as a folder may become readable or not.

### A folder size waiting for another says "Waiting…"

It says so apart from one being measured, so a long wait doesn't look like a slow walk.
In the Activity list a Calculate Size on several folders is one row, counting those done, with one Stop.

### While the Activity list is open no row changes place

So a press aimed at a row that went never lands on the next row's Stop.
A row whose item ended stays where it was, dimmed, saying how it ended, with no Stop;
what is new goes to the end;
only a measurement the app started by itself is taken out, as the Info panel shows its state already.
Opened again, the list shows only what runs.
The list shows six rows and scrolls past that.
The ring's count has no background at rest.

## New items

### New Folder with Selection (⌃⌘N) puts the selected items in a new folder, and one Undo takes it all back

⌃⌘N is Finder's key, and it works as Finder's does: the folder goes beside the items, takes the next free "untitled folder" name and opens for naming;
one Undo moves the items back out and puts the folder in the Trash, asking first only when something else was put in it since.
For items of the folder on screen only.
Each item is a rename into the folder, with no paste review;
an item that can't be moved is told of, and when none could the empty folder is removed again.

### New File makes a file from a template, with its own date

File ▸ New File offers an empty Text File and each plain, visible file of the Templates folder (`~/Library/Application Support/app.browsey.mac/Templates`);
Save as Template copies the selected files there, and is offered only for files whose name doesn't start with a dot, as New File lists none of those.
Only a template's contents are copied, so the new file is dated now and takes none of its tags, permissions or quarantine mark: a copy that can't run can't get past Gatekeeper.
The new file takes the template's name, numbered when taken, and opens for naming;
Undo moves it to the Trash.
New Text File has no key until one is set.

## The clipboard

### Each item on the clipboard keeps what it was put there for, and the clipboard can be added to

The design: [records/clipboard-shelf.md](../records/clipboard-shelf.md).
⌘C and ⌘X replace what is there;
Add to Copied Items (⌃⌘C) and Add to Cut Items (⌃⌘X) add the selection with that intent, so files are gathered from several folders and pasted together.
⌘V copies the copied ones and moves the cut ones in one paste, with one review, one progress card and one Undo.
Not built: Finder's way alone, with Cut dimmed for files, as it takes ⌘X from the people who use it.
Show Clipboard has no key to begin with: the toolbar's button opens the list, and Settings → Shortcuts can give it one.

#### Move Items Here (⌥⌘V, Finder's key and meaning) moves them all whatever their mark

So ⌘C then ⌥⌘V moves.
On a clipboard of cut items it does what ⌘V does, and stays on so the habit never beeps.
There is no key that copies everything.

#### Nothing has to be remembered

Paste's second line says what it will do ("Moves 4, copies 3"), the clipboard list is split by intent, Cut above Copied, and the toolbar button shows both counts.
One file has one intent: put on again with the other, it switches.

#### Each cut item follows its own rule

One renamed or moved in Browsey is followed;
one put in the Trash, deleted or moved outside the app leaves the clipboard.
A toast names it where nothing else says it went (its disk ejected, dragged to another app, erased by Empty Trash);
Move to Trash and Delete have their own toast, and a copied item leaves without one.

#### A paste that moves anything uses the list up

What it pasted, copied items too, comes off, and only what it didn't get to stays.
The items gathered are one job.
A list of copied items only stays, to be pasted again, as after Finder's Copy.

#### A folder and an item inside it are never both on the list

Adding the folder takes the item off, and adding an item inside a listed folder is refused, naming the folder.
When Use These in the same Add takes that folder off for another of its name, the item is still left off, and the toast says so without naming the folder ("“note.txt” left off with its folder"):
adding it would need its name weighed against the rest again.

#### A list built with Add and replaced by ⌘C or ⌘X can be put back once

It can be put back from the toast and then the clipboard list's footer, until the next Copy or Cut or a quit.
It is in neither the menus nor the palette, as no one looks for it once the moment has passed;
a list never added to is replaced without it.

#### Two items of one name are settled when the second is put on, never at the paste

The choices are Keep Both, Use This One or Don't Add, asked once for all an Add brings.
Names compare as most Macs' disks compare them, whatever their case and however an accented letter is stored.
Conflicts with what is already in the folder pasted into stay in the paste's review.

- **An item inside a folder the Add didn't put on after all keeps its place**, as it would have gone with the folder: one left off (Don't Add) or replaced by a later one of its name in the same Add (Use These).
  Its name was never weighed, so where an item the Add put on has it, one of the two is renamed on paste, and the toast names it.
  Under Don't Add it is the item added, as with Keep Both: what was there keeps its name ("Added “note.txt” to copy, renamed on paste").
  Under Use These it is the item inside, as the one added was meant to keep the name ("“note.txt” will be renamed on paste").

#### An item switched in the open list stays on its row

It stays with its new mark, and the list is in its parts again the next time it opens, so a second click doesn't switch another item.

### The system's clipboard keeps in step with the app's

[records/system-clipboard.md](../records/system-clipboard.md) has every case and what was weighed.
Three promises: files copied in any app paste in any other;
the clipboard button shows what ⌘V pastes;
copying text or a picture never takes files off the clipboard.
**No setting**: every case follows the same three promises, and a switch to keep the clipboards apart would bring back the friction this removes.
Not built: a setting on by default, to turn off if macOS asks before every read, as macOS's own Allow ends the question.

#### What puts files on the clipboard always writes the system's

Copy, Cut, the Adds, Put Back and Copy Again for Other Apps write every item's address, a folder's ending in a slash, and their names as text, as Finder writes a copy.
What only tidies the list (an item taken off, followed to where it went, Clear, a paste that used it up) writes only while the system's clipboard still holds the list, by its change count, and only when its files change: it never writes over something copied elsewhere since.
A switch between copy and cut writes nothing.
Writes run off the main thread, in the order asked for (an item per file), and one another app's copy came ahead of leaves that copy;
reading another app's files is off the main thread too.

#### Cut items are written too

Finder has no cut for files, so ⌘V there copies them and ⌥⌘V moves them;
one Finder moves leaves the list by "Each cut item follows its own rule".
Every item on the list is written, a shared sidecar to be copied (as a picture of it stays) among them, so Finder's ⌘V copies it with its picture;
Finder's ⌥⌘V would move it too, as Finder can't copy one item and move another.
Not built: leaving them out, which would leave something older for Finder to paste ([records/behavior-not-built.md](../records/behavior-not-built.md)).

#### Files another app copied take the place of the list, as copies, as a Copy would

Browsey looks when it becomes the active app, when the menu bar or a right-click menu opens, and before Paste, Move Items Here, the Adds and the list, never in the background;
a command waits for a look under way.
The menus offer Paste for files a look would take in, from the clipboard's kinds, before the look ends.
A folder and an item inside it keep the folder;
two of one name are kept as Keep Both, nothing asked;
their marks don't flash;
a list built with Add is kept for Put Back, and the toast says so ("3 copied in another app replaced the 7 you added", with Put Back).
What Browsey copied before a quit is taken in after a relaunch as copies, never as a cut.
Files that aren't there are not taken in.

#### Text, a picture or nothing copied leaves the list

⌘V still pastes it, and its list then says "Pastes in Browsey only" (its tooltip "Something other than files was copied after these items, so other apps paste that instead."), with Copy Again for Other Apps above Clear Clipboard (its tooltip "Finder and other apps will paste these items."), which writes the list again.
Not "Copy to System Pasteboard", a developer's word that says there are two clipboards.

#### While Put Back is there, the clipboard button has the system's badge

The badge is its dot, and its tooltip says how ("Put back the 7 items you added"; the button in the list reads "Put Back the 7 Items You Added").
macOS draws it outside the toolbar's glass, in its own red, right beside other buttons in a toolbar of any order.
Put Back's row in the list has the same red dot at its end, so the dot on the button is found there.
Put Back clears both: the batch came back, though the list it replaced can still be put back in turn from the footer, without a dot.
Not built: a mark of the app's own, as the glass clips everything inside the button to its shape, or another icon for the button, which already says copy, cut or both.
The counts don't animate as they change.

#### Where macOS would ask before Browsey reads the clipboard, or refuses

That is an `accessBehavior` other than `.alwaysAllow`; macOS 27.2.1 asks nothing.
Files copied elsewhere are then left as text is, and the list stays: the button never shows files ⌘V can't paste.
Going out works either way.
Showing such files before they are read, and reading them only when asked, is left until a macOS that asks can be tried ([known-issues.md](../state/known-issues.md)).

#### A scenario run uses a clipboard of its own

It is emptied as it starts, so the guide's scenes that copy and cut leave this Mac's clipboard alone.
Tests give one of their own or none.

### Paste as File saves the image or text on the system's clipboard as a new file

Its key is ⇧⌘V.
It saves in the folder on screen, named "Pasted Image.png" or "Pasted Text.txt" and opened for naming;
Undo moves it to the Trash.
Files there, copied in Browsey or another app, are Paste's: a toast says so with Paste's key ("Use ⌘V to paste copied files"), and nothing is written.

- **⌘V with an image or text and no files points the other way**: Paste and Paste Selection, with nothing to paste and a folder to paste into, say what Paste as File would do with its key ("Use ⇧⌘V to save the copied image as a file"), the same toast kept up however often ⌘V is pressed, so a screenshot taken to the clipboard doesn't look as if it couldn't be pasted.
  What is there is told as the Edit menu tells it, from the clipboard's types, and its text read only when an image comes with it: nothing is read that the menu doesn't read.
  Move Items Here, a clipboard with nothing on it, search results or the Trash still beep.
  With no key for Paste as File, it names the Edit menu's item as the menu shows it ("Use Edit ▸ Paste Image as File to …").
- **Not ⌥⌘V**, Finder's Move Item Here: pressed after ⌘C out of habit, it would write whatever the system's clipboard held.
- **Plain text wins over an image**, as a copy from a document carries a picture of it too, unless the text is only an address (a browser's Copy Image) or only white space.
- **An image keeps the bytes it was copied as** (PNG, JPEG, HEIC, GIF), the first in the clipboard's order;
  one copied only as TIFF is written as PNG.
  Text is written as plain UTF-8.
  No settings: forcing PNG makes photos several times larger, and forcing JPEG blurs screenshots' text and drops transparency.
- **Nothing is asked first**, as the file is new and can be undone, except before writing what a password manager marked as private (`org.nspasteboard.ConcealedType`): Cancel is the default there.
  Files on the clipboard are never written as their names: the toast points to Paste.
- **A folder's right-click menu writes into that folder**: "Paste Image as File into Folder" (or Text) sits under its Paste into Folder, for one folder of the list, a tree row or a favorite, and is left out where Paste into Folder is (search results, the Trash, an alias or a package).
  ⇧⌘V still writes into the folder on screen whatever is selected, as ⌘V pastes there: a folder is often selected only because the arrow keys passed it, and the key would put the file where it can't be seen.
  So the folder's item shows no key.
  Nor does its Paste into Folder show ⌘V, for the same reason, in the list as in the tree, a favorite and the Viewer, as the key shown there would mislead;
  only the background's Paste, which pastes where ⌘V does, shows it.
  In a folder no pane shows, the file has no row to be named in: the window stays where it is, and a toast says where the file went ("Saved “Pasted Image.png” in “Photos”"), with Show to open the folder with the file selected.
  Not built: going into the folder to name the file there, which leaves the folder you were in, or asking the name first, which adds a step to a quick drop ([records/behavior-not-built.md](../records/behavior-not-built.md)).
  In a folder a pane shows, the file is named in its row, or selected in the other pane.

### Copy Contents puts the image or text of one file on the system's clipboard

Its key is ⇧⌘C.
It is for pasting in another app, and leaves the app's own clipboard alone.
It only reads, so it runs in search results, in the Trash and while a file operation runs.
One file only;
no settings.

- **The menus name what it would copy by the file's kind** ("Copy Image", "Copy Text");
  a name that doesn't say (no extension, an unknown kind, or `.key`, `.crt` and `.cer`, which name either) shows "Copy Contents" and the file is read for an image, then for text.
  A kind that is neither is left out of the right-click menu.
- **An image goes on as its own bytes**, with a PNG copy for any format but PNG and JPEG, as many apps read only PNG;
  the file's address never goes on.
  The file is read as the type its extension names first, so a Sony ARW is read as the RAW it is, as ImageIO takes one given its bytes alone for a TIFF with no picture, and refuses it.
  **The PNG copy is made only of a picture as large as the Viewer makes one whole** (50 megapixels and 16,384 pixels on a side, a RAW of 37 megapixels on any Mac and a larger one by its memory): a larger one goes on as its own bytes alone, under its type (a TIFF still pastes almost everywhere), as decoding a large scan whole for its PNG takes gigabytes ([records/behavior-measurements.md](../records/behavior-measurements.md)).
  A RAW's PNG is rendered in its turn with the RAWs the Viewer renders, one at a time, as Copy Selected Area's is.
  Apps that read only PNG get nothing of a picture past those sizes, as a PNG made smaller would change the file's pixels, and refusing would lose a copy that pastes as its own bytes almost everywhere.
- **Text is read as UTF-8, or UTF-16 with its byte-order mark**, anything else refused rather than guessed;
  SVG is copied as its markup, RTF with its styles, a link as what it points to.
  Up to 10 MB of text and 100 MB of image.
- **Before copying a name that usually holds a password or a key** (`.env`, `.netrc`, `.npmrc`, `*.pem`, `*.key`, private SSH keys, but not their `.pub`) it asks, Cancel the default, and marks the text as private so clipboard history apps leave it out.
  A link is asked about for its own name or for the name of what it points to;
  a name whose extension says image never is.
- **The copy asked for last, in any tab or window, is the one that lands, and never over what was copied meanwhile.**
  A copy read from a slow disk while another tab's copy landed, or while something was copied in another app, writes nothing: its "Copying…" ends, and nothing is said, as Copy Selected Area does.
  What Browsey writes of its list of files is no copy made meanwhile when it was asked for before (a large Copy still being written, Put Back, Copy Again, an Add) or only tidies the list (a cut moved, an item taken off): the copy lands after it, in turn with Browsey's writes.
  A Copy, Cut, Add, Put Back or Copy Again for Other Apps in Browsey, or another copy of contents, asked for after it is, and stays: a copy still waiting its turn behind Browsey's writes then lands nothing.

## Share and Convert Images

### Share… shows the system's share popover for the selected items, as Finder's does

Everything in it is as macOS chooses.
Not built: a submenu of services, as Finder showed before macOS 13, which would need a deprecated call.
It runs in search results and while a file operation runs;
not for items in the Trash, nor from the right-click menus of the tree, the favorites or the list's background, as in Finder.
No key until one is set.

### Convert Images makes new image files from the selected ones, in another format or at another size

A sheet chooses the format (JPEG, HEIC, PNG, TIFF, AVIF), the quality, the size, and whether to keep the metadata, with removing the location apart;
it runs as a file operation.
No key until one is set;
the sheet remembers the last choices.

#### A selection is never converted in part

It is offered only when every selected item is an image the system can read (not SVG or PDF), judged by the name so the menus stay instant;
a file that can't be read once converting starts is listed with the failures.

#### Nothing is replaced

Each new file goes beside its original under the same name with the new extension, numbered when taken;
the originals are never touched or offered to the Trash, and one Undo moves the new files to the Trash.

#### Or into another folder

A **Location** row under Metadata has two radio buttons, **Beside the originals** (picked each time the sheet opens) and **In another folder** with **Choose…** beside it.
Under it, on a line of its own starting where the choice's title does, is the folder chosen last, its name in italics with no icon, so a long name has room (the whole path in its tooltip, dimmed while the images go beside the originals).
Not built: a checkbox "Save to another folder" under a "Folder" label, which read as a contradiction and never said where the images go when it was off.
Choose… is there whichever is picked, and a folder chosen with it is saved into.
With no folder chosen yet there is no line for its name, and picking In another folder opens the folder panel, at the other pane's folder where one shows, else the first picture's;
Cancel stays beside the originals.
The note at the bottom says what the new images are named, not where they go: the choices say that.
The folder is remembered, the choice isn't, so files never go to a folder chosen weeks ago unseen.
A folder chosen is looked at off the main thread, Convert waiting: one gone or on a disk not connected, one that can't be written and one in the Trash are said, Convert dimmed, and the operation refuses such a folder before anything starts.
Every new image goes into it, a name taken numbered, pictures of several folders too;
Undo takes them to the Trash.

#### No image is ever made larger

Enlarging can't add detail: a size above an image's own is grayed or becomes the image's, with a note;
of several images, those already inside a Fit Within or a proportional box keep their size and are converted only;
and an exact size any image is smaller than grays Convert, as converting only the others would be a partial conversion.
A picture comes out exactly the size worked out for it.
Proportional, a custom size is a box each image fits inside in its own shape;
not proportional, every image becomes exactly that size, and the sheet warns when their shapes differ.

#### Without the metadata, none of it is written in any format

None of the camera's, the location, the caption data, a PNG's text or the XMP is written, only what the picture needs to show as it did (its orientation and color profile).
With it, a resized image keeps all that one at its size keeps.
**Removing the location takes it out everywhere**: the GPS position and the place names, from the caption data and the XMP alike, with the places only the XMP names and a position a camera wrote under a name of its own (any XMP field outside EXIF's whose name starts with "gps" or holds "latitude" or "longitude").

#### A RAW turned in Lightroom or Bridge converts turned as its sidecar says

This is as the app shows it everywhere ([features.md](../features.md), "RAWs rotated in Lightroom or Bridge show rotated").
The sidecar's turn takes the place of the file's own, as in the viewer, and the sheet's sizes and a Fit Within are worked out on the picture turned.
The new file is drawn upright, its orientation 1;
the sidecar is read when the picture is converted, so a turn made or taken back since counts.
Only a RAW is turned by a sidecar beside it, as everywhere else in the app.

#### Converting to the same format at Actual Size is allowed

It is for another quality or without the metadata.

#### What the picture is stays

The color profile, CMYK or gray, 16-bit depth for PNG and TIFF, an HDR gain map for HEIC, JPEG and AVIF.
JPEG gets a white background where the image was transparent, and an animation or several pages give the first frame;
the sheet says each.

#### Only the system's ImageIO, with no library added

It reads WebP and JPEG XL but writes neither;
writing WebP through libwebp is put off.
Stop while a picture is encoded writes nothing of it.

#### Four pictures are converted at once, two when the new files are AVIF

AVIF's encoder already works on several threads, so more at once only added memory (the measurements: [records/behavior-measurements.md](../records/behavior-measurements.md)).
Each new file is named, numbered and placed in the selection's order, whichever is encoded first, so the results, the names taken and Undo are as one at a time would have them;
no more encoded files wait for their turn than are encoded at once;
a picture that fails keeps none of the others from it;
and Stop begins no more pictures and writes nothing more, those being encoded told as not reached.

#### A camera's RAW is converted with no other RAW beside it

Pictures of other kinds go on beside it within the four (two):
a RAW's rendering takes near a gigabyte while it runs (macOS's RAW decoder also crashed the app once with several RAWs read at once, not reproduced since: [the investigation](../records/raw-reads-at-once/README.md)).
Pictures are begun in the selection's order, so a RAW waiting for the one before it holds back what comes after it too.

## Tags

### Tags… puts any tag in use on the items, or takes it off

A popover at the first selected item, or at the Info panel's Tags row when it is clicked there: a filter, the tags as a checklist (✓ on every item, – on some with how many), and Remove All Tags.
A click, or Return on the tag the filter or the arrows highlight, writes at once, by the color row's rule: a tag on every item comes off them all, otherwise it goes on those without it, in its color.
There is no Done: Esc or a click outside closes it.
One's own tags are listed first by name, then the seven colors under the names macOS gives them, in the color row's order.
A tag is its name, case aside, whatever its color on each item.
Not built: Finder's token field, where a tag on only some of the items can't be seen or taken off, or a Tags submenu, one tag a visit.

- **The tags listed are those in use**: on the selected items, and those Spotlight knows on this Mac (`_kMDItemUserTags`, with their colors), asked again each time the popover opens (the timing: [records/behavior-measurements.md](../records/behavior-measurements.md)).
  Finder keeps its own list of tags where no other app can read it dependably, so a tag on no item, or only on a disk Spotlight doesn't index, isn't listed until an item selected has it.
- **Tags aren't made, renamed or recolored here**: only applied and shown.
  A name typed that no tag has finds nothing.
- Offered for the items of a folder or of search results, not the Trash's: File ▸ Tags…, under the colors in the right-click menu, and the palette;
  no key until one is set, as Finder has none.

### A change of tags is undone as any change of files is

A color chosen from the row is one Undo, and so is everything chosen while Tags… is open, however it was opened (the File menu, the right-click menu, the palette or the Info panel's Tags row), as for the permissions popover;
it is named "Tags of “a.txt”" or "Tags of 3 Items", and the Undo History says what went on and came off ("a.txt: +Red, −Work").
Undo puts back each item's tags as they were, in their order and with their colors, where the item still has the ones it was left with;
one whose tags were changed since, in Finder say, is left as it is, and said, and so is another kind of item in its place (a folder where the file was).
A change of tags is a file operation, so it waits its turn as every other does, as a write outside the write slot would put the Undo history out of the order things happened: while another runs, the colors and Tags… are left out of the menus, File ▸ Tags… is off, and Tags… asked for from the Info panel says an operation is running, as Permissions does.

### The File menu has the row of tag colors

It is before Tags…, as Finder's has it.
Its checks are read as the menu opens, for up to 1,000 items as the right-click menu's are.

### The Info panel has a Tags row

It is in General, after Size, for one item and for several.
Each tag is a chip with its dot;
one on only some of the items is dashed and says how many have it.
Every tag shows, on as many lines as they take, as the panel shows all there is, nothing cut short.
With none it reads "Add Tags…", or "None" for a disk or what is in the Trash.
A click opens Tags… from the row.
The tags are read while the panel shows the items, for up to 1,000 of them, and read again when this window changes them or the folder changes;
the home folder's Desktop, Documents and Downloads aren't read (macOS would ask, as for their dots).

### Tag keys put one's own tags on with a key

Seven rows of the shortcut table, Tag Key 1 to 7, each a tag and a key.
Culling pictures is a key a picture, and it serves any folder.
**Seven, not nine**: a tag saved for an eighth or ninth, or a key, is ignored when read, with nothing moved over.

#### The tag keys start with Finder's seven colors on ⌃1 to ⌃7, and Remove All Tags with ⌃0

This matches Finder's own tag shortcuts and order: Red, Orange, Yellow, Green, Blue, Purple and Gray.
A default is the color's own tag, named as macOS names it where it is used (the Mac's language, a color renamed in Finder's settings), so ⌃1 puts on the tag Finder's red is, "Rot" on a Mac in German, never a second tag "Red" beside it;
Settings saves only the slots whose tag is not their default, so the others follow the language when it changes.
Only what was never set: a slot whose tag someone chose keeps it;
one set to None stays empty, its default never coming back (`tagKeysCleared`, as preferences are written whole and an empty slot could otherwise not be told from one never chosen);
a key someone gave another command stays that command's.

#### They are set in Settings → Shortcuts → Tags only

Setting them from the main window would be unexpected: each row a tag picker and the usual key recorder, and a note over them.
Tags… and Remove All Tags are rows of that group too, before the tag keys, so what tags items is found in one place;
the command palette lists them under Tags with the tag keys.
The picker lists the tags Spotlight knows on this Mac and the seven colors, as Tags… lists them.

#### A key needs ⌥, ⌃ or ⌘

A letter or a digit on its own is refused while recording, saying why, as typing it filters the list.
Every customizable command takes ⌥, ⌃ or ⌘ with a typing or motion key, matching [decisions.md](../decisions.md).

#### Each tag key has a key of the viewer's too

Tag Key 1 in Viewer to Tag Key 7 in Viewer, and Remove All Tags in Viewer, each a command of the table, so culling in the viewer can be a letter a picture.

- **They are on their command's row under Tags, as a second line of keys**, as a tag key given only a viewer key, under another group, looked as if the app had none: "App" before the row's keys and "Viewer" before the viewer's, in the page's fixed columns of keys ([windows-and-panes.md](windows-and-panes.md), "Settings → Shortcuts has fixed columns");
  one ↺ restores both.
  The tag is the slot's, chosen once by the row's picker, so the two keys never disagree.
- Its keys are the Viewer group's: a letter or a digit on its own, with ⇧ or not, which is the viewer's only while it has the keyboard, so the list still filters by it, or a key with ⌘, ⌥ or ⌃.
  A letter the viewer uses already (Z, D, ⇧D, ⇧Z, J, H, E, I, C, S, ⇧S, L, F, R, ⇧R) is another command's, named, and moved only on Reassign;
  what the Tags rows refuse beyond a letter (Space, the arrows ↑ and ↓, Return, macOS's and the fixed keys) the viewer's rows refuse too.
  Text being edited in the viewer and the find bar type the letter.
- It acts as the slot's own key does, on what the Viewer view's commands act on (the selection, however many items show): adding its tag, one Undo, Show Next File After a Tag Key, and the filters' rule for what they come to hide.
  Outside the viewer it does nothing: a letter types the filter, and a key with ⌥ is kept by the window, as every command's key is.
- No key to begin with.
- The command palette doesn't list them: its Add Tag entries and Remove All Tags act in the Viewer already, and only the key differs.

#### A key adds its tag, and never takes it off

A key that took the tag off an item that had it would be unpredictable: it goes on the items without it, in its color, and those that have it keep it;
Remove All Tags, or Tags…, takes it off.
A tag is its name, case aside, as in Tags….
Each press is one Undo, named as the colors' are, and waits its turn behind a running operation, which is said;
a press while this window's last tag key is still being written waits behind it rather than being refused.
A key held down tags once a press.
It acts on the selection in every view, the Viewer too, however many items show, Compare's two too;
text being edited in the viewer keeps ⌥ and a letter, which type there.
With nothing to act on, or no tag, it beeps.

#### "Show Next File After a Tag Key" is the viewer's

It is in the viewer's ⋯ menu, off at first, as it belongs to the viewer, not Settings, and a list keeps its selection: on, the Viewer view selects and shows the next item at once, a folder too, as ← and → step, as the list shows them after the filter bar's choices, after a key that tagged one file;
the setting keeps its name.
An item the key makes the filter bar hide is left, and the next one selected (the one before it at the end of the list), whatever the setting: the item would otherwise stay selected unseen.

#### Remove All Tags

File ▸ Remove All Tags, beside Tags…, takes every tag off what a tag key would act on, the same way: one Undo, in the Viewer what its commands act on, and the next item after it where the viewer's setting says so.

#### A tag key keeps its tag's name and color

A tag lives on the files that have it, and Finder's list of tags can't be read dependably, so a tag no item on this Mac has any more (renamed or removed in Finder) is still one a key may put on: its row says "Not in use", and its key puts it on in the color saved (an exception to "Tags aren't made here").

#### The tags show their keys

Each tag's row in Tags… and in the filter bar's Tags shows its key, and each color of the File menu's row in its tooltip, with no line about Settings, as help text there made the menus large and odd.
The command palette lists each tag key that has a tag by it, "Add Tag: Green", as it lists tab views by name, dimmed where Tags… is.

## Sidecars

### Sidecars go with their pictures while folded

This goes with "Sidecar files show as files, or fold into their pictures" in [views/sidecars-and-xmp.md](views/sidecars-and-xmp.md#sidecar-files-show-as-files-or-fold-into-their-pictures).
While the pane that decides shows the folder in a view that folds sidecars (Preview Grid, Preview Rows or the Viewer view) with its sidecars folded, a picture copied, moved (Move To, a paste, a drag within the app, Copy and Move to Other Pane, New Folder with Selection), duplicated, compressed, put on the clipboard, moved to the Trash or deleted takes its sidecars with it, in the same operation, so one Undo puts them all back.
The paths of every write go through one place (`WindowWriteActions.withSidecars`), where the first pane that shows their folder decides, whether it folds or not: the active pane, where the command came from, then the other, then other windows', each window's active pane first, so a List beside a Preview Grid of one folder carries nothing when the List is the active pane.
A drag within the app asks the pane it came from, whichever window it is dropped on (and so does a drag out of it, below), so a window showing the folder in another view neither drops a dragged picture's sidecars nor adds any.
Search results in the active pane decide alone by their own choice: folded, they carry their pictures' sidecars whatever folders they are in, as files none ([views/sidecars-and-xmp.md](views/sidecars-and-xmp.md#search-results-fold-their-sidecars-with-a-choice-of-their-own): "Search results fold their sidecars with a choice of their own").
A sidecar given on its own is acted on alone, and while sidecars show as files nothing is carried.
Preview Grid, Preview Rows and the Viewer view each go by their own choice: with Grid folded and Rows showing files, only Grid carries, as a view that shows sidecars as files treats them as files.
**Only from Previews folded**: only the preview views and the Viewer view fold sidecars, so a pane that shows the folder in the Icons view, the List or the Compact List always shows the sidecars as files and carries none, whatever its choice, and a drop from the Icons view takes what was dragged and no more.

#### The clipboard's commands carry them as Copy and Cut do

Add to Copied and Add to Cut Items, Remove from Clipboard and Copy Instead of Moving take a picture's sidecars with it, a shared one only while no other picture of its on the clipboard keeps it as it was.
A shared sidecar is to be moved only while every picture of its is, and to be copied otherwise (below, "Each picture keeps a sidecar it shares"): Cut of the JPEG alone puts `IMG_0138.xmp` on to be copied, Add to Cut Items of the RAW then moves it, and Remove from Clipboard or Copy Instead of Moving of either copies it again.
The clipboard's list in the toolbar shows sidecars as items, and its buttons act on the row they are on.

#### Sidecars are taken once, when the items are taken from the pane

A paste of the clipboard, which holds them, the paste review's Try Again and its run without the items it leaves out, and a drop from another app (Finder) take the items they name, so a sidecar taken off the clipboard or left out stays out, and a Finder drag of a picture doesn't pick up the sidecars a pane folds into it;
a drag from another window of the app carries, as a drag from this one.
Save as Template takes the file chosen alone: New File lists each file in the Templates folder as one.

#### Each picture keeps a sidecar it shares

Deleting a JPEG made from a RAW must never take the RAW's XMP, and moving or renaming one of them shouldn't either.
A sidecar named after both a RAW and its JPEG (`IMG_0138.xmp`) goes to the Trash only with the last of them, so the one left keeps it.
Where only some of its pictures are moved (Move To, a drag, a paste of what was cut, Move to Other Pane, New Folder with Selection) or renamed (in place or by the Rename sheet), each one that goes takes a copy of it, under its new name where renamed, and the sidecar stays with the one left;
all of them going, it goes with them.
The copy is made in the same operation, so one Undo takes it away (to the Trash) and puts the rest back, and Redo makes it again;
the report counts it among the files.
A copy is only where its picture went: New Folder with Selection copies a sidecar in only once a picture of it has gone in, and a rename's copy, made first, is taken away again (it is its source's twin, made by this write) when none of the pictures it was made for was renamed, the rename failing or stopped;
the report says it wasn't made.
A move becomes a copy of that sidecar and a move of everything else;
none is copied into its own folder, where the picture it would go with stays too.
A rename makes the copies first, never over an item: a name a copy would take that another item has refuses an inline rename, as a sidecar's does, and in the Rename sheet numbers or holds the picture as a sidecar's own name would;
one taken since the sheet looked is left out and said.
Each copy (a rename's or New Folder with Selection's) is made under a hidden name beside its place and takes its name only once whole, by a rename that never replaces an item, so one that fails or is stopped leaves nothing and an item another app puts at its name meanwhile stays as it is.
A crash in the moment between the copy and its rename leaves at most a few hidden kilobytes beside the picture ([records/write-engine.md](../records/write-engine.md)).
A new name that leaves the sidecar's as it is (only the picture's extension changed, or only its case on a disk that ignores case, where the sidecar still matches) copies nothing;
a Cut of one of them pasted into its own folder does nothing, as such a paste does, and copies no sidecar beside itself;
a Try Again of a move that copied one copies it again rather than moving it.
The clipboard settles a shared sidecar's intent from the pane that shows its folder, as every carry does: changed in the clipboard's list once no pane shows that folder (Remove from Clipboard, Copy Instead of Moving), it keeps the intent it had, so cutting a RAW and its JPEG, going elsewhere and taking the RAW off still moves the sidecar.
On a disk without a Trash, a rename that makes a copy can't be undone, as New Folder there can't: Undo would have to delete the copy for good.
Move Items Here still moves every item on the clipboard, a sidecar to be copied among them, as it says.
The cost: two copies of one set of edits, which can drift apart if both pictures are edited later.
Not built: the sidecar always following the RAW, as it needs a rule for which picture is the RAW and fails for a pair such as HEIC and JPEG ([records/behavior-not-built.md](../records/behavior-not-built.md)).

#### A rename takes the sidecars to the picture's new name, in their own form

`IMG_0138.xmp` goes to `Trip.xmp`, `IMG_0138.ARW.xmp` to `Trip.ARW.xmp`, the sidecar's extension as it was spelled;
picture and sidecars are one rename of several items, one step of Undo.
A name a sidecar would take that another item has refuses the whole rename, as a rename of one item is refused ("An item named “Trip.xmp” already exists."), and nothing is renamed.
The Rename sheet's renames take their pictures' sidecars the same way, under the sheet's own rule for a name taken.
**The sheet lists each picture's sidecars under it**, so it says the sidecars will go: set in by 12 points with no glyph, each with the name it takes and the part that changes marked as on its picture's row.
Their names are asked for with the picture's: a sidecar's new name that another item has numbers the picture and its sidecars alike, skips it or holds the rename, as the picture's own name would, and the picture's row says it was a sidecar's ("A sidecar’s new name is taken: a number is added").
A sidecar a RAW and its JPEG share, both renamed to one name for it, is listed once, under the last of them.
Its name is asked for with both: where its new name is taken, the two are numbered together, so it takes their one new name, or both are skipped or held with it, as one picture with its sidecar would be, as numbering only the picture that lists it would rename the other without it and leave the sidecar behind.
Where they part on it (a picture of it outside the sheet or left as it is, or two new names for it), it is listed under each picture renamed with the name that picture takes, the last the sidecar itself where none keeps it, and each copy says who keeps the sidecar ("A copy: “IMG_0138.JPG” keeps the sidecar");
a copy's name is asked for with its picture's, and is taken by anything in the folder now, as copies are made first.

#### The report counts files, the sidecars among them

12 pictures and their 12 sidecars are "“IMG_0138.ARW” and 23 more", whether they went by a drag, Move To or a paste from the clipboard, which holds them all, as the clipboard doesn't keep which of its items were carried.

#### Duplicate names a sidecar's copy as it names any copy

`IMG_0138 copy.ARW` and `IMG_0138 copy.xmp` still match, a darktable sidecar's copy (`IMG_0138.ARW copy.xmp`) doesn't, and shows as an item.

#### A drag out of the app carries them too

A drag to Finder, the Dock's Trash or any app carries them, so a picture's edits aren't left behind when it is dragged to Finder or the Trash: the sidecars folded into the pictures dragged go on the drag's pasteboard after them, unseen beside the drag's picture, from the pane the drag comes from, as a drag within the app takes them.
Only those that go wholly with the pictures: a sidecar a picture left behind shares stays off the pasteboard, as another app can only move or copy what it is given and can't copy one in place of a move, so the picture left keeps it (the same rule as Move to Trash).
A copy to Finder of a JPEG alone then has no copy of the sidecar it shares with its RAW.
Dropped on another window of the app, the drag is still the app's own: its items are the pictures, and the sidecars come from the pane it came from, so none is taken twice and a shared one is copied.

## Aliases and symbolic links

### An alias is Finder's; a symbolic link is called one

Make Alias (⌃⌘A, Finder's key) makes Finder's alias, which finds its original again after it is moved or renamed and which other apps understand.
Make Symbolic Link makes a link holding the item's whole path, which leads there from wherever the link is moved and breaks once the item moves;
Make Relative Symbolic Link one holding the way from its own folder (the item's name, beside it), which still leads there when both move together, as a folder renamed, copied to another disk or archived.
Each is in File ▸ Aliases and Symbolic Links and the same submenu of an item's right-click menu, with the three that make them in a folder chosen ("Made in a folder chosen", below).
Symbolic links are still shown and followed, and are called what they are: "Symbolic Link" in the Kind column and Get Info, "Symlink" on the tree's badge, "symbolic link" in the paste review.
Not built yet: Fix Alias…, and making an alias by dragging with ⌥⌘.

#### Opening an alias, or looking at what is in it, reaches the original; everything else acts on the alias itself, as in Finder

Open, Open With, Edit in, the viewer, Quick Look, Copy Contents and Open in New Tab, New Window or Other Pane go to the original, and the viewer saves into the original.
Rename, Duplicate, Copy, Cut, Move, Compress, Move to Trash, Get Info and dragging act on the alias.
An alias of a folder opens in Browsey.

#### An alias also holds where its original is from the alias, as Finder's does, and Browsey never writes an alias again

The system looks there first: an alias copied or moved with its original leads to the copy beside it, and one copied or moved alone leads to its original, or to an unrelated item of the original's name that is beside it, as Finder's does.
Finder writes an alias again when it opens one that was found another way than it holds, so it leads to that copy for good;
Browsey only looks an alias up, so once the copy is gone it leads to the original again.
The system holds this only when the alias's file is there as it is asked, so the app makes the file empty first when it writes an alias.
Finder answers otherwise only for an alias it opened and then moved itself, from its running process, until it is relaunched: [records/alias-resolution.md](../records/alias-resolution.md).

#### An alias whose original is in the Trash leads to it there

Finder instead says its original can't be found.
The system's lookup finds it there, and it is still there to be put back: opening the alias opens it in the Trash, Show Original and Get Info's Original show it there, and the alias isn't marked as broken.
Put back, under any name, the alias leads to it again;
once the Trash is emptied, the alias is broken, as in Finder.

#### An alias is shown as Finder shows it

It has its own size, tags and dates;
the icon of its original's kind with the arrow macOS puts on a symbolic link, which is Finder's alias arrow at every size, so an alias of a file shows its type's icon and never a thumbnail, and an alias of a folder a plain folder with none of its original's tag color;
an app's, a disk's or a special folder's alias shows that item's picture.
An alias of a folder is listed with the folders and opens as one, but nothing is pasted, made or rooted in it, and it isn't offered as a favorite: it is a file (a drop on it is the one exception, below).
The Previews view shows the original, as Finder's gallery does;
the Icons view and the lists keep its icon.

#### A symbolic link's icon has a chain where an alias's has the arrow

So the two don't look the same, as they do in Finder.
It is its original's icon, a folder's as Quick Look draws it (in its tag's color, with the sheet of paper of one holding something, as Finder draws a link to it), a special folder's, a disk's and anything else's as macOS does, with a light disc holding a chain at the bottom left, the arrow's place and size on an alias at each size (a little over a third of a list's icon, a little over a quarter of a larger one), so an alias still looks as Finder draws it and a symbolic link reads as a link of another kind.
Quick Look draws the original only on the startup disk, outside the home folder's Desktop, Documents, Downloads and Library: it looks inside a folder, which there makes macOS ask for permission and on another disk or a server wakes it or waits on it, where a real folder is drawn from a sample of ours;
elsewhere a link to a folder is a plain one with the chain.
A link to an app or another package, listed as a bundle (as "Safari.app symlink" is), has the chain too;
the Viewer's card of a link and a dragged link have it as the lists do.
A Refresh draws a link's icon again, as its original's tag or contents may have changed elsewhere;
nothing else tells the folder of the link.
A link that leads nowhere is listed as a file, with the icon macOS gives it, and so is one whose original went since it was listed.
Quick Look asked of the link itself draws a document, and macOS's own icon of a link a plain folder, which is why neither is used.

#### Where an alias leads is looked up away from the main thread

It is looked up without mounting a disk or asking for a password, for the aliases of a listing and again for what is selected, so the menus offer what fits;
opening one looks it up again.
An original that can't be found says so in an alert.
An original is named as its disk spells it (`Links.original` ends with `realpath`), and the URL the system resolves an alias to is read only through `DiskPath(urlSpelling:)`.

#### Show Original selects the original in its folder and scrolls to it

It is File ▸ Show Original, and in the right-click menu of one alias or link.
In the folder on screen nothing moves and nothing is added to Back;
elsewhere the original's folder opens as a step of Back.
A filter that hides it is cleared;
a hidden original with hidden files off opens its folder and says it is hidden;
an alias of a disk opens the disk.
Get Info's Original row does the same when clicked.
Show Original is ⌥⌘R, beside Refresh's ⌘R.

#### Make Symbolic Link makes a symbolic link where Make Alias makes an alias

Finder has none, but the Terminal, scripts, git and other systems' disks follow a symbolic link and not an alias.
It is under Make Alias in the File menu and in the right-click menu, wherever Make Alias is, and has no key.
It is an item of its own whatever keys the two are given, never the one ⌥ shows in Make Alias's place, nor Make Alias the one ⌥ shows in its place, as behind ⌥ it is hard to find.
The link holds the item's whole path, as `ln -s` with one does, so it leads there wherever it is moved, and breaks once the original moves, where an alias finds it again.
It is named as an alias is ("Report.pdf symlink", then "Report.pdf symlink 2"), and goes, is selected and is undone as Make Alias's.
An item gone by then is said to be gone and gets none, as Make Alias's would: a symbolic link can be written to nothing, and one leading nowhere is never left.
Both say in their result what they couldn't make ("1 item couldn’t be given a symbolic link"), Retry there makes it again for the items left, and quitting while one runs names it.

#### Make Alias goes where Duplicate goes

It goes beside each item, never in the Trash, and for search results only from one folder at a time.
It is named as Finder names one ("Report.pdf alias", then "Report.pdf alias 2").
One Undo moves what one Make Alias made to the Trash.
Make Symbolic Link and Make Relative Symbolic Link go where it goes, named "Report.pdf symlink", then "Report.pdf symlink 2".

#### Made in a folder chosen

Make Alias In…, Make Symbolic Link In… and Make Relative Symbolic Link In… make them in the folder chosen in Move To's box, which opens on the folder shown, so Return makes them beside the items ([names-and-search.md](names-and-search.md), "Go To, Move To and Extract To").
They take search results from several folders, as they are all made in one.
Each is named as beside its item wherever it is made ("Report.pdf alias" in another folder too), numbered after a name taken, and nothing is replaced.
A relative link holds the way from the folder chosen to the item, both taken as the disk has them with every link on the way followed (`realpath`), as the system follows ".." from where the link really is ("../Raw/IMG_0001.CR3").
A link made inside the folder it leads to holds ".." for each folder up to it ("." in the folder itself), never the way out and back in by the folder's name, so it still leads there once that folder is renamed, and a copy of the folder holds a link to the copy.
One to an item on another disk is refused under the field, before a folder typed there is made: that way breaks once the disk is mounted under another name.
A folder that takes no new item is refused there too, before anything is made.
None of the six is offered in the Trash, nor for a disk's top folder, which has no name for a link to take.
Retry makes the ones left in the folder they were made in, of the kind they were.

#### A drop on an alias or a symbolic link of a folder goes into its original

This is as Finder's does, so a disk image's Applications link beside its app takes the app.
In the list, the grid, the tree and the favorites.
Where it leads is looked up once a drag, away from the main thread and without mounting anything, while the row shows nothing;
it then takes or refuses the drop as its original would, on the original's disk for move or copy.
One listed as a folder's that no longer leads to one, or leads to a file or a package, shows invalid;
one already broken when listed is a file, as any broken link is, and a drop there goes to the folder on screen.
Held on, it springs open the original;
a drop selects nothing in the tree.
