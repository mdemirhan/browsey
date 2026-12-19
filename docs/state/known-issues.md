# Known issues

Limits and open issues, by area;
what was fixed is in the history.
Background work that may affect battery is in [battery.md](battery.md).

## Folder icons

A folder holding something shows Finder's sheet of paper, read from the folder's count on APFS and HFS+ when the folder around it is listed.
That leaves some folders different from Finder:

- **Only hidden items**: a folder with nothing but a `.DS_Store` or a `.git` has the sheet.
  Finder's draws it as empty, at least as Quick Look does;
  telling them apart would mean opening every folder.
- **Other disks**: every folder has the sheet, empty or not, as their counts aren't relied on.
- **Changes inside a folder**: the icon changes when the folder around it is next read, not as they happen.
- **The tree, Info for the current folder and the clipboard list**: these don't know the count, so every plain folder has the sheet.

## Files copied in other apps, on a macOS that asks first

Files copied in Finder or another app are taken in only where macOS lets Browsey read the clipboard without asking, as macOS 27.2.1 does.
On a macOS that asks first, or where Browsey isn't allowed, they are left as copied text is: Browsey's list stays and ⌘V pastes it, and Browsey's own copies still go out to other apps.
Showing such files on the clipboard button before they are read, and reading them only on Paste, the Adds or the list, waits until such a macOS can be tried ("The system's clipboard keeps in step with the app's" in [behavior/file-operations.md](../behavior/file-operations.md)).

