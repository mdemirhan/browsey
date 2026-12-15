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
  No file is at stake: the clipboard, the archive and the files compressed are as they were, and it is left as it is (the owner, 2026-12-13).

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

There is no Put Back, on any disk.

### Finder's Trash can leave out what Browsey trashed on another disk

What Browsey moves to the Trash on a disk other than the startup disk can be missing from Finder's Trash, though it is in the disk's Trash folder and Browsey's Trash lists it.
Finder's Empty Trash, which Browsey's Empty Trash asks for, then leaves it there.

To bring such a disk into Finder's Trash, do one of these once:

- Eject the disk and mount it again.
- Move something on that disk to the Trash from Finder.

Finder then shows and empties everything in that disk's Trash, including what was already there.
Browsey does neither of these for you: see the workaround below.

What we found, on macOS 27 (Finder 27.0) with APFS disk images:

- Finder shows a disk's Trash only once it has taken that disk on.
  It does so when it moves something to the Trash there, or when the disk is mounted with this user's Trash folder (`.Trashes/<uid>`) already on it.
  It stayed that way across a remount.
- `FileManager.trashItem`, which Browsey uses, doesn't make Finder take a disk on.
  Neither do `NSWorkspace.recycle`, `NSWorkspace.noteFileSystemChanged` or Finder's `update` command.
  This explains two disks behaving differently: one taken on and one not.
  We didn't establish how the first disk in the original report was taken on.
- Finder marks the disk's Trash folder hidden when it takes it on (`UF_HIDDEN`, and the invisible bit in `com.apple.FinderInfo`).
  The mark is a result, not the cause.
  Setting it by hand doesn't make Finder show the disk, and clearing it doesn't make Finder forget the disk.
  A remount sets it again.
- Finder's `delete` follows a symlink: asked to delete a link, it trashed the link's target and left the link in place.
  Nothing of anyone's should be sent through it without guarding against this.

### A workaround we tried and didn't keep

[`finder-trash-workaround.diff`](../records/finder-trash-workaround.diff) has the implementation, with its tests, made against commit `afa0076`.
It doesn't apply to later commits, so try it on that one: check it out (`git switch --detach afa0076`), then run `git show main:docs/finder-trash-workaround.diff | git apply`.
The diff isn't in that commit, hence `git show`.

Before Finder has taken a disk on, Browsey makes an empty hidden file there, has Finder trash it with AppleScript, and removes it from the Trash.
People's own items still go through `trashItem`, so the symlink problem doesn't reach them.
This runs in the background after the move, so no delete waits for Finder, and Empty Trash runs it first, for disks whose Trash holds items.

It worked: on a new disk in the built app, trashed items appeared in Finder's Trash very quickly.
The request took about 0.2 s from a standalone program.
Under `swift test` the same request took between 4 and 125 s while Finder's main thread sat idle.
We didn't find out why, and it didn't happen in the app.
A test that sends real requests to Finder may run into it.

We decided against it for now, because it:

