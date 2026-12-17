# What the behavior docs left out, and why

The longer reasons behind the behavior docs' "Not built" clauses and "why" notes.
Each doc in [behavior/](../behavior/) keeps the clause; the reason in full is here, under the doc and item it belongs to, so a rejected design isn't proposed again without its reason.

## sidecars-and-xmp.md: The views that read no facts read a RAW's own XMP one RAW of a disk at a time (not built: why one RAW at a time)

Behavior: [behavior/views/sidecars-and-xmp.md](../behavior/views/sidecars-and-xmp.md).

For a RAW, ImageIO has macOS's RAW decoder set the picture up to answer, and the app crashed in it with three such reads at once, the Icons view asking for every RAW a sidecar turns three times for each picture drawn and again for each one checked, side by side.

## viewer.md: The Viewer is a sixth view of the folder, as Icons and List are (not built)

Behavior: [behavior/views/viewer.md](../behavior/views/viewer.md).

Why: a viewer that covered a live list made every command choose between the file shown and the list's selection out of sight (what waited, what acted on the file shown, the clipboard's own rules, Paste going into the hidden folder), and Space on several items, Compare and Survey each kept their pictures their own way.

## viewer.md: Search results' Viewer view is theirs alone (not built)

Behavior: [behavior/views/viewer.md](../behavior/views/viewer.md).

Why: results and folders each keep a view of their own ("A pane's search results have a view of their own"), a search started from the Viewer view already showed its results in theirs, and the Viewer carried one way only came back where it had been left (results in the List, the Viewer chosen over them, a folder gone into, Back, Esc, then another folder opened in the Viewer).
Cost: a folder opened from results in the Viewer view shows in its own view, and Space brings the Viewer back.

## viewer.md: Markdown's Source or Preview is the pane's too (not built)

Behavior: [behavior/views/viewer.md](../behavior/views/viewer.md).

Neither a folder's view nor a tab view keeps it, as the pane already remembers it, and the options sheet would grow for a case that may not come up (a code folder opening HTML and JSON as source while a notes folder opens Markdown as its Preview).

## viewer.md: Show in Toolbar ticks the buttons the bar shows (not built)

Behavior: [behavior/views/viewer.md](../behavior/views/viewer.md).

Not built: the sheet of a customizable bar (dragging items in and out and in order, a preview for each kind of file), as AppKit's sheet works only for a window's own toolbar, and the bar's order and the steps it leaves out for room are the tested ones to keep.

## viewer.md: It scrolls as Finder's Gallery strip does (not built)

Behavior: [behavior/views/viewer.md](../behavior/views/viewer.md).

Not built: turning up and down into sideways, as the Compact List does, as it would differ from Finder, and a scroll view that takes the wheel itself loses AppKit's responsive scrolling, which follows a swipe on a thread of its own while the main thread is busy.

## viewer-pictures.md: Letters still filter the list (not built)

Behavior: [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md).

Letters still filter the list; no command outside the viewer takes a key without ⌘, ⌃ or ⌥.
Not built: a key that starts the filter (/) with single keys for a short list of commands (Compare, Survey, the tag keys), single keys set per view, a selection of two pictures or more turning the viewer's letters into commands, or ⌥ and the viewer's letter.
Each brought edge cases (keyboard layouts, text fields, the folder tree, which commands may have one key) for the one gain of a modifier less on a few culling commands, which ⌃1 to ⌃7 and the ⌘ keys already serve.
Of the viewer's other commands none is brought to the list: its tools only change what the viewer shows next, rotation is on screen only, and the zooms and Compare's moves need the viewer open.

## viewer-pictures.md: In Compare and over several, one count walks every picture (not built)

Behavior: [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md).

Not built: each other picture going to its face in the spot of the guide's, or to its face nearest the guide's, as with a guide of one face every other picture with someone in that spot stayed on that face press after press, and nearest left a picture with faces of its own unzoomed where none was near;
nor the picture with the most faces as the guide, as which picture that is would be hidden, and it changes as the selection does.

