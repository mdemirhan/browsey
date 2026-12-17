# Measurements behind the behavior docs

The timings and counts that the docs in [behavior/](../behavior/) once carried beside what the app does.
Each section names the behavior doc and the item it belongs to; that doc says what the app does, and this file why and how fast.
They were measured when the item was built, and are not kept up to date.

## sidecars-and-xmp.md: Sidecars looked for by name, under the name each app gives them (measurements)

Behavior: [behavior/views/sidecars-and-xmp.md](../behavior/views/sidecars-and-xmp.md).

That is 8 looks for a picture's sidecars on a disk that ignores case (16 where it tells case apart), and 2 for its XMP alone, in place of 28 and 4.

## viewer.md: It runs along the bottom or down the right side (measurements)

Behavior: [behavior/views/viewer.md](../behavior/views/viewer.md).

On Right puts it down the Viewer's right side, under its bar and over the status bar, the file shown left of it: a wide pane's landscape picture keeps its height (8% larger at 64 points with no names, in one pane beside the folder tree on a 14-inch screen; 18% at 128 points with two lines; a portrait about 10% larger in any layout), and names under its places make each place's step down the strip longer rather than the strip wider.
A narrower pane loses by it (a landscape picture 13% smaller with two panes, 8% with the Info panel open), so At Bottom stays the first, as Finder's Gallery has it, and each pane has its own.

## viewer-documents.md: Highlighting is the app's own lexer (measurements)

Behavior: [behavior/views/viewer-documents.md](../behavior/views/viewer-documents.md).

Why a line longer than 20,000 UTF-16 units is shown without colors: a minified file's one line of megabytes was lexed and colored whole at every look and every key, two seconds a key, and no line written by hand is that long.
Typing in such a line costs the coloring next to nothing: the line breaks an edit makes are found by the text's own search, as the paragraph AppKit says an edit is in is all of the line.

## viewer-documents.md: An HTML page reads nothing from the network and runs none of its scripts (measurements)

Behavior: [behavior/views/viewer-documents.md](../behavior/views/viewer-documents.md).

A rule list blocks every other load, and each page says so again in its content security policy with DNS prefetching off;
with a server on this Mac, no request reached it, pictures, style sheets, frames, fonts, prefetches and preconnects alike.

## info-and-status.md: Disk Image tells the format, file systems, capacity and encryption (measurements, not built)

Behavior: [behavior/views/info-and-status.md](../behavior/views/info-and-status.md).

They are read from the image's own bytes, never by attaching it or asking hdiutil or diskutil, as hdiutil's imageinfo takes 30 to 400 ms, is deprecated, names no file system for ExFAT or UDF, fails on an ISO with UDF and waits for a password on an encrypted image, and diskutil can't read a sparse image.

## info-and-status.md: It changes once, whole, and in place (measurements)

Behavior: [behavior/views/info-and-status.md](../behavior/views/info-and-status.md).

Another item is read at once, and the panel keeps the item it shows until its quick answers are in (its properties, its details, its apps, its tags), then shows it in one change: 20 to 40 ms on a local disk.

## info-and-status.md: What is read for it is read in the background, after the item settles (measurements)

Behavior: [behavior/views/info-and-status.md](../behavior/views/info-and-status.md).

A picture's header, a PDF's pages and a movie's or a sound's tracks are read from the file itself, which costs less than asking Spotlight (a millisecond or less against three to six) and needs no index.
A disk's name and format are kept for each disk while the app runs, as asking for them took 6 ms an item.

## info-and-status.md: The status bar says the room left on the disk where it is asked for (measurements)

Behavior: [behavior/views/info-and-status.md](../behavior/views/info-and-status.md).

It is the file system's count of free blocks (`statfs`, a few microseconds), not Finder's, which adds what macOS can clear (snapshots, caches) and takes a system service some 6 ms.

## info-and-status.md: A folder is one item when the system says it is a package (measurements)