- makes a fake file to set off behavior Apple doesn't document, which a macOS update could change
- tells a disk Finder knows by the hidden mark, which is undocumented too
- needs permission to control Finder for something as plain as a delete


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
  Each read it holds still keeps a thread, and only so many run at once (32 or more of those asked for now, 16 of those that may wait, the details and tags of rows, and 8 for the folder watches: starting one, and reading a watched folder's time, each one at a time for each folder, so a folder on a disk that hangs holds one place for its starts and one for its time reads however often its tab or window comes back), the rest waiting without one: that many reads held at once hold up the reads of their kind that come after them, other folders' too, until the disk gives up, but never an eject, a file operation or anything else the app runs on a dispatch queue.
  A preview read for a row scrolled past while it waits its turn is passed over, never begun (`BlockingWork.runUnlessCancelled`). Disjoint viewport reads of rows' details and tags are cancelled the same way while still waiting their turn; disk calls already in progress, and reads also needed by the selection or another consumer, still finish.
- **A tab added unread with the Info panel open asks for its item.**
  Merge All Windows and the tabs brought back at launch wait unread until they are shown;
  with the Info panel open, each still asks the disk for its folder's details as it is added.
- **A new folder inside a merge that a full disk ends has no line of its own in the result**, as with a Stop: its items are listed, not the folder.
- **Always Open With answered by macOS after Browsey stopped waiting** (10 s) says "macOS didn’t answer.", and the apps listed for that kind stay as they were until the window is next brought forward (`OpenWithCatalog`).
- **Stop on a folder size just as it finishes** shows no size until the folder is asked about again: the window forgets the answer the job already has (`WindowFolderSizes.cancel`).
- **Quick Look open while another window comes forward** keeps its panel but shows no item there.
- **A state file that can't be written as JSON** logs the failure again at every later save (`AppStateStore`).
- **The sign in a toast's icon is drawn in the menu's background color**, as the opaque card had it;
  on glass it should be cut out of the disc.
- **Each key press in the sidebar builds the tree's rows again** (`SidebarModel.keyContext`).
- **One menu test may depend on the tests before it** (`TemplatesInWindowTests.saveAsTemplateRunsWhereverItsItemIsOn` behaves the same way): `CommandRoutesTests`' check that the menu reads the window it is asked about was seen to fail when all of BrowseyAppKitTests ran in one process (the menu falls back to the window in front).
  `scripts/ci.sh` runs it in its own group, where it passes;
  it hasn't been tried in one process since the tests were regrouped.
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
  No file is at stake (the original is whole: a move removes it only after the end of the paste writes the copies out), and it is left as it is (the owner, 2026-12-13).
  Measured (2026-12-08, a 4 KB sidecar with a tag): the copy takes about 0.2 ms, and the journal's two unflushed writes for it 0.28 ms more, so journaling every such copy would more than double the time of a rename that makes hundreds;
  one journal write for all of a write's copies, about 0.3 ms a write, would cover them.
- **Quit can still wait on a share reached through a link** (2026-12-08).
  The facts kept of pictures are written at quit without a look at a share's volume, which waits on a share that stopped answering; whether a folder is on a share comes from the mount table, by the path as it is spelled (`PreviewFactsDiskStore.keeps`).
  A folder opened through a link to a share (`~/NAS` pointing at `/Volumes/NAS`) is taken for one of this Mac's, and is looked at.
  Following the link without asking the share needs the path read one name at a time (`lstat`, `readlink`), stopping at the first mount that isn't local: worth doing if someone browses shares that way.
- **In the code**: `Metrics` has members only its tests read;
  `WriteOperationOutcome`/`WriteOperationProgress` might give way to `WriteOperationEvent`;
  `SidebarIcons.symbol` and `drawFavorite` repeat `SymbolGlyph`, but draw a translucent color differently.

## Why there is no Put Back

Looked into on 2026-11-01 and decided against for now: a put back leaves a stale entry in the Trash's `.DS_Store`, and later deletes could then have an unintended effect.
Removing the entry would mean changing `.DS_Store`, which is dangerous: Finder writes that file too, and our writes might need coordinating with its own, which could get tricky.

What the original locations look like, from trashing test files on a disk image:

- **Where they are**: there is no public API and the items carry no xattr for it.
  Each Trash folder's `.DS_Store` has two records per item, under its name in the Trash: `ptbL`, the original folder relative to the disk (`/sub/deep/`), and `ptbN`, the original name.
  So a renamed `api.txt 12-12-06-924.txt` has `ptbN` `api.txt`.
- **Who writes them**: both `FileManager.trashItem` and Finder's delete.
  The former's were there at once;
  Finder's weren't after 3 seconds and were a few seconds later.
- **What has none**: an item moved in with `mv`, and an item inside a trashed folder (only the folder has a record).
- **Stale records**: they stay after the item leaves the Trash, and are matched by name alone.
  A file then moved in by `mv` under the same name picked up the old location.

Reading is simple, about 40 lines of script for the B-tree in `.DS_Store`, and restoring could start from Undo's `PlannedMove(putBack: true)`, which also requires the original parent's id.
Not checked: the home folder's Trash, which needs Full Disk Access to read and may spell its paths differently;
whether Finder offers Put Back for `trashItem`'s items;
and what Finder does when the original folder is gone or a record is stale.

## Names with accents on FAT and exFAT disks

Such a disk lists every name with its accents decomposed, but answers to an item by the spelling it was made or first looked up by since it was mounted, and FAT's rename and exFAT's delete find it only by that one.
So wherever Browsey reads a folder there, it asks the disk for each name that has a letter outside ASCII ([plans/one-path-type.md](../plans/one-path-type.md), "A disk whose listing and lookup disagree").
What that leaves:

- **A large folder of such names opens later the first time.**
  On disk images here, 10,000 names took about 2 s more on FAT32 and half a second on exFAT;
  opened again, about 20 ms.
  Names in plain ASCII cost nothing, and no other kind of disk is asked.
  Every name with a letter outside ASCII is asked, also one that can only be spelled one way (most Chinese and Japanese names).
- **A search started above such a disk** (in `/Volumes`) leaves that disk's results as they were listed: a result with an accent may not select its row, and can fail to rename (FAT) or delete for good (exFAT) from the results.
  A search started on the disk is right.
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
- **Line endings are made one kind on Save**: a file that mixes them is written with the kind most of its lines have.
- **Markdown, HTML, SVG, CSV and JSON have Source and Preview, not both side by side.**
- **An SVG drawing's Preview loads nothing beside it**: shown as a picture, as a browser shows one in a page, a drawing's own links to other pictures or style sheets are left out.
  An HTML page's pictures and style sheets beside it do load.
- **A CSV file's first row is always the columns' titles**, as GitHub shows one: a file without titles has its first row of data there. The table doesn't sort by a column.
- **A JSON file is read in full before its tree shows**: a 50 MB file takes a few seconds, off the main thread, with the source a click away meanwhile.
- **Markdown's Preview shows pictures on the Mac only**: one on the web shows as its description, by choice (see views.md).
  Of HTML only `<img>` is drawn, at its `width` and `height` and centered by `align="center"`;
  other tags show as their text.
  An animation shows its first frame, and past 256 MB of pictures in one file the rest show as their descriptions.
- **No find in Keynote, Pages, Numbers or PowerPoint files**: Quick Look shows Keynote's slides, Pages' pages and Numbers' sheets as pictures, with no text in them, and draws a PowerPoint presentation's slides itself.
  Their text is reachable only through Quick Look's calls beyond its headers, deeper than the ones the viewer uses, and the first try at them stopped the app.
- **Markdown's links are its own**: an HTML `<a href>` shows as its text, not a link, and an HTML anchor (`<a name>`, an `id`) is no place a link goes to;
  only headings are.
- **The colors come from the app's own lexer**, which knows keywords, strings, comments and numbers, not the grammar: a regular expression in JavaScript or a here-document in a shell script is colored as the code around it.
  It reads a line at a time, so a reST section's title isn't colored, only the line under it, and Typst's code in brackets over several lines is told only by the brackets, not by its statements.

## Search

- A search of the home folder without subfolders, by tag, date opened, alias or emptiness, reads Desktop, Documents and Downloads themselves, and macOS may ask for permission: not reading them would leave a tagged Documents folder unfound.
- A search thread waiting on a server that stopped answering waits until it answers.
- A click on a result within 0.15 s of a key lands on the row under the pointer once the results have narrowed, which is what leaving the field does.

## Windows

- A folder opened with the app at launch is added as a tab to a restored window even when the window already has 25 tabs.

## Convert Images

- A PNG cut short and made smaller comes out blank.
  ImageIO says such a file is whole, so only a full decode before each resize would tell it (about 130 ms a 45 MP JPEG, a second a PNG), for a file no one meets but by a copy cut off;
  the original stays, and one written at its own size from nothing is refused.

## The Viewer

- A face Vision missed in one picture puts D (or ⇧Z) one person off the others from there on, which another press mends.
- A legacy text file in a single-byte encoding other than the one guessed (Cyrillic, Greek, Central European) shows its letters wrong instead of in Quick Look.
- Not built yet: cameras macOS's RAW decoder doesn't know (LibRaw waits);
  selecting an area of a PDF or of a movie's frame;
  QR codes and barcodes in Live Text, which VisionKit on macOS doesn't return.

## The Previews view

- A search run again lays a movie edited since out by its old shape until its new preview answers, as it doesn't let go of what was kept of the files it changed before it draws them (a folder's redraw does).
- A movie replaced in place by a folder of its name keeps its 16:9 place until the folder is listed again.
- A preview asked for at a smaller size while a larger one of the file is being made takes that one's answer: where Quick Look makes none at the larger size, none shows until the file is asked for again.

## Renaming items on several disks

- A rename of several items (the Rename sheet) works on one disk at a time: items on more than one disk, which only search results across disks give, are refused with "Rename them one disk at a time."
  The journal records one disk for a rename, which after a crash tells an item whose disk is away from one that is done with;
  this goes once the journal keeps a disk for each item ([behavior/file-operations.md](../behavior/file-operations.md), "A rename of several items is of one disk").