## viewer-pictures.md: Focus Point (A), the cameras whose focus point isn't read (not built)

Behavior: [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md).

Nikon's DSLRs record a numbered AF point, whose place would need a table of each body's points, Canon's CR3 and Sony's and Canon's HEIF keep their notes in an ISO media file the reader doesn't open, and no Fuji original was at hand: theirs show none, and the status bar says "Focus point not read for this camera" while the tool is on.

## viewer-pictures.md: HDR as HDR, a picture made with HDR isn't made again for a plain display (not built)

Behavior: [behavior/views/viewer-pictures.md](../behavior/views/viewer-pictures.md).

One made with it stays so on a display without, which draws it within its own range, as a picture made for a larger screen does for a smaller, as making it again each way made it again without end for two windows on displays of each kind showing one photo;
it costs twice the memory of the plainer picture while kept.

## viewer-documents.md: A spreadsheet is shown to look at, its text not selectable (not built)

Behavior: [behavior/views/viewer-documents.md](../behavior/views/viewer-documents.md).

Selecting a spreadsheet's text, as a Word document's can be, is not built.
Its sheet comes in a frame loaded before the app's script can be put in it, so whether cells were selected couldn't be told, and ⌘C couldn't choose between them and the file.

## viewer-documents.md: A CSV or TSV file is a table (not built)

Behavior: [behavior/views/viewer-documents.md](../behavior/views/viewer-documents.md).

The columns' titles are drawn on the theme's background over the table, not as the system's see-through header inside its scroll view, which shows the rows through it and fades them below it;
the JSON tree's the same.

## info-and-status.md: There is no Info Row (not built)

Behavior: [behavior/views/info-and-status.md](../behavior/views/info-and-status.md).

There is no Info Row, a strip under the list with the item's icon, name, kind, the one fact of its kind and when it changed, as its value is small.
Almost all it would say is said elsewhere: its name and icon by the list, its kind and when it changed by the List's columns and the Info panel, the one fact of its kind (a picture's size in pixels, a song's length, a document's pages) by the Info panel.
What only it would say is in the status bar: Calculate for a folder not measured yet, and the room left on the disk.

## file-operations.md: A copy is checked for its source's whole resource fork (not built: why the check stays)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

copyfile was once seen to report success with no fork at all on a full disk;
one way to that was found and closed, but whether it was the one seen wasn't shown, so the check stays.

## file-operations.md: A move to another disk cut short is never finished by the next start (not built: why recovery puts nothing in place)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Its copy is whole only if that disk kept all it was given, and a power cut or the disk pulled out before the copy was written out to it can leave it short or missing.
The journal can say it was whole all the same, as the journal is on the startup disk.
So recovery puts nothing in place, says only what it knows, and settles only the step left half done.

Why the copy goes to the Trash, not removal: a disk that says it wrote out what it didn't may have let originals go, and the copy may then hold the only one of some of them.

Why this is done at start, before any window can write: put off to the retry a minute later, the person could take the original away, recreate it, or move the folder meanwhile.

## file-operations.md: A journal entry this build can't read is kept, and never acted on (not built: why)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

An older build opened after a newer one crashed would otherwise erase it at its first save, and the item it guarded would stay under its hidden name with nothing to tell of it.

## file-operations.md: A rename of several items is of one disk (not built: a disk for each item)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

The journal entry that guards a rename records one disk, which after a crash tells an item whose disk is away from one that is done with;
a disk for each item would change the journal's format, and such a rename only comes from search results that span disks.

## file-operations.md: A conflict's row says what both items are, whatever is chosen, and what happens to it (not built: why two lines for every choice)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

The row says what both items are in two lines whatever is chosen, as Skip, the first choice, showed nothing of the files, and the rows were to be compact.

## file-operations.md: While the Activity list is open no row changes place (not built: why)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Rows moving up would put the next row's Stop under a press aimed at the one that went.

