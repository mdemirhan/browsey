# Sidecars and XMP

How sidecar files fold into their pictures, in a folder and in search results, and what is read from a picture's XMP and its other sidecars, shown but never written.
How it was planned is in [records/photo-culling.md](../../records/photo-culling.md).

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## Sidecar files

### Sidecar files show as files, or fold into their pictures

Fold into Pictures at first.
A sidecar is a file a photo editor keeps beside a picture: a name that is a picture's (or a movie's) with `.xmp`, `.acr` (Lightroom Classic's heavy edits beside the XMP since 15.0), `.aae`, `.thm`, `.lrv`, `.dop`, `.pp3`, `.on1`, `.cos`, or `.srt` beside a movie, in the same folder;
both `IMG_0138.xmp` and darktable's `IMG_0138.ARW.xmp`.
`IMG_0138.ARW.xmp` belongs to `IMG_0138.ARW` alone, `IMG_0138.xmp` to every picture named `IMG_0138` (a RAW and its JPEG);
a file of those extensions with no picture of its name is an item as any other, so nothing goes unseen.
Names are compared as the folder's disk compares them: any case on a disk that ignores it, an accent encoded either way.
Which items are sidecars of which pictures is worked out from the listing's names alone, in one pass, off the main thread as the folder is read (`SidecarIndex`);
a folder with no file of those extensions costs a look at each extension, and choosing the other way of showing them reads nothing again.

### Only the preview views and the Viewer view's strip fold them

Preview Grid, Preview Rows and the Viewer view fold, each with its own choice, the Viewer's however it came ("The Viewer has its own captions, background behind pictures and sidecar choice" in [viewer.md](viewer.md)).
Other views are about files, and hiding XMPs there would be surprising.
In the Icons view, the List and the Compact List every sidecar shows as a file, whatever the pane's choice, which is kept: back in a preview view or the Viewer view they fold again.
Switching views takes the items shown again from the listing as it was read, with or without its sidecars, and reads nothing again;
a sidecar selected in another view with one of its pictures leaves the selection as a view that folds folds it away.

### A sidecar selected alone stays shown in a view that folds

It stays selected: Space on an XMP selected in the List opens that XMP in the Viewer, rather than the item beside it, and Preview Grid and Preview Rows show it too, the other sidecars folded.
It stays shown with the selection moved off it and through the folder read again (a save of it in the Viewer, a rating written to it, another app writing it), so nothing shifts under the person.
It folds once the pane leaves the view (into one that shows sidecars as files, or into one that folds with it no longer selected), goes to another folder, or shows or closes search results (closed, the folder's own selection comes back, the results' let go of first).
**Every way of folding keeps it alike** (`keepSidecarsShown`, one rule for all of them): a view switched to, Fold into Pictures chosen in View ▸ Sidecar Files or the status bar, and a fold that comes with a folder's or a tab view's options or Folder View Options, so folding never makes the selection give way to the item beside it.
Show as Files shows every sidecar, and Fold into Pictures chosen again keeps only those selected alone then.
A sidecar selected with any of its pictures folds into them as the view comes, as it belongs to that picture.

### View ▸ Sidecar Files ▸ Show as Files, or Fold into Pictures

Fold into Pictures at first, beside Hidden Files, checked;
no keys;
dimmed outside the preview views and the Viewer view.
The choice is each preview view's own, the pane's and the app's as set last, kept as the view's captions are: with its tab, in a pane opened from it, at quit, by a tab view and by a folder's view that keep that view's options (a change while the folder's view keeps them is the view's, unsaved until Save, as a layout chosen is).
Folder View Options and Tab View Options each have a Sidecar Files line in each preview view's options.
The status bar's options have the same, dimmed where the toolbar's view menu dims it, over search results, and nowhere else, whether or not the folder has sidecars, so it agrees with the toolbar.

### Folded, the sidecars leave the view, and their picture shows the extension

They leave the Previews view, or the Viewer view's steps and filmstrip where its own choice folds them, and the filter bar's counts, which follow what is shown.
A picture that has some shows the first one's extension in capitals, "XMP", **on its caption's name line**, where above a caption on the picture it would be a second band of marks over the name:
- under the picture, after the name, the two in the middle of the caption together, in a box of the caption's colors (the details' color on the text's faint, white on the pill of a selected name);
- on a caption on the picture's foot, at the right end of the name's line, white on a faint white box;
- with no caption, at the bottom right of what is drawn, white on the format's dark box.

The name is cut in its middle to leave the badge its room;
the badge gives way only before the name would be under 40 points.
The rename field covers the line and the badge with it.
The status bar's count says how many: "7 items · 6 with sidecars".

### Writes carry the sidecars of a folded picture

"Sidecars go with their pictures while folded" in [file-operations.md](../file-operations.md).

### Not built for sidecars

- Hiding sidecars with no mark, which gives no sign that a Move to Trash takes more than is seen.
- Stacks that open to their files, a second selection model and keys for files never looked at.

## Sidecars in search results

### Search results fold their sidecars with a choice of their own

Show as Files or Fold into Pictures, one for each preview view, kept with the results' sizes and captions in the pane's settings and by a tab view;
the app's as set last starts results that have none;
Fold into Pictures at first.
A folder's choice and the results' never change each other.
View ▸ Sidecar Files, the status bar's options and the toolbar's view menu choose the results' over results;
only the preview views and the Viewer view fold, as in a folder.

### The walk finds them, nothing more read

At the end of each folder it lists, it keeps the names with a sidecar's extension whose picture it matched (`SidecarIndex`), as results' sidecars beside the results;
`kind:image` finds the XMPs of the pictures it finds.
A link is noted as a file, picture or sidecar, as a folder's listing pairs it, though links are results only when asked for.
Each result and each sidecar beside it has its time and size as the folder's listing gives them, dot-named or not, so what is read of it is kept as a folder's item's is;
a link has neither, as in a listing, and what was read of it (its facts, what a shared sidecar says it is for) holds only until the folder is listed, or the search run, again.
A sidecar the search matched folds into its picture where the picture is a result too, and is an item where it isn't (`ext:xmp`).
The pane pairs them per folder;
Show Last Search Results folds as before, the sidecars kept with the results.
A folder the walk didn't list to its end (the search stopped, or met its limit) keeps no sidecars: one it noted might be shared with a picture it hadn't reached, and taken for one picture's alone would be moved with it;
its pictures show no mark and a write from the results leaves their sidecars where they are, the status saying the results stopped short.

### One rule pairs them, so no pairing acts on the wrong file

Only a folder the walk on screen listed to its end, holding a result and a sidecar, pairs its sidecars (`SearchUpdate.foldersListedWhole`).
There everything the walk found counts for which pictures share a sidecar: the results the typed text narrowed away as well as those shown, and the companions;
only the results shown are items.
So a sidecar a RAW and its JPEG share stays shared when typing narrows the results to one of them, and a Move to Trash or Delete Immediately of it leaves the sidecar, a Move copies it.
A new search, narrowed or not, keeps nothing of what the last walk found beside its results: the results it keeps pair nothing until its own walk lists their folders.
A write from this tab that puts a name into such a folder (a picture renamed, a sidecar copied) may give a sidecar there a picture the results don't know of (`Trip.ARW` beside a `Trip.JPG` renamed from the results): the sidecars that name could belong to are unpaired at once, the folder is listed again off the main thread, and its sidecars pair again as the folder is now.
A change made in another window or app is not seen until the search runs again, as the results don't watch their folders.

## XMP and the other sidecars

### A picture's XMP is read and shown, never written

Stars and rejections where pictures are drawn, labels and keywords in the Info panel, a sidecar's turn of a RAW applied;
nothing sorts, groups or searches by them, and the filter bar's Rating menu is the one way to narrow by them.
They are read from a picture's sidecars (as `SidecarIndex` pairs them, and by name beside the picture for the views that read no facts) and from its own XMP, by ImageIO, field by field from the packet that wins (`XMPSummary`).
A rating of 0 unrates as a rating would, from a sidecar or from the picture's own XMP an app has written since (dated), but not the 0 a camera writes into its own pictures, which says only that nothing rated them yet.

### A picture's own XMP with no date gives way to its XMP sidecar

For every field and every picture, as what a camera wrote, stars included, is older than any app's word on it;
both dated, the newer wins;
the picture's own dated beside a sidecar with no date wins for a picture that isn't a RAW and gives way for a RAW.
A sidecar that names another picture's extension is that picture's alone, for reading, and for folding and the writes that carry it once read after the folder shows.

### The views that read no facts read a RAW's own XMP one RAW of a disk at a time

They keep a picture's own XMP while its file is unchanged (`OwnXMPReads`), as the app crashed in macOS's RAW decoder with several such reads at once ([the investigation](../../records/raw-reads-at-once/README.md)).
The Icons view, the filmstrip and Info's picture find a RAW's own XMP from the picture alone, and Info and the viewer every picture's.
What a picture says is kept by its path while the file's device, inode, time and size stay the same, so a picture is read once and later asks cost a `stat`.
The lock is the disk's, so a disk that stopped answering holds back only its own RAWs, which reading it would hold anyway, never a listing or another disk's;
pictures other than RAWs don't go through the RAW decoder and aren't held back.
On a slow disk that still answers (a share), a first visit to a folder of RAWs that sidecars turn reads them in a line, and later visits read nothing ([the previews' pipeline](../../records/previews-pipeline.md)).

### The rating and the turn travel with the facts

Checked against the picture's and its sidecars' stamps, kept on disk with them.
A sidecar in iCloud only isn't read, which would download it: the picture's own shape, exposure and date are its facts for now, laid out and shown at once, but kept neither as final nor on disk, and read again as a picture in iCloud only is, so the stars and a RAW's turn come once the sidecar is on the Mac (kept under a stamp a download doesn't change, they would never come);
the Rating filter keeps such a rating as for now too, and asks for it again once a listing.
Only a sidecar whose contents are read (XMP, `.pp3`) holds the facts back so: one only named (an editing app's file, a camera's thumbnail) says the same in iCloud as on the Mac;
a picture's own XMP is read from the header already open, at no measurable cost.
A RAW with sidecars waits for its facts before its preview is asked for, so it is never drawn on its side and then turned;
previews are kept by the turn, so a sidecar rewritten with the same turn makes nothing again.

### A sidecar changed on disk reaches every view of its picture in the window

The viewers of both panes, whichever pane's list found it (one in the other pane follows this one's), with their filmstrips and the pictures they keep, made ahead or viewed before, and the Info panel's picture, drawn again by a new turn though the file itself didn't change;
search results draw a picture again when its sidecars come or go.

### The stars at the picture's bottom left in the format badge's dark box

"★4" under 100 points wide, a white ✕ on red for Rejected.
Where a picture is too small for every badge the stars stay and the format's and the sidecars' badges give way.
**On a caption on the picture's foot, "★4" before the name on its line**, white with no box (the ✕ keeps its red box), the name after it: always counted there, as the line is only as wide as the picture and five stars would leave a portrait's name a few letters.
Under the picture and with no caption they stay at the bottom left, in full where there is room, where they read at a glance down a column;
not on the caption's line there, as centred names would put the stars at another place under each picture.
The items shown together have the same.

### Info: Dimensions as the file stores them, the turn a row of Rating & Keywords

The Info panel's Dimensions stay as the file stores them, as Finder's;
the turn a sidecar gives a RAW is a row of Rating & Keywords.

### Search results show the stars of a picture's own XMP

Their sidecars come with search results' sidecars ("Sidecars in search results" above).

### What the stars and the sidecars cost is taken where a folder has sidecars

The facts of a folder without XMP files read none ([the previews' pipeline](../../records/previews-pipeline.md), [photo-culling-speed.md](../../records/photo-culling-speed.md)).
The facts take each picture's sidecars from the folder's listing.
So do the Viewer's (its picture's stars, label and turn, and a RAW's saved edits), the Info panel's and All Metadata's, for a picture of the folder the pane shows: what the folder's listing pairs with it, as it is kept (no copy is made), with nothing looked for beside it but one look at each sidecar found, which must still be a file there and not a link.
Not where the listing can't say, where a picture's sidecars are looked for beside it by name:
- search results;
- a picture the folder doesn't list (another item's Get Info, a file the listing hasn't caught up with);
- a folder on a share, whose changes from another Mac its watch may not hear, or on FAT or exFAT, which keep two spellings of an accent as two names (only this Mac's own APFS and HFS+ disks);
- a listing of several folders (the unified Trash);
- a picture whose name without its extension is a picture's (`IMG.ARW.JPG`, exported), whose `IMG.ARW.xmp` the listing leaves unpaired.

A folder read again that finds a picture's sidecars came, went or changed (by their times and sizes, whatever the change named) has every view of the window show it anew, and what the Viewer made of it is made again, whether or not a Viewer shows it then.
What the Viewer made of a picture remembers the listing's sidecars it was read with, and is made again when asked with a listing that says otherwise (a sidecar edited while the folder wasn't shown).

### A sidecar hidden by its flag is read with its picture

(`chflags hidden`, Windows' hidden attribute), while hidden files aren't shown, as any other: the folder's read keeps such files aside, unlisted, and pairs them with its pictures for what is read of them alone, so their stars and turn show in the Previews views, the Viewer and Info, and their changes are found as any sidecar's.
They aren't shown, folded (no mark, not counted in the status bar) or carried by a write on their picture, as no hidden file is;
a listing of several folders keeps none, as it would pair one disk's with another's pictures.

### Where no listing says them, the Viewer looks at the sidecars again by name

Search results, whose folders nothing watches, a share, a tab come back unwatched: a picture the Viewer shows from what it made before it was shown has its sidecars looked at again by name once it rests 150 ms, off the main thread, and is read again where its stars or turn differ.
The Viewer's own watch of the folder of the picture shown has it look at them as soon as one of their names changes.
The other looks (the turn of a RAW's picture in Icons, the filmstrip and Info's picture, and Convert Images) are always by name.

### Sidecars looked for by name, under the name each app gives them

Beside `IMG.ARW` (`OtherSidecars.namings`): an XMP, a RawTherapee `.pp3` and an ON1 `.on1` by either `IMG.ARW.xmp` or `IMG.xmp`, a DxO `.dop` by `IMG.ARW.dop`, a Photos `.aae` by `IMG.AAE`;
and in capitals as well only where the folder's disk tells case apart or doesn't say, asked at each look, as a disk that ignores case finds `IMG.XMP` asked for as `IMG.xmp`.
That is 8 looks for a picture's sidecars on a disk that ignores case (16 where it tells case apart), and 2 for its XMP alone ([sidecar-lookup.md](../../records/sidecar-lookup.md)).

### The other sidecars are read

A `.pp3`'s `Rank` (1–5, RawTherapee's stars;
0 none) and `ColorLabel` below an XMP's, in the stars, the Rating filter and Info.
A `.aae`, `.dop` or `.on1` says its app edited the picture where no XMP names one, and beside an XMP that does, or another such file, is no disagreement on Edited, as several apps' files are no dispute about who edited it.
A Capture One `.cos` or a Lightroom Classic `.acr` beside a picture folds into it and goes with it, but isn't read: a `.cos` is rarely beside its picture, and an `.acr` is beside an XMP that names the app.
A drone's `.srt` gives its movie's Location in Info.
`.thm` and `.lrv` aren't used: Quick Look was measured fast enough for movies.
