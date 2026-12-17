# Lists: groups, columns, sizes and selection

Groups, the List's columns, sizes, the selection and the rename field, and the Icons view's previews and the caches behind them.
The plan for groups is [records/group-by.md](../../records/group-by.md).

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## Groups

### A folder's items and search results can be put in groups

View ▸ Group By, in every view: a folder by name, one of the four dates (Finder's relative groups, counted from midnight), size, kind, category or the first of an item's tags A to Z (as Sort by Tags reads them);
search results by any of these or by Folder.
A group's title is the name alone, in the system's secondary label color and Finder's layout with the app's own fonts;
the Previews label keeps the label's own color, as it sits on glass over the pictures.

- The groups keep a fixed order whatever the sort (newest dates and smallest sizes first, the rest A to Z), and the sort orders the items inside each, as in Finder.
  Reverse Group Order turns the groups around, those without a value still last.
- Groups don't collapse: no need was seen for chevrons, Collapse All and Expand All.
- In the List every group, the first too, has its title in a row of its own, and every title but the first has half a row above it;
  the Name column's title stays Name with its sort arrow, as the first group's name standing there read as a column called "Today".
  The stripes start again under each title.
- The Compact List's groups follow one another down a column, each under its title over a hairline, and go on in the next column only when there is no room left;
  a column that goes on with a group starts with its title again, fainter.
  ← and → go to the item at the same height in the column beside.
  Not built: each group starting a column of its own, as it read as disjointed.
- The grouping is the pane's, as its order is;
  a saved tab keeps it, and a folder's view and a tab view can keep it.
- For search results, dates, sizes and tags are read in the background, only the field needed and only while the results are ordered or grouped by it ("What the folder on screen needs is read for it" in [app.md](../app.md)).
  The list is ordered and grouped again when the read ends and at most once a second while it goes on.
  Values read stay while the same folder is searched;
  the same search run again reads them again, and the results' details read before (their sizes, dates and modes in the List, the status bar and the Info panel).
  Their short-lived cache is let go of first, those being read too, whose reads for the rows on screen stop, as the rows ask anew with the new run.
  So a file another app changed shows as it is now.

### Kind is what the system calls an item; Category is the app's own broad group

Kind, wherever it is (the column, Sort By, Group By, `kind:` in a search, the Info panel), is the system's word for the item, the one Finder's Kind column shows ("JPEG image", "Swift Source", "Folder"), asked once for each extension;
the words the app gives itself (Folder, Symbolic Link, Alias, Application, "MD File" where the system gives none) are in one place (`KindNames`).
In the List's Kind column, fixed kinds (folders, links, aliases, apps) and any file extension whose settled system kind is already cached in memory appear on the first frame without waiting for per-file metadata;
unseen extensions fill in as their metadata arrives.

Category is a few broad groups of the app's own (Pictures, Movies, Music, Presentations, PDFs, Documents, Fonts and 3D Models, Spreadsheets, Text, Source Code, Archives, Disk Images, Applications, Folders, Other).
It is found from the extension: its type where macOS knows one, and the app's own lists for the code and text macOS doesn't know (Rust, Go, Kotlin…) or takes for something else (`.ts` is TypeScript, not a video stream), so it is the same on every Mac (`FileCategory`).
Category has a column of its own after Kind (hidden until chosen), Sort By, Group By, `category:` in a search and the filter bar's Category;
Settings → Previews' switches are categories, those it doesn't name going by Everything else;
the Info panel's section for what a file is follows it too.
So Group By says the same as the Kind column beside it, and `.ts` or `.csv` is the same kind of file to Group By, Settings → Previews and `category:`.

Grouped by Kind, each kind is a group, A to Z, the folders' first with Folders First, items whose kind isn't read yet last;
grouped by Category, Other last.
Each kind as its own group goes against "Each kind as its own group: too many small groups" in the plan;
Category is the broad groups it wanted.

### Date Taken groups by day

In every view, off until chosen: a group for each day by its own date ("Wed, Oct 14", with the year when it isn't this one's), the latest first, its title followed by how many items it holds, as a shoot's photos are counted;
the items without a date taken last, in "No Date Taken".
A day's groups don't change at midnight, as they are no Today or Yesterday.

## Columns

### Date Added and Date Last Opened columns

The List has them and sorts by them, as Finder's.
Both are hidden until shown and sort newest first;
items without the date sort last.
Date Added (what Downloads is most often sorted by) comes with the folder's read, at no cost;
disks that don't keep it (FAT, exFAT, most shares) leave it empty.
The Info panel shows it under Dates, though Finder's Get Info leaves it out, as it is the date Downloads is most often sorted by and costs nothing to read.
Date Last Opened is read for the rows on screen, and for every item only while the folder is sorted or grouped by it or filtered by it in the Filter Bar;
the home folder's Desktop, Documents and Downloads show none of their own, as reading it there asks for permission.

### Tags column and Sort by Tags

In a folder's List and in search results'.
Hidden until shown;
each tag's dot (a ring for a tag without a color) and its name, with commas, as Finder's column has them.
It shows the tags read for the rows on screen, which the dots read already, so it reads nothing of its own.
Sort by Tags (View ▸ Sort By ▸ Tags, or the column's title) orders by each item's names A to Z, name by name, so items with the same tags sit together whatever order the tags were put on in ("Work, Apple" beside "Apple, Work");
the column still shows them in that stored order.
Items without tags come last either way.
The names are read for every item only while the list is sorted by them ("What the folder on screen needs is read for it" in [app.md](../app.md)), and for search results as a date is.
The column's header groups by Tags.
The dots beside a name say the tags' names as their tooltip, as a tag without a color has no dot.

### Date Taken is a group, an order and a List column

It is also the Date filter's field of that name: when a picture or movie was taken, read from the file, never a date the file system keeps.

- A picture's is from its EXIF (DateTimeOriginal, else DateTimeDigitized), the camera's clock as it showed it, read on this Mac's clock whatever offset the camera wrote (15:00 abroad reads 15:00 here, not moved into this Mac's zone; the Info panel says the offset beside it), read from the file's header with ImageIO's properties and never its pixels.
- A movie's is from its own metadata, read with AVFoundation from its header: QuickTime's creation date as the camera's clock, as a picture's, else the movie header's creation time, which is universal time, shown on this Mac's clock.
  A movie whose header takes longer than 10 seconds to read has none for now, and nothing is kept of it: the column, the order and the groups read it again with the folder's next listing, the Date filter when the folder is opened again or refreshed, so a share that stopped answering doesn't hold the filter at each change.
- Anything else has none: a folder, a document, a sidecar, a picture or movie without the date, or with one no clock shows (31 February).
  Only a file is read, and a link to one is read for what it leads to: a folder named like a picture, or a link to one, has none.
- Search results read their own, and each new walk of a search, another query's too, reads a movie's through a link again as the link first comes in it, for the column, the order and the groups, as a walk gives a link no time of its own.
- A time zone change reads every date taken again in the new zone, a picture's in the column too, whose camera's clock is kept as a clock time;
  a folder under a message that another couldn't be opened keeps the message, and is read in the new zone at its next read.
  A listing read in the zone that was the Mac's as the zone changed is read again once, when the pane has opened what it was sent to, and only if it still shows that folder and no message that a folder couldn't be opened (the folder behind one is read in the new zone at its next read);
  it is not read again for that folder and zone until a listing comes in the Mac's own zone or with no Date Taken.
  Grouped by Date Taken, a picture's group date in another zone is no change of the picture: its details are kept.
- A file in iCloud only is not read, so nothing is downloaded for it, and has none until it is downloaded and the folder listed again.
- The order and the groups read it for every item of the folder, only while chosen, as the listing is made ("What the folder on screen needs is read for it" in [app.md](../app.md));
  the column, hidden until shown, reads it for the rows on screen off the main thread and fills in as it comes, and is empty for an item with none.
  It sorts newest first, as the other dates.

### Fields and columns are listed in one order

Name, Date Modified, Date Created, Date Last Opened, Date Added, Date Taken, Size, Kind, Category, Tags, Permissions (search results put Folder after Name; Tags after Kind as Finder has it, and Category between them as Kind's companion), in every menu, the palette, Settings and Help: the order of Finder's column header menu.
A column shown takes its standard place among those shown;
one moved by hand stays there until it is hidden.
Date Created sorts too, newest first.

### The List's columns are chosen on its header

A right-click on a column title checks the columns shown, moves the one clicked left or right, sizes all to fit and resets them;
a title dragged sideways moves its column;
Name is always on and first.
View ▸ Columns has the same items, dimmed outside the List, where they would change columns out of sight.
A change goes to every folder the pane shows without columns of its own, or to the folder's view, unsaved until Save.
The menu doesn't say which, as a line at its top saying so read as out of place;
the folder view's symbol in the status bar says whether the folder has a view.
A folder's columns become its own in Folder View Options (the Column Visibility, Order and Sizes box).
Search results have the same menu with Group by for the column clicked, Folder too, and a title dragged there moves the results' own column.
Settings has no column checklists.
Not built: an Edit Columns popover and a button at the header's end, as the header's own menu is where a Mac list keeps its columns;
Keep Columns for "…" at the top of the header's menu, as a second way to do what the box in Folder View Options does, and different from it only under a view from above.

### List view's columns keep the widths they were given

A pane narrower than the columns scrolls sideways;
no column shrinks or hides to fit, and Name is never squeezed.
Widths change only when someone drags, steps or double-clicks a divider.

- A column narrowed with the list scrolled to its right end leaves empty room past the last column until the list is scrolled back, so nothing moves under the pointer.
  Not built: closing the list up when the drag ended, as the columns then moved at the release.
- The List's own scrolls go through the scroll view, not its clip view alone: macOS keeps its own record of where a trackpad left a list, and jumped back there the next time the width changed.

## Sizes

### One slider sets the Icons view's icon size and the Compact List's column width

The slider is in the status bar;
View ▸ Make Bigger, Make Smaller and Default Size do the same (⌘+, ⌘- and ⌘0; ⌘= and ⌘⇧= are ⌘+ too, as most keyboards type + with Shift).
Icons go from 32 to 128 pt in steps of 8, columns from 160 to 600 pt in steps of 40, the slider as the commands, so the slider gives no width the commands don't;
only Default Size gives the Compact List's default between steps;
the List has none.
An Icons item's column is its icon plus 40 pt, never below 80, so a name keeps a 78 pt label for its two lines.
Not built: dragging the gaps between columns, as nothing on screen shows they can be dragged.

### Each pane has its own columns and sizes

The columns a folder's List shows and their order belong to the pane, as their widths do: a change in one pane reaches no other, and two panes can show different columns.
A folder's view that keeps columns shows them in every pane.
The icon size, the Compact List's column width, the Previews view's sizes (one for each layout, with its layout and captions) and the List's column widths (a folder's and search results' apart) belong to the pane, as its view and order do, and are saved with it in a saved tab, and kept by a tab view that keeps the size.
The columns and sizes set last in any pane are the app's: a pane with none of its own starts from them, and a pane opened from another takes that pane's.
So a workspace brings its sizes back, and a size set for one folder's photos changes no other pane.
A saved pane without sizes of its own starts from the app's sizes and its window's widths.

### A pane's search results have a view of their own

The view, the order, the grouping, the List's columns shown, their order and widths, the icon size, the Compact List's column width and the Previews view's sizes (one for each layout), layout and captions, kept apart from the pane's folders'.
A change made over results is the pane's and is saved with it, every search the pane opens after shows it, and a folder's view never touches it.
As with sizes, the one set last in any pane is the app's;
a pane opened from another (New Tab, Duplicate Pane, Duplicate Tab, Reopen Closed Tab, Swap Panes, Move Tab to New Window) takes that pane's, and a launch brings each pane's back.
The view and the grouping are written to the app's as they are set, as the rest is, not taken from whichever pane is in front when the window is saved.
A saved pane without these of its own takes its columns, order and search options from its window and starts its results at its folders' sizes (the app's results sizes start at the app's folder sizes the same way), so an older save keeps them rather than going back to a new install's.
Folders First isn't there for results (they have no folders-first order) and is dimmed while they show.

### A size step keeps the place being looked at

A new icon size or column width keeps the item at the top left (Icons) or the column at the left (Compact List) in place.
The selection's lead stays in view if it was in view just before the step;
one out of view is left there.
A lead scrolled out of view also stays where it is through later layout changes (such as resizing the window or opening and closing the filter bar) and quiet list updates.
A lead in view stays in view as the list changes around it (a filter's key, items coming or going), in Rows too, where an item's place moves with the shapes before it, and as the pane changes width, a wider pane pushing the view back to the folder's new end included.

## The Icons view's previews and the caches

### Settings → Previews turns the Icons view's previews on or off by kind of file

Its kinds are the categories ("Kind is what the system calls an item; Category is the app's own broad group" [above](#kind-is-what-the-system-calls-an-item-category-is-the-apps-own-broad-group)).
A section of its own in Settings, with one switch for each kind: Pictures, Movies, Music, Presentations, PDFs, Documents, Fonts and 3D models, Spreadsheets, Text, Source code, and Everything else for the rest (often an app's own documents, whose app may draw their previews).
A note under the section's title, above the switches, says what they do.
Every kind is on at first, as Finder shows icon previews;
Restore Defaults turns them all on again.
Files with no extension, archives, disk images, links and email stay in Everything else.
A file of a kind turned off shows its kind's icon at once and is never asked of Quick Look;
the items on screen change as the switch does, in every window.
The Previews view shows every preview whatever the switches say, as previews are what it is for;
the List and the Compact List show icons only.
Turning kinds off makes a folder's previews come in sooner and spares Quick Look work, as measured in [the previews' pipeline](../../records/previews-pipeline.md).

### The Icons view's previews and the app's other caches keep what this Mac's memory allows

The Icons view's previews and the icons drawn for the views are kept in memory in proportion to this Mac's memory, so going back into a folder asks Quick Look for nothing again.
That a file has no preview is remembered apart, so it never pushes a picture out.
When macOS says memory is short, the caches let go of their oldest, and of more when it is very short.
No setting and no time-out: the share follows the Mac, and a cache lets go of what it no longer needs only when memory is wanted.
A preview Quick Look couldn't make of a file in iCloud only, offline, is asked for again once the file is downloaded.
The sizes and counts are in [the previews' pipeline](../../records/previews-pipeline.md).

- In the List, Icons, Compact List and Previews views, file-type icons are fetched and rasterized off the main thread, showing a cached generic folder or document icon briefly on the first encounter of an unseen file type so fast scrolls never wait on system icon IPC.
  Icons, Previews, the Filmstrip and the Viewer's multi-select tiles quantize cached icon bitmaps to standard pixel sizes (32–1024 px, at least 2× Retina for Viewer tiles).
- While scrolling in the List or grid views, visible rows' metadata (such as Kind and dates) and Finder tags are requested immediately on the leading edge and then at most every 35 ms as scrolling continues, cancelling stale reads for rows that left the screen and repainting arriving batches right away.
  Passive background folder-tree refreshes in the sidebar wait until scrolling stops, while user clicks in the sidebar apply immediately.
- In the List, each cell and the tag dots beside a name keep separate tooltip areas whose text (exact date, symbolic permissions, folder path, tag names) is formatted lazily on hover rather than while rows scroll in.

## Scrolling, selection, opening and rename

### A folder opened afresh in the List starts at its top and its left

Back and Forward put back where it was scrolled.
A rename with Name scrolled out of view scrolls back to the left first.

### Another order keeps the selection, as Finder does

In every view, of a folder or of search results: a sort, Folders First, other groups or the groups reversed.
The list is brought to the selection's lead in its new place, however it was scrolled;
with nothing selected it starts at its top, the List where it was scrolled sideways.
The day or the time zone changing regroups dates in the same order, and the list stays where it is.
Hidden files shown or hidden keep a folder's selection and where its list is scrolled, the lead still in view if it was.

### A double-click opens only the item both its presses were on

Rows can move between the two presses, as a list sorted by size takes each folder's size as it arrives: a second press on another item is a click of its own, which selects that item and opens nothing, and the next press on it opens it.
The presses are counted on the item by the pane itself;
in a window not in front, whose first press only brings it forward and never reaches the list, the second is counted as the system counts it, and opens the item as in Finder.
It opens that item alone: a selection of several that a click of its own narrowed before isn't brought back, as only a double-click whose first press narrowed it acts on them all.

### The rename field shows the whole name, growing as it is typed

In the Icons, Previews and Compact List views it wraps the name onto lines over the items under it, up to 8 lines before it scrolls:

- in the Icons view, centered under the icon and wider than the label up to 1¾ times its width (at most 320 unless the label is wider);
- in the Previews view, as wide as the picture's place, at its caption;
- in the Compact List, as wide as its column, lined up with the name.

It stays inside what is in view: moved up over the item where it would go below it, with no more lines than there is room for.
In the List it stays one line and grows to the right over the columns after Name, as far as the list in view goes, moved left where there is no room to the right.
A name never had line breaks and still has none: one pasted in becomes a space.
Finder's List view keeps the field in the Name column;
here it grows past it, as a field the width of a column was too small to edit a long name in.
Not built: the Compact List's field growing to the right as the List's does, as across other columns it ran over other items' names and was too busy.