On such a macOS, Paste as File's menus could bring its question with nothing done in Browsey that reads the clipboard.
When a picture was copied with text beside it (a browser's Copy Image, a copy from a document), the text is read to tell which of the two ⇧⌘V would write, and so how the menus name it, the first time after the copy that each tab works out which commands can run: its toolbar, its menu bar and its keys do so whenever its window changes, not only when a menu opens.
Files, text alone and a picture alone are told from the kinds on the clipboard, unread.
Found in a review (2026-12-08) and left as it is for now, as macOS 27.2.1 never asks ("macOS may ask before Browsey reads" in [records/system-clipboard.md](../records/system-clipboard.md)).

## Paste as File and Copy Contents

Paste as File leaves one thing for later:

- **A file stopped half written** (Browsey quit or crashed while it was being filled) stays next to where it was going, hidden, as `.<id>.browsey-partial`.
  Nothing cleans it up at the next start.
  The same is so of an extract or compress cut short by a quit or a crash on a disk with no folder of the system's own for items being saved (FAT, exFAT, SMB): it can leave a hidden `.<id>.browsey-partial` folder in the destination.
  No file is at stake: the clipboard, the archive and the files compressed are as they were, and it is left as it is.

Copy Contents leaves these for later:

- **One file at a time.**
  Several images could go on the clipboard together, as Notes and Keynote paste them.
- **PDFs aren't copied**, as a picture of a page or as their text.
- **Text in another encoding** (Latin-1, Windows-1252, Shift JIS) is refused rather than guessed.
- **A WebP, AVIF or camera RAW copied and saved again with Paste as File comes back as PNG**: Paste as File keeps only PNG, JPEG, HEIC and GIF as they are.

## The Trash across disks

The Trash lists what is in the Trash of every local disk (`TrashFolders`), as Finder's does.
Two things still see only the home folder's:

- **Its size**: Get Info on the Trash, and the Trash's row with folder sizes on.
  The status bar leaves the size out while other disks' items are listed.
- **Search from the Trash**: it searches the home folder's Trash only.
  A filter of the list covers every disk.

There is no Put Back, on any disk: why is in [records/trash-across-disks.md](../records/trash-across-disks.md).

### Finder's Trash can leave out what Browsey trashed on another disk

What Browsey moves to the Trash on a disk other than the startup disk can be missing from Finder's Trash, though it is in the disk's Trash folder and Browsey's Trash lists it.
Finder's Empty Trash, which Browsey's Empty Trash asks for, then leaves it there.

To bring such a disk into Finder's Trash, do one of these once:

- Eject the disk and mount it again.
- Move something on that disk to the Trash from Finder.

Finder then shows and empties everything in that disk's Trash, including what was already there.
Browsey does neither of these for you.
What was found about how Finder takes a disk on, and a workaround tried and not kept, are in [records/trash-across-disks.md](../records/trash-across-disks.md).

## Open issues found in the code

Found by reading the code and confirmed there;
not fixed yet.

- **A pane seen once with no folder after View ▸ as Previews** (2026-11-20).
  In a scratch scenario in the debug app, in the dark appearance, a folder of four pictures grouped by date went from the Compact List to Previews and the pane showed "Select a folder to see what's in it.", the toolbar's title and the tree's selection gone;
  the List, Icons and Compact List just before were right.
  It did not come back in 23 more runs of the same scenario, with or without another disk mounted, and the log says nothing.
  Cause not known.
- **A read that never answers keeps a thread.**
  Listings, details, item lookups and the viewer's reads and saves of a file go to the disk out of Swift's shared pool (`BlockingWork`, `Listing/DirectoryService.swift`), so a disk that hangs for good no longer stops the app's other work.
  Each read it holds still keeps a thread, and only so many run at once (32 or more of those asked for now, 16 of those that may wait, the details and tags of rows, and 8 for the folder watches: starting one, and reading a watched folder's time, each one at a time for each folder, so a folder on a disk that hangs holds one place for its starts and one for its time reads however often its tab or window comes back, and 6 for the Viewer's reads of the file it shows, 2 at most for one share, so stepping through a folder on a share that hangs holds two and leaves the Viewer's reads of other disks the rest, and a file stepped past before its read begins is never read), the rest waiting without one: that many reads held at once hold up the reads of their kind that come after them, other folders' too, until the disk gives up, but never an eject, a file operation or anything else the app runs on a dispatch queue.
  A preview read for a row scrolled past while it waits its turn is passed over, never begun (`BlockingWork.runUnlessCancelled`). Disjoint viewport reads of rows' details and tags are cancelled the same way while still waiting their turn; disk calls already in progress, and reads also needed by the selection or another consumer, still finish.
- **A new folder inside a merge that a full disk ends has no line of its own in the result**, as with a Stop: its items are listed, not the folder.
- **Always Open With answered by macOS after Browsey stopped waiting** (10 s) says "macOS didn’t answer.", and the apps listed for that kind stay as they were until the window is next brought forward (`OpenWithCatalog`).
- **Stop on a folder size just as it finishes** shows no size until the folder is asked about again: the window forgets the answer the job already has (`WindowFolderSizes.cancel`).
- **A window keeps a folder's size after an Undo or Redo of a merge made under another spelling of the name**: the window is told the paths in the pasted spelling, so its own copy of the folder merged into under the disk's spelling keeps its old size until the window asks again;
  the shared store forgets it, so no automatic total takes it ([records/folder-sizes.md](../records/folder-sizes.md)).
- **With Calculate folder sizes automatically set to Always and the Info panel closed**, a bundle opened as a folder outside the home folder isn't measured until the panel opens, and several folders selected while the Viewer shows several, or Compare, are not measured.
- **Quick Look open while another window comes forward** keeps its panel but shows no item there.
- **The sign in a toast's icon is drawn in the menu's background color**, as the opaque card had it;
  on glass it should be cut out of the disc.
- **The journal's record of a move to another disk isn't flushed.**
  Lost at a power cut in the first seconds of the copy, it leaves the copy so far under a hidden name on the other disk, nothing telling of it; its original is whole.
  No file is at stake, and flushing it would cost each folder moved about 9 ms (2026-12-13).
- **A copy cut short by a power cut can be put in place short** (found in a review, 2026-12-13).
  A folder copied, or an item put in place of another by Copy and Replace, is written down as whole while it is still in its disk's cache: after a power cut, or the disk pulled out, before that disk writes it out, the next start puts it in place with less than was copied, and says nothing.
  Its original is whole at its source, and a Replace's old item is in the Trash, so no file is lost;
  a copy that finished is no safer from a power cut just after, as nothing writes a copy out (Finder doesn't either).
  A move is never finished this way ([behavior/file-operations.md](../behavior/file-operations.md), "A move to another disk cut short is never finished by the next start").
- **What recovery can't tell of a move to another disk cut short** (from the reviews, 2026-12-13; no file is lost in any).
  - **An older Browsey opened after a crash** reads a move's entry as before and can put a short copy in place, saying it is there.
    A journal kind of its own for such entries would have older builds leave them alone, at the cost of a change to the journal's format; it needs a crash and then an older build, so it is left as the owner's choice.
  - **A source on a disk mounted outside /Volumes, or reached through a link**, isn't known to be on a disk that is away: its copy is kept beside its place and said to be "couldn’t be found" in its source folder, where waiting for the disk would have been better.
    Knowing for certain needs the journal to record the source's disk.
  - **A copy already in place, its source folder gone from a connected disk**, keeps its entry, tried every minute, until the next start; nothing is moved.
  - **At start, a share that answers but stalls on a rename** holds the start until it answers, as for a moved item put in place.
  - **A folder copied (not moved) and put in place by recovery** goes with the hidden folder's own permissions, not its original's, as it never had its metadata.
- **A crash can leave a partial file under 32 MB behind**: smaller files aren't journaled.
  The same holds for the copy of a shared sidecar a rename or New Folder with Selection makes, built under a hidden name and renamed to its own once whole: a crash in between leaves the few kilobytes hidden.
  No file is at stake (the original is whole: a move removes it only after the end of the paste writes the copies out), and it is left as it is.
  Measured (2026-12-08, a 4 KB sidecar with a tag): the copy takes about 0.2 ms, and the journal's two unflushed writes for it 0.28 ms more, so journaling every such copy would more than double the time of a rename that makes hundreds;
  one journal write for all of a write's copies, about 0.3 ms a write, would cover them.
- **Quit can still wait on a share reached through a link** (2026-12-08).
  The facts kept of pictures are written at quit without a look at a share's volume, which waits on a share that stopped answering; whether a folder is on a share comes from the mount table, by the path as it is spelled (`PreviewFactsDiskStore.keeps`).
  A folder opened through a link to a share (`~/NAS` pointing at `/Volumes/NAS`) is taken for one of this Mac's, and is looked at.
  Following the link without asking the share needs the path read one name at a time (`lstat`, `readlink`), stopping at the first mount that isn't local: worth doing if someone browses shares that way.
- **A name that isn't valid UTF-8 is listed with U+FFFD in place of its bad bytes, and can't be reached.**
  APFS refuses to make such a name (`EILSEQ`), but a disk that doesn't check names, such as a share of another system, can hold one.
  A folder's listing and a search mark its row, and every action on it is refused and said ([behavior/names-and-search.md](../behavior/names-and-search.md), "A name that can't be read is shown, and nothing acts on it"): it can be renamed only where it comes from.
  Where another item in the folder really has the repaired name, the two rows share one path, and that item is refused with it.
  The folder tree and a write's reads of a folder (`WriteServiceStats`) still read such a name repaired, unmarked: a tree folder so named opens another folder, or none.
  `DiskPath` holds its text as UTF-8, so it can't hold such a name: reaching one needs a path held as its bytes.

Engineering faults that people don't see (a read asked twice, a log written again, a test's order) are in [tech-debt.md](tech-debt.md).

## The paste review

Left when its words were rewritten ([records/paste-conflict-wording.md](../records/paste-conflict-wording.md), "Left").

- **Return does nothing once a "For all conflicts" button has been clicked**: the sheet leaves Return to the bar while it has the keyboard.
- **The window can't be made narrower than 760 while the paste review is open.**
- **A merge's counts**: a package inside a merged folder counts its inner files as new items; a file over a folder inside one counts twice.
- **Undo is promised where a merge reaches a nested mount** on another disk or one without a Trash (checking would need a Trash question per folder).
- **Symbolic links get no "newer" mark**, while Replace if Newer compares their dates.
- **The alert during a paste calls a package a folder** when it can't go to the Trash; a file turned folder mid-copy shows "Package".
- **Add Missing, then a click on Paste, pasted nothing in an automation scenario**, the same on `main` then; a unit test choosing it and pressing Return pastes. Not looked into apart.

## File operations: rare cases left

Each found by the file operations review on disk images, and still so ([records/file-operations-review.md](../records/file-operations-review.md)).

- **A case-only rename the disk takes for the same name is refused as "already exists"** (Greek `ΦΩΣ` to `φως`, `straße` to `STRASSE`): the app's fold (`NameKeys.namesMatchIgnoringCase`, a lowercase) is narrower than APFS's and exFAT's.
  The Rename sheet's clash check lowercases the same way, so its preview and the run can disagree on such names; the run handles it safely.
  [plans/file-name-type.md](../plans/file-name-type.md) takes up the cause.
- **On exFAT a case-only batch rename of a name with Σ is reported as gone though it happened**, and Undo records nothing: a fault of macOS 27's exFAT driver, which `mv` shows too.
- **A batch rename whose chain has an item that can't move aside late in it** can leave another item numbered ("b 2"), even with Skip or Block; with the stuck item earlier, everything is put back.
- **A Delete Immediately that fails part way names only the item that stopped it**, not that part of the folder is already gone.
- **Empty Trash holds the write slot for as long as Finder takes**, up to the script's one-day limit, with no Stop.
- **A rename or New Folder whose first look at the disk hangs** (a share that stopped answering) keeps the write slot reserved with nothing to stop it.
- **A person's own `._x` file copied beside `x` to a disk that keeps attributes in `._` files** is written over by the disk's attribute file for `x`; a move notices, a copy reports success.
- **A folder whose ACL denies its own deletion, moved to another disk,** is emptied and then left behind.

## Names with accents on FAT and exFAT disks

Such a disk lists every name with its accents decomposed, but answers to an item by the spelling it was made or first looked up by since it was mounted, and FAT's rename and exFAT's delete find it only by that one.
So wherever Browsey reads a folder there, it asks the disk for each name that has a letter outside ASCII ([records/one-path-type.md](../records/one-path-type.md), "A disk whose listing and lookup disagree").
What that leaves:

- **A large folder of such names opens later the first time.**
  On disk images here, 10,000 names took about 2 s more on FAT32 and half a second on exFAT;
  opened again, about 20 ms.
  Names in plain ASCII cost nothing, and no other kind of disk is asked.
  Every name with a letter outside ASCII is asked, also one that can only be spelled one way (most Chinese and Japanese names).
- **A disk can forget an item it hasn't used for long**, and then hold it by the next spelling that asks.
  Until the folder is read again, a path kept from before may not match the row;
  on FAT a rename then fails only if another app asked by the other spelling in between.
- **Not measured**: network disks (SMB, NFS, WebDAV), NTFS, and FAT or exFAT on a macOS older than 27.
  They are taken at their listing's word.

## "._" files on FAT, exFAT and some network disks

These disks can't keep a file's extra attributes (Finder tags, the downloaded-from-the-internet mark, a custom icon, a resource fork), so macOS keeps them in a hidden companion beside each item: `._name` beside `name`, in AppleDouble format.
Finder neither lists nor counts these;
Browsey does:

- **Folder sizes count them**: a companion usually takes a 4 KB block, so a folder of small files measures far more than in Finder.
  A folder holding a 5-byte and a 3-byte file, with a subfolder, measured 12,296 bytes in 5 files here and 8 bytes in Finder's Info window.
- **With hidden files shown**, the list, the tree and Go To's suggestions show them.

Copy, Cut and Paste already treat them as part of their item, so nothing is lost or left behind.

If this is picked up: the disk says whether it keeps attributes this way (`getattrlist`, `VOL_CAP_INT_EXTENDED_ATTR`, as `NativeFS.usesAppleDouble` asks), and there a `._x` beside `x` holds `x`'s attributes.
A listing can match that against the names it already read, with no extra disk call per file.
The folder-size walker needs one lookup per `._` entry, and should ask about the disk once per walk.
The paste engine's check also reads each file's AppleDouble header;
a listing shouldn't, as that would be one small read per file on a slow USB stick.

## The text viewer

- **Over 50 MB a file isn't shown**, and over 10 MB its text has no colors.
  Reading a large file a page at a time is for later.
- Its other limits (line endings on Save, one of Source and Preview at a time, what an SVG, a CSV, JSON and Markdown's Preview leave out, no find in Keynote, Pages, Numbers or PowerPoint files, what the lexer colors) are in [behavior/views/viewer-documents.md](../behavior/views/viewer-documents.md#limits).

## Search

- A search of the home folder without subfolders, by tag, date opened, alias or emptiness, reads Desktop, Documents and Downloads themselves, and macOS may ask for permission: not reading them would leave a tagged Documents folder unfound.
- A search thread waiting on a server that stopped answering waits until it answers.
- A click on a result within 0.15 s of a key lands on the row under the pointer once the results have narrowed, which is what leaving the field does.

## Windows

- A folder opened with the app at launch is added as a tab to a restored window even when the window already has 25 tabs.
- A disk ejected while the app runs closes a window view's tab not shown yet that started on it.
- A tab not shown yet, brought back at launch, says "The tab's folder is gone" though it waited for a tab view ([records/window-view-own-tabs.md](../records/window-view-own-tabs.md)).

## Convert Images

- A PNG cut short and made smaller comes out blank.
  ImageIO says such a file is whole, so only a full decode before each resize would tell it (about 130 ms a 45 MP JPEG, a second a PNG), for a file no one meets but by a copy cut off;
  the original stays, and one written at its own size from nothing is refused.

## The Viewer

- A face Vision missed in one picture puts D (or ⇧Z) one person off the others from there on, which another press mends.
- A picture renamed while shown whose hidden XMP stays behind: the pairing is found gone only for a picture listed before and now ([records/viewer-sidecar-changes.md](../records/viewer-sidecar-changes.md)).
- Several pictures shown together in search results: one whose sidecar changes while shown shows the change only once shown again.
- A RAW shown from Quick Look's picture, where ImageIO can't read it, isn't turned by its sidecar, though its version carries the sidecar's turn.
- An iPhone DNG from another app counts as ProRAW in the Info panel's HDR row ([records/hdr-setting-and-badge.md](../records/hdr-setting-and-badge.md)).
- A legacy text file in a single-byte encoding other than the one guessed (Cyrillic, Greek, Central European) shows its letters wrong instead of in Quick Look.
- Select Area with VoiceOver: the tool and ⌘C are reachable, but the area itself can't be set without a pointer ([records/pointer-tools.md](../records/pointer-tools.md)).
- Show Address in Live Text shows macOS's own map card in a popover; no connection comes from the app's process, but the card's map comes from Apple's servers through that system service. Kept until the owner confirms it fits "no network connections of its own" ([records/live-text.md](../records/live-text.md)).
- Not built yet: cameras macOS's RAW decoder doesn't know (LibRaw waits);
  selecting an area of a PDF or of a movie's frame;
  QR codes and barcodes in Live Text, which VisionKit on macOS doesn't return.

## The Previews view

- A search run again lays a movie edited since out by its old shape until its new preview answers, as it doesn't let go of what was kept of the files it changed before it draws them (a folder's redraw does).
- A movie replaced in place by a folder of its name keeps its 16:9 place until the folder is listed again.
- A preview asked for at a smaller size while a larger one of the file is being made takes that one's answer: where Quick Look makes none at the larger size, none shows until the file is asked for again.

## Wording left

Three rows of the UI text audit (2026-11-23) still as it found them.

- A folder size that couldn't be calculated says why only in a tooltip: the line reads "Couldn’t Calculate", title case on a status, with the reason ("The folder is no longer there.") in `failedLine.toolTip` (`FolderSizeCellView`).
  Putting the reason on the line needs room for it in each view.
- The search's empty-filter message under Match: Full Path still speaks of names and folders ("Nothing found has that in its name or folder. Press Esc to see all the results.", `SearchBarText`), not the path the search matched.
- A tab view's summary names fields in its own words, not as the List's columns show them (`TabViewDraft`: "sorted by Name" beside "Hidden files hidden", "viewer in Edit").

## Renaming items on several disks

- A rename of several items (the Rename sheet) works on one disk at a time: items on more than one disk, which only search results across disks give, are refused with "Rename them one disk at a time."
  The journal records one disk for a rename, which after a crash tells an item whose disk is away from one that is done with;
  this goes once the journal keeps a disk for each item ([behavior/file-operations.md](../behavior/file-operations.md), "A rename of several items is of one disk").