Behavior: [behavior/views/info-and-status.md](../behavior/views/info-and-status.md).

A folder with any other extension is one when its extension is a package type macOS or an installed app declares, asked of the type database once per extension per read, about 6 µs.
The folder itself is never asked (`isPackageKey`): that read cost 2.2 s for the 186 folders of `~/Library/Group Containers`, as macOS checks every look into another app's data, and could ask for permission.

## file-operations.md: The list makes views only for the rows on screen (measurements)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Thousands of row views held the main thread for seconds, and past 35 s with 5,000, as the window's layout engine takes longer for each frame set the more views it holds;
with views made only for the rows on screen, at 1,000 conflicts in a debug build, opening the sheet holds it 0.2 s and "Show all" 0.5 s, and at 5,000 "Show all" 2.1 s.
(The measurements before the change are in records/paste-conflict-wording.md.)

## file-operations.md: A measurement keeps the status bar's line still (measurements and why)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Why: a size that flashed out and in on a refresh moved the line, set against the bar's right end, with each change of width.
The delay before the stop ring shows is `InfoMetrics.calculatingDelay` (0.3 s).
A folder's stored size is read for the status bar and the Info panel at once (`WindowFolderSizes.entryNow`, in memory), not with the batch the lists ask in on their next turn, so a subfolder of a folder just measured doesn't show Calculate size for some 20 ms before its size on each click.

## file-operations.md: With several folders selected, the app measures each by itself (measurements: why the next folder starts as the one before ends)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Started at the window's next redraw of its sizes instead, the selection would read as not measured between two folders, and with folders that each take less than 0.3 s (the apps in `/Applications`) the bar would keep Calculate size and the ring never show, and the waits between them would make up most of the run (some 6 s for the 53 apps, against 1.5 s).

## file-operations.md: What puts files on the clipboard always writes the system's (measurements)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Writes to the system's clipboard run off the main thread, in the order asked for: it takes an item per file, and 10,000 took 0.3 s on the main thread.
The writer is `SystemFileClipboard.write`.

## file-operations.md: Copy Contents, an image goes on as its own bytes (measurements)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

The PNG copy is made only of a picture as large as the Viewer makes one whole (`PictureWholeRules`), as decoding a 20,000-pixel scan whole for its PNG took 5 GB and 10 s.

## file-operations.md: Four pictures are converted at once, two when the new files are AVIF (measurements)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Measured on eight 45 MP photos: four at once took a quarter of one's time for JPEG and HEIC, at a few hundred MB more at most;
AVIF's encoder already works on several threads, so at its own size more at once gained a fifth and only added memory.
The four at once were measured on JPEG and HEIC photos only.

## file-operations.md: Tags…, the tags listed are those in use (measurements)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Asking Spotlight for the tags in use (`_kMDItemUserTags`, with their colors) takes about 180 ms for ten thousand tagged items the first time, under 10 after, on an M-series Mac.

## names-and-search.md: Search stops at 50,000 results (measurements)

Behavior: [behavior/names-and-search.md](../behavior/names-and-search.md).

A keystroke of the filter over 50,000 results takes about 18 ms on an M4 Max.

## names-and-search.md: The Rename sheet's preview lists every item (measurements)

Behavior: [behavior/names-and-search.md](../behavior/names-and-search.md).

A row's height is measured once for each note it can carry, not for each row (`BatchRenamePreviewView.rowHeights`), and the list is told of the heights only when they were measured again: 50,000 rows are laid out in a fraction of a second (`laysOutFiftyThousandRowsWithNotesQuickly` keeps it under 2 s of CPU time).

## app.md: A power cut leaves each state file whole, as it was saved or as it was before (measurements)

Behavior: [behavior/app.md](../behavior/app.md).

A save takes some 5 ms a file on an internal SSD: in the background while the app runs, at most one every 30 s, and once more at quit.
