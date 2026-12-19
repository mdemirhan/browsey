# Quick Look, the Info panel and the status bar

Quick Look's key, the Info panel and its sections, permissions, the status bar's disk space, and how the system's special folders, packages and the startup disk are shown.

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## Quick Look

### Quick Look is ⌘Y, as in Finder

Space, Finder's other key for it, shows the selection in the Viewer view ("Space opens the selected file in the viewer" in [viewer.md](viewer.md)).
The File menu, Help and the toolbar's tooltip name ⌘Y;
Open in Viewer's item shows Space, which the window handles, as Rename's shows F2.
Quick Look's button is Finder's eye, and no other button shows an eye.

### Quick Look follows the window in front

With Quick Look open, another Browsey window coming forward shows the item selected there, as Finder does;
with nothing selected there, or a name that can't be read, Quick Look closes rather than staying open with nothing in it.

## The Info panel

### The Info panel shows the file's own picture

Where Quick Look has a preview (a photo, a PDF's first page) the panel's large icon is that preview, in its own proportions;
the icon shows until it comes, and stays for a file with none, for folders and for several items.
It is read for the one item shown, from the Icons view's store.
The List's rows keep the icon.

### The Info panel shows all an item has, in sections that keep their places

- General: Kind;
  in one place, Opens with for a file, Contains for a folder, Original for a link or an alias;
  Size, with its size on disk where there is room and its exact bytes in its tooltip and its Copy, an alias's own;
  Tags;
  Where.
- Dates: Created, Modified, Last opened, Added;
  a disk's only Created and Modified.
- A section for what the item is: Image, Movie, Sound, Document, Text, Application, Volume or Disk Image.
- Sharing & Permissions: Owner and Group, each who it is and what it may do on one line;
  Everyone;
  Mode as `644 · rw-r--r--`;
  Locked, Hidden and a hidden extension when set.
- Downloaded, for a file that says where it came from.
- More: the path, its type, iCloud, its Disk, its file ID and links, its extended attributes, Finder's comments.

Original takes the second row of a link or an alias, where a file has Opens with and a folder Contains, so every item but a disk has the same five rows in General in the same places, and Size, Tags and Where never move up a row from a file to an alias;
a link or an alias has no Opens with, as Finder's Get Info has none for an alias, the Open button and Open With having the app.
An alias's Size is its own, as Finder's.
More names the disk Disk, as Volume is the word of the disk's own section and its Kind.
Attributes are named in words where macOS or Finder keeps them (Quarantined, Downloaded from, Download date, Tags, Finder comment, Finder info, Resource fork, Last opened date, Text encoding, App access, Protected by macOS, Code signature once for all its parts), any other by its own name, and com.apple.provenance, which macOS puts on nearly every file, is left out;
their own names are the row's tooltip, as the raw names are noise for most files.
The item's own section comes right after Dates, before Sharing & Permissions, for every kind, as what a picture is, its camera and exposure, is what is looked for first in a folder of photos.
General and Dates keep their rows from item to item, a dash where a value isn't known or read yet, so moving from item to item moves nothing there;
the section of what a file is comes from its name, so it is there, with its dashes, before anything is read, and has the same rows for every file of its kind, but for a picture's EXIF.
The panel has no quick actions: what they would do is in the menus, the right-click menus and the toolbar.

### Image is Dimensions and Color, then what its EXIF says

Dimensions and Color are there for every picture, then each EXIF row only where the picture has it:

- HDR: `Gain map`, or `ProRAW` for an Apple camera's RAW, as the viewer renders it with its HDR;
  read from the file's list of its auxiliary pictures where ImageIO gives one, without decoding the gain map.
- Camera, Lens.
- Focal Length: `50 mm (75 mm equivalent)`, the 35 mm equivalent where the file gives one that differs.
- Exposure: `1/250 s · f/8 · ISO 200`.
- Compensation, in thirds and halves, `−2/3 EV`;
  none at 0 EV, which most cameras write on every picture.
- Mode (the exposure program), Metering.
- White Balance: `Manual (Daylight)`.
- Flash: `Fired, auto, red-eye reduction`, `Off`.
- Taken: the camera's clock, as Date Taken reads it, with the offset it wrote after it where there is room: `Nov 24, 2026, 9:12 AM (UTC+3)`.
- Location.
- Previews, what the file holds besides its picture: `Embedded JPEG 8192 × 5464 · RAW` for a camera RAW, `Thumbnail 160 × 120` for a JPEG or a HEIC with one of its own.

The EXIF rows come in with the rest of the picture's details, in the panel's one change, so a picture without EXIF (a screenshot) has no rows of dashes.
There is no Resolution (its dpi): it says nothing of a photo, and All Metadata… has it.
All of it is read from the picture's header by ImageIO, off the main thread, for the one item shown, a RAW's (CR2, CR3, NEF, ARW, RAF, DNG…) too, the size of its embedded JPEG and of a JPEG's or a HEIC's thumbnail without decoding the picture ([the previews' pipeline](../../records/previews-pipeline.md) says how).
A picture kept only in the cloud has what Spotlight says of it.

### All Metadata… ends Image

It is the system's small push button, as Edit… is, at the section's end where the values end, for a picture whose header ImageIO read (never one kept only in the cloud, which reading would download).
It opens a popover beside the panel, read when it opens, of every field ImageIO reads of the picture, grouped by where the file keeps it (Image, the plain values, then EXIF, EXIF Aux, TIFF, GPS, IPTC, DNG, then any other A to Z), A to Z within each.
Each field shows its name in words (ImageIO's own its tooltip) and its value as people read it: an exposure, an aperture, a focal length and a compensation as the rows say them, a mode in words, a date as the app writes one with its seconds, a version with dots, a list joined with commas.
A maker's own notes (`{MakerCanon}`, `{MakerApple}`) are left out: their fields are the maker's, mostly numbers no one can read.

**The picture's XMP follows, by namespace**: a group for each namespace of its own XMP ("XMP · Dublin Core"), then of each XMP sidecar ("IMG_0138.xmp · Camera Raw");
the known namespaces first (Basic, the rating's and the dates', then Dublin Core, Photoshop, Lightroom, Camera Raw), the rest by name, ImageIO's own (`hasXMP`, which no file holds) left out;
a field named in words, capitalized, its tooltip `prefix:Name`;
structures (masks, a tone curve's points) left out.
Of the picture's own, EXIF and TIFF aren't repeated: ImageIO fills them from the file's EXIF, which their groups show.

**A filter at its top**, as a RAW has 80 to 150 fields, with the keyboard in it as it opens: every word typed must be in a field's name, its ImageIO name, its value or its group's name, case and accents aside;
a group with nothing found goes, the groups keep their order, and "No Fields Match" stands in the table's place.
The popover keeps the size it opened at, so nothing moves while typing.
Esc empties it, a second Esc closes the popover;
↓ goes into the fields, the first selected.
A group's Copy, ⌘A and ⌘C act on the fields shown.
Empty each time it opens.

A right-click on a field copies its value, on a group's name its fields, a "Name: value" line each, on one of several fields selected those fields;
⌘C copies the fields selected and ⌘A selects them all.
It is not a command of the menus or the palette, as Edit… isn't: it acts on what the panel shows.

### A click on a section's title folds it

What is folded stays folded for every item and every window, and from one launch to the next, a preference (`infoFoldedSections`);
More is folded until it is first opened.
Every section folds, and says so with a chevron at the right end of its title.
The titles are in the text's own color and weight 600 at the rows' size, with a rule between one section and the next and none between the rows.
Not built: small grey titles with a chevron at their left and a rule under every row, which look amateurish.

### Owner and Group are one line each

`demo (you) · Read & Write`, which shortens to the room it has: `demo (you) · rw`, then the name cut short at its end, `de… (you) · rw`;
its tooltip and its Copy have the whole of it, as the name on a second line would make the rows twice as tall as they need be.
There is no You can row.

### Where is the folder it is in, with a button that copies the path

It is text on one line cut at its start so the folder it is in stays, with a small button that copies the item's path;
no other row has a copy button.
It is not a link, as a click that opened the folder would move the panel to it and leave the list where it was, and More has no Path of its own, which would say the same.

### Copying and selecting in the panel

A right-click anywhere gives a Copy: a row's title or value copies its value whole, a dash too, Opens with the app's name;
the name and the line under it theirs;
a section's title its rows, a "Label: value" line each.
Plain text is selectable;
a right-click on a value selects the whole of it, whichever word it lands on, and gives the system's text menu, whose Copy copies it, every value alike, where the system's own right-click selects the word under the pointer, all of a one-word value and part of a longer one.
That menu's Copy copies the row's value whole, as a right-click on its title does, where what shows was shortened to fit: Size with its bytes, an owner's access in words.
Where keeps the system's right-click, which selects in it.
Its text is drawn by the system's own text field, so selecting it doesn't move it, as text drawn by the app's own text box moves by up to 1.5 pt when the selection's editor lays the letters out a little wider or narrower.

### Values are one line each

Their whole text is in their tooltip and there to select, so no row grows as its value comes in;
the tags, the attributes and the comments take their lines.
The name under the icon is one line too, cut short at its end, the whole of it in its tooltip, to select and in its Copy, so nothing under it moves from item to item.
A list in More (Attributes, Comments) takes a line for each item however short they are, and is as wide as its longest line, so the room beside it gives the row's Copy as beside any value.
What would be a second line goes first where a value doesn't fit:

- Size `18 KB (20 KB on disk)`, then `18 KB`;
- Dimensions `4032 × 3024 (12.2 MP)`, then `4032 × 3024`;
- Color `Display P3 · 8-bit, alpha`, then `Display P3 · 8-bit`, then `Display P3`;
- Focal Length with its equivalent, then the length;
- White Balance with its light, then the balance;
- a RAW's Previews, `Embedded JPEG 8192 × 5464 · RAW`, then `JPEG 8192 × 5464 · RAW`;
- Available with what is purgeable, then the space;
- From the site, the whole address in its tooltip and its Copy.

### A disk's Sharing & Permissions has no Edit…

It says whether the disk respects ownership, and only where it does Owner, Group and Everyone.
The startup disk is the system's, owned by root on a disk that can only be read, where Edit… would lead to a popover that changes nothing and looks dangerous, and a disk that ignores ownership gives its owner and mode no say.
Its Ownership row is there, not in Volume.
A disk's Kind is Volume in the panel, where its listing calls it a folder.

### Disk Image tells the format, file systems, capacity and encryption

A disk image (a .dmg, .sparseimage, .sparsebundle, .iso and the rest DiskImageMounter opens) has Disk Image: Format (`Compressed (LZFSE)`, `Read-only`, `Read/write`, `DVD/CD master`, `Sparse`, `Sparse bundle`), File system (as Disk Utility names it, each one once, in the order of the partitions, the EFI System Partition left out), Capacity (what it holds once mounted) and Encrypted.
They are read from the image's own bytes, never by attaching it or asking hdiutil or diskutil, as those are slow, fail on some images and can wait for a password ([behavior-measurements.md](../../records/behavior-measurements.md) has the details).
What is read: UDIF stored as it is or compressed with zlib, bzip2, LZFSE or LZMA, sparse images and bundles, raw images;
GPT, Apple and MBR partition maps with 512-byte sectors;
APFS, Mac OS Extended (journaled, case-sensitive), ExFAT, MS-DOS (FAT12, 16, 32), NTFS, ISO 9660 and UDF.
Anything else is a dash, never a guess: an encrypted image says only that it is, ADC compression and split images say no file system, and raw bytes in which no disk is recognized say nothing.
A link to an image says what the image it leads to holds, as a link to a picture says the picture's size;
a folder named as an image file ("Backups.img") is a folder, with no Disk Image, as only a sparse bundle is an image kept in one.
The images are often downloads, so nothing in one is trusted: every offset is checked against the file, a place in one that is past any disk isn't followed, only plain files are read, so a pipe where a sparse bundle keeps a file isn't waited for, and no plist or chunk over 16 MB is read.
No Mounted row, which would need hdiutil, and no Signed by.

### It changes once, whole, and in place

Another item is read at once, and the panel keeps the item it shows until its quick answers are in (its properties, its details, its apps, its tags), then shows it in one change ([behavior-measurements.md](../../records/behavior-measurements.md) has the times).
Past 100 ms (`InfoMetrics.holdGrace`, under the tenth of a second within which a change still reads as immediate) it shows it with what the list knows of it and a dash for the rest, and each answer fills its value where it is;
the 100 ms run from the first change not yet shown, so an arrow key held down shows an item every tenth of a second at least.
While it keeps the item before, what its buttons and links act on is that item: Tags… and Edit… stay with it, and Open, Open With and the size controls do nothing for that moment.
Answers that come within a frame of each other are shown in one change, and the panel is built anew only when its rows are others.
The apps a kind of file opens with are kept by its extension, so the next file of a kind shows them at once while macOS is asked again, and Opens with never empties from one PDF to the next.
A folder read again waits 80 ms before it is read.
The hero's icon and picture load only for another item, the Open button's app icon only for another app, and its title keeps the icon's room while the icon comes.

### What is read for it is read in the background, after the item settles

Most of it comes from the file system's attributes.
A picture's header, a PDF's pages and a movie's or a sound's tracks are read from the file itself, which costs less than asking Spotlight and needs no index;
Spotlight is asked for a file kept only in iCloud, which reading would download, and for what only it reads (a Word or Pages document).
A disk's name and format are kept for each disk while the app runs.
The lines of a text file are counted only for one on disk under 10 MB, once for the file as it is: a folder read again asks for its item's details again, and a file that hasn't changed (its file ID, size and time) isn't read whole a second time, so five changes in the folder don't read a 10 MB log five times, while one that couldn't be read is asked again.
An app's version and the rest of its Info.plist are read from the file each time, not through `Bundle`, which answers what it read first for as long as the app runs, so an app updated meanwhile would show its version of before.
Who signed an app and whether Apple notarized it is a code check without going online, read after the rest with a dash until it comes, as it costs a few ms, up to a few hundred for a large app.

### Several items show only what fits

Kinds (each kind with how many, the most first), Contains with folders among them, Size, Tags, Where (their folder, or "Several folders");
Created and Modified as one range each;
Mode (each with how many).
A value that grows with the items is on one line, or says how many there are where it doesn't fit ("3 kinds", "3 modes").
All of it comes from the window's listing;
nothing more is read for several items.

### Permissions are changed from the Info panel

Edit…, the system's small push button before the chevron of the Sharing & Permissions title, opens a popover for the items the panel describes, the one item or the several selected: their name and what they are, Read, Write and Run (Open for folders, Run/Open for both) for the owner, the group and everyone, the Mode (`644`, or Mixed) with its letters, Locked and the Hidden flag.
A box on some of the items shows –;
a click puts it on all of them, the next takes it off all of them, and only that bit changes on each item, so a Write for the group keeps a script's Run.
A mode typed (`644`, `0644` or `rw-r--r--`) and Return sets the nine bits of every item.
Each change is written at once, after the ones before it, as Tags… writes: there is no Done, and Esc or a click outside closes it.
Only taking away your own Open of a folder of yours asks first ("Turn Off Open for You?").
Everything changed while it is open is one Undo, named "Permissions of “a.txt”" or "Permissions of 3 Items": Undo puts back each item's mode and flags as they were when it opened, and Redo the last of it;
an item changed since by something else is left as it is, and said, and so is another kind of item in its place (a folder where the file was).
A link is left as it is.
Items that aren't yours, in the Trash or on a disk that can only be read show their permissions with nothing to change, and a line that says why.
It doesn't change the owner or the group, ask for an administrator's password, or apply the change to the items inside a folder.

## The status bar and how items are drawn

### There is no Info Row

Not built: a strip under the list with the item's icon, name, kind, the one fact of its kind and when it changed, as almost all it would say is said elsewhere ([behavior-not-built.md](../../records/behavior-not-built.md) has the reasons).
What only it would say is in the status bar: Calculate for a folder not measured yet, and the room left on the disk (below).
There is no View ▸ Info Row or toolbar button for it, and ⇧⌘I has no command.
Folders are measured by themselves only while the Info panel is open;
the status bar, always on screen, starts no measurement.

### The status bar says the room left on the disk where it is asked for

At a disk's top folder with nothing selected ("4 items · 1.3 TB available"), and for a disk that is the one item selected, its own.
With Settings → General ▸ Show available space in every folder, in every folder too, with a selection or without, after the size and its control: "17 items · 3.2 GB · 1.3 TB available".
The setting is the app's, one value everywhere, and off at first, so the line stays short, as Finder too shows it only with its status bar, which is off at first.
None over search results, or in a Trash that lists other disks' items.
It is the file system's count of free blocks (`statfs`), not Finder's, which adds what macOS can clear (snapshots, caches) and takes a system service ([behavior-measurements.md](../../records/behavior-measurements.md) has the times);
the two read the same ("1.3 TB") but on a nearly full disk, and the free blocks are what a copy can count on.
It is kept by disk, the mount a folder is in by the kernel's mount table, which asks no disk: every folder on one disk shares what was read of it, so a pane going into another folder there keeps saying it while it is read again, and the line stays still.
It is read off the main thread, at most once at a time for a disk shown, and again when a pane goes to another folder, when a folder shown is read again (every folder shown, so two panes on one disk agree, at most every 2 s), when a write of the app's ends and when the app comes to the front.
No timer reads it, so a change made elsewhere shows at the next of those.
In a narrow pane it is the first of the status text's details to give way.

### The folders drawn by the system are the real special folders, by path

They are the startup disk's `/Applications`, `/Developer`, `/Library`, `/System` and `/Users`, and the home folder's Applications, Desktop, Documents, Downloads, Library, Movies, Music, Pictures and Public.
A folder of one of these names elsewhere is someone's own and an ordinary folder, tag color and all.

### A folder is one item when the system says it is a package

A folder with one of 37 known package extensions (`.app`, `.rtfd`, `.photoslibrary`, `.sparsebundle`, `.key` and the rest) is one without asking.
A folder with any other extension is one when it has the bundle bit, which the folder read gives already, or when its extension is a package type macOS or an installed app declares (a UTM or Parallels machine, a script bundle, a `.dSYM`), asked of the type database once per extension per read.
It then shows with the system's kind, sorts with the files and isn't in the tree.
A name without an extension is a plain folder.
Search results go by the list and the type alone, as a search reads nothing of an item but its folder's entry.
The folder itself is never asked (`isPackageKey`), as macOS checks every look into another app's data, which is slow and could ask for permission ([behavior-measurements.md](../../records/behavior-measurements.md) has the times).

### The startup disk is shown by its real name

It is shown as other disks are, and windows and the Go menu follow a rename.
Help and Settings → Shortcuts keep "Macintosh HD", as they name a command.