## file-operations.md: Cut items are written too (not built: leaving cut items off the system's clipboard)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Not writing them would leave something older for Finder to paste, and clearing the clipboard would dim its Paste with no reason given;
a copy keeps the original.

## file-operations.md: Paste as File, a folder's right-click menu (not built: naming the file inside the folder, or asking the name first)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Not built: going into the folder to name the file there, which leaves the folder you were in, as Paste into Folder never does, or asking the name first, as New Folder does for a folder's menu, which adds a step to a quick drop.

## file-operations.md: Each picture keeps a sidecar it shares (not built: why a copy beside a JPEG costs little)

Behavior: [behavior/file-operations.md](../behavior/file-operations.md).

Lightroom and Bridge write a stem-named XMP for the RAW and keep a JPEG's edits inside it, so a copy beside a JPEG is mostly ignored.

## windows-and-panes.md: Hidden Files is the tab's, not a pane's (not built)

Behavior: [behavior/windows-and-panes.md](../behavior/windows-and-panes.md).

Why Hidden Files is one setting for the tab and not each pane's:
the tree is the tab's and would otherwise change at each pane switch, and hidden items are wanted for what is being done in the tab (a `.git`, a `.env`), as Finder's ⇧⌘. is one setting too.

## windows-and-panes.md: A new tab is where you are (not built)

Behavior: [behavior/windows-and-panes.md](../behavior/windows-and-panes.md).

Why: the Viewer shows the selection, so a new tab from it on nothing selected would come up empty;
and switching views already keeps the selection and scroll, so a new tab in the same view keeps them too.

## windows-and-panes.md: A tab's settings and a window's tabs are saved by name as tab views and window views (not built)

Behavior: [behavior/windows-and-panes.md](../behavior/windows-and-panes.md).

Not built: the window view and its "in This Window" as one item, with ⌥ showing the other, as AppKit swaps two items only while their keys differ by ⌥ alone: a key given to one and not the other split them into two items, and ⌥ with the first's key then did nothing.

## windows-and-panes.md: A tab view leaves folder views alone (not built)

Behavior: [behavior/windows-and-panes.md](../behavior/windows-and-panes.md).

Not built: a choice in each pane of whether the folder's view or the tab view comes first, as it held only in the folder the pane was on yet read as lasting, and changing the folder's own view covers the case.

## windows-and-panes.md: Favorites are changed where they are shown, as Finder's sidebar is (not built)

Behavior: [behavior/windows-and-panes.md](../behavior/windows-and-panes.md).

Not built: every symbol the system has, about 8,600, read with Apple's search words from the system's undocumented CoreGlyphs files, as a later macOS may change them, and most are letters, numbers and arrows.

## names-and-search.md: A search's conditions are typed in its text (not built)

Behavior: [behavior/names-and-search.md](../behavior/names-and-search.md).

Advanced Search… is named for who looks for it: someone who wants to search by size, date or kind, which the box lists to click;
with nothing searched yet there is no search to edit.

Not built: Picture Size (`picture:`) and Date Taken (`taken:`), as they alone would open each file, which downloads one kept in iCloud, and `taken:` before a day would find every item with no such date.

## names-and-search.md: A search says nothing of folders it couldn't read (not built)

Behavior: [behavior/names-and-search.md](../behavior/names-and-search.md).

A note of the folders a search couldn't read is not shown.
macOS keeps some folders in `~/Library` closed to every app (`Biome`, `Trial`, most of Apple's own apps' data), and a folder owned by another user is closed whatever the app is allowed, so a note would show on every search of Home or the disk, even with Full Disk Access.

## app.md: The search field is 200 pt wide, and 380 pt while it has the keyboard (not built)

Behavior: [behavior/app.md](../behavior/app.md).

Not built: growing to the left first, which needs a layout of the app's own, as lowering the visibility priority of the items before the field didn't change the system's order.
