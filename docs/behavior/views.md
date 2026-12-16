# Views and what they show: how they work

The List, Icons, Compact List, Preview Grid, Preview Rows and Viewer views, their sizes, groups, a folder's own view, the viewer, Quick Look, and how items are named and drawn.

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../decisions.md).

## Groups

- **A folder's items, and search results, can be put in groups**.
  View ▸ Group By, in every view: a folder by name, one of the four dates (Finder's relative groups, counted from midnight), size, kind, category or the first of an item's tags A to Z (as Sort by Tags reads them);
  search results by any of these or by Folder.
  A group's title is the name alone, in the system's secondary label color and Finder's layout with the app's own fonts;
  the Previews label keeps the label's own color, as it sits on glass over the pictures.
  The plan is [records/group-by.md](../records/group-by.md).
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
  - **Kind is what the system calls an item; Category is the app's own broad group**.
    Kind, wherever it is (the column, Sort By, Group By, `kind:` in a search, the Info panel), is the system's word for the item, the one Finder's Kind column shows ("JPEG image", "Swift Source", "Folder"), asked once for each extension (`FileKind`, through `KindLabeler`);
    the words the app gives itself (Folder, Symbolic Link, Alias, Application, "MD File" where the system gives none) are in one place (`KindNames`).
    In the List's Kind column, fixed kinds (folders, links, aliases, apps) and any file extension whose settled system kind is already cached in memory appear on the first frame without waiting for per-file metadata; unseen extensions fill in as their metadata arrives.
    Category is a few broad groups of the app's own (Pictures, Movies, Music, Presentations, PDFs, Documents, Fonts and 3D Models, Spreadsheets, Text, Source Code, Archives, Disk Images, Applications, Folders, Other), from the extension's type where macOS knows one and the app's own lists for the code and text it doesn't know or names otherwise (`.ts` is TypeScript), so it is the same on every Mac (`FileCategory`).
    Category has a column of its own after Kind (hidden until chosen), Sort By, Group By, `category:` in a search and the filter bar's Category;
    Settings → Previews' switches are categories, those it doesn't name going by Everything else;
    the Info panel's section for what a file is follows it too.
    So Group By says the same as the Kind column beside it, and one list of categories serves Group By, Settings → Previews and `category:` in a search, so `.ts` or `.csv` is the same kind of file to each.
    Grouped by Kind, each kind is a group, A to Z, the folders' first with Folders First, items whose kind isn't read yet last;
    grouped by Category, Other last.
    Each kind as its own group goes against "Each kind as its own group: too many small groups" in [records/group-by.md](../records/group-by.md);
    the broad groups it wanted are Category.
  - **Date Taken groups by day**, in every view, off until chosen: a group for each day by its own date ("Wed, Oct 14", with the year when it isn't this one's), the latest first, its title followed by how many items it holds, as a shoot's photos are counted;
    the items without a date taken last, in "No Date Taken".
    A day's groups don't change at midnight, as they are no Today or Yesterday.
  - For search results, dates, sizes and tags are read in the background, only the field needed and only while the results are ordered or grouped by it ("What the folder on screen needs is read for it" in [app.md](app.md)).
    The list is ordered and grouped again when the read ends and at most once a second while it goes on.
    Values read stay while the same folder is searched;
    the same search run again reads them again, and the details of the results read before (their sizes, dates and modes in the List, the status bar and the Info panel), with the short-lived cache of them let go of first (those being read too, whose reads for the rows on screen stop, as the rows ask anew with the new run), so a file another app changed shows as it is now.

## Columns and sizes

- **The List has Date Added and Date Last Opened columns, and sorts by them**, as Finder's.
  Both are hidden until shown and sort newest first;
  items without the date sort last.
  Date Added (what Downloads is most often sorted by) comes with the folder's read, at no cost;
  disks that don't keep it (FAT, exFAT, most shares) leave it empty.
  The Info panel shows it under Dates, though Finder's Get Info leaves it out, as it is the date Downloads is most often sorted by and costs nothing to read.
  Date Last Opened is read for the rows on screen, and for every item only while the folder is sorted or grouped by it or filtered by it in the Filter Bar;
  the home folder's Desktop, Documents and Downloads show none of their own, as reading it there asks for permission.
- **The List has a Tags column, and sorts by tags**, in a folder's List and in search results'.
  Hidden until shown;
  each tag's dot (a ring for a tag without a color) and its name, with commas, as Finder's column has them.
  It shows the tags read for the rows on screen, which the dots read already, so it reads nothing of its own.
  Sort by Tags (View ▸ Sort By ▸ Tags, or the column's title) orders by each item's names A to Z, name by name, so items with the same tags sit together whatever order the tags were put on in ("Work, Apple" beside "Apple, Work");
  the column still shows them in that stored order.
  Items without tags come last either way.
  The names are read for every item only while the list is sorted by them ("What the folder on screen needs is read for it" in [app.md](app.md)), and for search results as a date is.
  The column's header groups by Tags.
  The dots beside a name say the tags' names as their tooltip, as a tag without a color has no dot.
- **Date Taken is a group, an order and a List column**, and the Date filter's field of that name: when a picture or movie was taken, read from the file, never a date the file system keeps (the owner's decision, 2026-12-12).
  A picture's is from its EXIF (DateTimeOriginal, else DateTimeDigitized), the camera's clock as it showed it, read on this Mac's clock whatever offset the camera wrote (15:00 abroad reads 15:00 here, not moved into this Mac's zone; the Info panel says the offset beside it), read from the file's header with ImageIO's properties and never its pixels.
  A movie's is from its own metadata, read with AVFoundation from its header: QuickTime's creation date as the camera's clock, as a picture's, else the movie header's creation time, which is universal time, shown on this Mac's clock.
  A movie whose header takes longer than 10 seconds to read has none for now, and nothing is kept of it: the column, the order and the groups read it again with the folder's next listing, the Date filter when the folder is opened again or refreshed, so a share that stopped answering doesn't hold the filter at each change.
  Anything else has none: a folder, a document, a sidecar, a picture or movie without the date, or with one no clock shows (31 February).
  Only a file is read, and a link to one is read for what it leads to: a folder named like a picture, or a link to one, has none.
  Search results read their own, and each new walk of a search, another query's too, reads a movie's through a link again as the link first comes in it, for the column, the order and the groups, as a walk gives a link no time of its own.
  A time zone change reads every date taken again in the new zone, a picture's in the column too, whose camera's clock is kept as a clock time;
  a folder under a message that another couldn't be opened keeps the message, and is read in the new zone at its next read.
  A listing read in the zone that was the Mac's as the zone changed is read again once, when the pane has opened what it was sent to, and only if it still shows that folder and no message that a folder couldn't be opened (the folder behind one is read in the new zone at its next read);
  it is not read again for that folder and zone until a listing comes in the Mac's own zone or with no Date Taken.
  Grouped by Date Taken, a picture's group date in another zone is no change of the picture: its details are kept.
  A file in iCloud only is not read, so nothing is downloaded for it, and has none until it is downloaded and the folder listed again.
  The order and the groups read it for every item of the folder, only while chosen, as the listing is made ("What the folder on screen needs is read for it" in [app.md](app.md));
  the column, hidden until shown, reads it for the rows on screen off the main thread and fills in as it comes, and is empty for an item with none.
  It sorts newest first, as the other dates.
- **Fields and columns are listed in one order**: Name, Date Modified, Date Created, Date Last Opened, Date Added, Date Taken, Size, Kind, Category, Tags, Permissions (search results put Folder after Name; Tags after Kind as Finder has it, and Category between them as Kind's companion), in every menu, the palette, Settings and Help: the order of Finder's column header menu, used everywhere.
  A column shown takes its standard place among those shown;
  one moved by hand stays there until it is hidden.
  Date Created sorts too, newest first.
- **The List's columns are chosen on its header**.
  A right-click on a column title checks the columns shown, moves the one clicked left or right, sizes all to fit and resets them;
  a title dragged sideways moves its column;
  Name is always on and first.
  View ▸ Columns has the same items, dimmed outside the List (as the captions are outside the preview views), where they would change columns out of sight.
  A change goes to every folder the pane shows without columns of its own, or to the folder's view, unsaved until Save.
  The menu doesn't say which, as a line at its top saying so read as out of place;
  the folder view's symbol in the status bar says whether the folder has a view.
  A folder's columns become its own in Folder View Options (the Column Visibility, Order and Sizes box), as every other setting does.
  Search results have the same menu with Group by for the column clicked, Folder too, and a title dragged there moves the results' own column.
  Settings has no column checklists.
  Not built: an Edit Columns popover and a button at the header's end, as the header's own menu is where a Mac list keeps its columns;
  Keep Columns for "…" at the top of the header's menu, as a second way to do what the box in Folder View Options does, and different from it only under a view from above.
- **List view's columns keep the widths they were given.**
  A pane narrower than the columns scrolls sideways;
  no column shrinks or hides to fit, and Name is never squeezed.
  Widths change only when someone drags, steps or double-clicks a divider.
  - A column narrowed with the list scrolled to its right end leaves empty room past the last column until the list is scrolled back, so nothing moves under the pointer.
    Not built: closing the list up when the drag ended, as the columns then moved at the release.
  - The List's own scrolls go through the scroll view, not its clip view alone: macOS keeps its own record of where a trackpad left a list, and jumped back there the next time the width changed.
- **The Icons view's icon size and the Compact List's column width are set with one slider in the status bar**, and with View ▸ Make Bigger, Make Smaller and Default Size (⌘+, ⌘- and ⌘0; ⌘= and ⌘⇧= are ⌘+ too, as most keyboards type + with Shift).
  Icons go from 32 to 128 pt in steps of 8, columns from 160 to 600 pt in steps of 40, the slider as the commands, so the slider gives no width the commands don't;
  only Default Size gives the Compact List's default between steps;
  the List has none.
  An Icons item's column is its icon plus 40 pt, never below 80, so a name keeps a 78 pt label for its two lines.
  Not built: dragging the gaps between columns, as nothing on screen shows they can be dragged.
- **Settings → Previews turns the Icons view's previews on or off by kind of file**, its kinds the categories ("Kind is what the system calls an item; Category is the app's own broad group").
  A section of its own in Settings, with one switch for each kind: Pictures, Movies, Music, Presentations, PDFs, Documents, Fonts and 3D models, Spreadsheets, Text, Source code, and Everything else for the rest (often an app's own documents, whose app may draw their previews).
  A note under the section's title, above the switches, says what they do.
  Every kind is on at first, as Finder shows icon previews;
  Restore Defaults turns them all on again.
  Files with no extension, archives, disk images, links and email stay in Everything else.
  A file of a kind turned off shows its kind's icon at once and is never asked of Quick Look;
  the items on screen change as the switch does, in every window.
  The Previews view shows every preview whatever the switches say, as previews are what it is for;
  the List and the Compact List show icons only.
  A file's kind is found from its extension: its type where macOS knows one, and the app's own lists for the code and text macOS doesn't know (Rust, Go, Kotlin…) or takes for something else (`.ts` is TypeScript, not a video stream).
  Turning kinds off makes a folder's previews come in sooner and spares Quick Look work, as measured in [the previews' pipeline](../records/previews-pipeline.md).
- **The Icons view's previews, and the app's other caches, keep what this Mac's memory allows**.
  The Icons view's previews and the icons drawn for the views are kept in memory in proportion to this Mac's memory, so going back into a folder asks Quick Look for nothing again.
  In the List, Icons, Compact List and Previews views, file-type icons are fetched and rasterized off the main thread, showing a cached generic folder or document icon briefly on the first encounter of an unseen file type so fast scrolls never wait on system icon IPC; Icons, Previews, the Filmstrip and the Viewer's multi-select tiles quantize cached icon bitmaps to standard pixel sizes (32–1024 px, at least 2× Retina for Viewer tiles).
  While scrolling in the List or grid views, visible rows' metadata (such as Kind and dates) and Finder tags are requested immediately on the leading edge and then at most every 35 ms as scrolling continues, cancelling stale reads for rows that left the screen and repainting arriving batches right away; passive background folder-tree refreshes in the sidebar wait until scrolling stops, while user clicks in the sidebar apply immediately.
  In the List, each cell and the tag dots beside a name keep separate tooltip areas whose text (exact date, symbolic permissions, folder path, tag names) is formatted lazily on hover rather than while rows scroll in.
  That a file has no preview is remembered apart, so it never pushes a picture out.
  When macOS says memory is short, the caches let go of their oldest, and of more when it is very short.
  No setting and no time-out: the share follows the Mac, and a cache lets go of what it no longer needs only when memory is wanted.
  A preview Quick Look couldn't make of a file in iCloud only, offline, is asked for again once the file is downloaded.
  The sizes and counts are in [the previews' pipeline](../records/previews-pipeline.md).
- **Each pane has its own columns**.
  The columns a folder's List shows and their order belong to the pane, as their widths do: a change in one pane reaches no other, and two panes can show different columns.
  The ones set last in any pane are the app's, which a pane with none to copy starts from;
  a pane opened from another takes that pane's (as sizes, below).
  A folder's view that keeps columns shows them in every pane.
- **Each pane has its own sizes**.
  The icon size, the Compact List's column width, the Previews view's sizes (one for each layout, with its layout and captions) and the List's column widths (a folder's and search results' apart) belong to the pane, as its view and order do, and are saved with it in a saved tab, and kept by a tab view that keeps the size.
  The size set last in any pane is the app's: a pane with none of its own starts from it, and a pane opened from another takes that pane's.
  So a workspace brings its sizes back, and a size set for one folder's photos changes no other pane.
  A saved pane without sizes of its own starts from the app's sizes and its window's widths.
- **A pane's search results have a view of their own**: the view, the order, the grouping, the List's columns shown, their order and widths, the icon size, the Compact List's column width and the Previews view's sizes (one for each layout), layout and captions, kept apart from the pane's folders'.
  A change made over results is the pane's and is saved with it, every search the pane opens after shows it, and a folder's view never touches it.
  As with sizes, the one set last in any pane is the app's, which a pane with none to copy starts from;
  a pane opened from another (New Tab, Duplicate Pane, Duplicate Tab, Reopen Closed Tab, Swap Panes, Move Tab to New Window) takes that pane's, and a launch brings each pane's back.
  The view and the grouping are written to the app's as they are set, as the rest is, not taken from whichever pane is in front when the window is saved.
  A saved pane without these of its own takes what it doesn't say from its window, which showed the same columns, order and search options in every pane, and starts its results at its folders' sizes;
  the app's results sizes start at the app's folder sizes the same way.
  So an older save keeps its columns, order and search options rather than going back to a new install's.
  Folders First isn't there for results (they have no folders-first order) and is dimmed while they show.
- **A folder opened afresh in the List starts at its top and its left**;
  Back and Forward put back where it was scrolled.
  A rename with Name scrolled out of view scrolls back to the left first.
- **Another order keeps the selection, as Finder does**, in every view, of a folder or of search results: a sort, Folders First, other groups or the groups reversed.
  The list is brought to the selection's lead in its new place, however it was scrolled;
  with nothing selected it starts at its top, the List where it was scrolled sideways.
  The day or the time zone changing regroups dates in the same order, and the list stays where it is.
  Hidden files shown or hidden keep a folder's selection and where its list is scrolled, the lead still in view if it was.
- **A double-click opens only the item both its presses were on.**
  Rows can move between the two presses, as a list sorted by size takes each folder's size as it arrives: a second press on another item is a click of its own, which selects that item and opens nothing, and the next press on it opens it.
  The presses are counted on the item by the pane itself; in a window not in front, whose first press only brings it forward and never reaches the list, the second is counted as the system counts it, and opens the item as in Finder.
  It opens that item alone: a selection of several that a click of its own narrowed before isn't brought back, as only a double-click whose first press narrowed it acts on them all.
- **The rename field shows the whole name, growing as it is typed**.
  In the Icons, Previews and Compact List views it wraps the name onto lines over the items under it:
  centered under the icon and wider than the label up to 1¾ times its width (at most 320 unless the label is wider) in the Icons view, as wide as the picture's place in the Previews view, at its caption, and as wide as its column, lined up with the name, in the Compact List, up to 8 lines before it scrolls,
  inside what is in view: moved up over the item where it would go below it, with no more lines than there is room for.
  In the List it stays one line and grows to the right over the columns after Name, as far as the list in view goes, moved left where there is no room to the right.
  A name never had line breaks and still has none: one pasted in becomes a space.
  Finder's List view keeps the field in the Name column;
  here it grows past it, as a field the width of a column was too small to edit a long name in.
  Not built: the Compact List's field growing to the right as the List's does, as across other columns it ran over other items' names and was too busy.
- **A size step keeps the place being looked at**.
  A new icon size or column width keeps the item at the top left (Icons) or the column at the left (Compact List) in place.
  The selection's lead stays in view if it was in view just before the step;
  one out of view is left there.
  A lead scrolled out of view also stays where it is through later layout changes (such as resizing the window or opening and closing the filter bar) and quiet list updates.
  A lead in view stays in view as the list changes around it (a filter's key, items coming or going), in Rows too, where an item's place moves with the shapes before it, and as the pane changes width, a wider pane pushing the view back to the folder's new end included.

## A folder's own view

- **A folder can keep its own view**.
  Layout ▸ Remember View for This Folder keeps every setting: the view (with the view the Viewer closes to, where it is the Viewer), the grouping, the order, Folders First, and each view's own options, each line of them a setting of its own (the Icons view's icon size, the List's columns, the Compact List's column width, each preview view's size, captions, background and sidecars, and the Viewer's background, sidecar choice, Read or Edit and picture tools).
  A pane still carries its own settings from folder to folder;
  a folder's view is laid over them while the pane shows that folder, and leaving puts back what the pane carried, so a photo folder kept in Previews doesn't bring Previews into Downloads.
  A setting the folder's view doesn't keep follows the pane.
  Hidden files stay the tab's, and search results keep their own view.
  Not built: a default view for every other folder, like Finder's Use as Defaults, as the pane would stop carrying its settings;
  remembering every folder visited, as Finder does, since a quick look in Icons would change a folder for good;
  hidden files per folder.
- **A folder's view is saved only when asked**.
  In a folder with a view, a change of view, sort, Folders First, column or size changes only what is on screen;
  Update Folder View (Save in Folder View Options) saves it, Revert to Saved View drops it, and leaving the folder drops it without a question.
  Only Remember, Save and Layout ▸ Reset Folder View save.
  A setting changed back by hand is no change.
  So a quick look is never a lasting change.
  Not built: a question on leaving, as it would add a step to the commonest thing done.
  - A pane or tab opened from another (Duplicate Pane, Duplicate Tab, Reopen Closed Tab) shows the folder's view as saved, not unsaved changes of the pane it came from.
- **Folder View Options chooses what a folder's view keeps, and saves what is changed**.
  One popover (⌘J, Finder's key for View Options; also from the menus and the status bar's symbol) with a Keep checkbox titled with each setting's name and a control for each, Apply to Subfolders, Reset, All Folder Views…, Revert and Save.
  What is changed in it shows at once;
  Save keeps it, Revert or leaving the folder drops it, and Reset waits for Save too.
  With every box unchecked and Apply to Subfolders off, Save removes the folder's view.
  - In a folder that uses a view from above, the popover says whose the settings are, with a Go to button to that folder;
    Save gives this folder a view of its own, and Apply to Subfolders starts off.
    Not built: saving to the folder above from below, and a Customize This Folder button, as two ways to save from a subfolder, where Go to already leads there.
  - **Two columns: the View, In Every View (Group By, Sort By, Folders First) and Apply to Subfolders on the left; Each View's Options on the right**, so every view's options are there to keep and easy to find, and the popover isn't the unmanageable height of one column.
    The View row has its checkbox over the view's pop-up and, where the view is the Viewer, Closes To over the view it closes to, beside it, in two short columns, as side by side with their names before them they took too much room.
    **Each View's Options shows one view at a time, chosen by its icon**: a bar of the six views' icons, the toolbar's (Icons, List, Compact List, Preview Grid, Preview Rows, Viewer), each with a check while its options are all kept, a dash while some are, and an orange dot while they are changed and not saved;
    under it, the chosen view's checkbox, which keeps all its options or none ("Follows the pane" beside it while none are), and a line for each of its options.
    The view on screen's options show until a view is chosen by its icon, which stays chosen while the popover is up.
    Only the chosen view's lines are made.
    **Each line of a view's options is a setting of its own, with a checkbox of its own**: a preview view's Size, Captions, Background and Sidecar Files, and the Viewer's Background, Sidecar Files, Read or Edit, Picture Tools, Pointer Tool and RAW Files, so a folder keeps Preview Grid's grey background without its size, or the Viewer's picture tools without its background, and a tool turned in the Viewer shows as a change to save only where the folder keeps the picture tools.
    The view's checkbox over them is on with every line kept, mixed with some, off with none, and clicked keeps every line, or none where all are;
    the checkbox over the six views does the same for every line of every view (keeping all is one click, as Remember View does).
    A view with one line (Icons, List, Compact List) has no checkbox on it: the view's keeps it.
    What stays together under one line: the captions, what they show and where (where means nothing without what);
    the List's columns, which show, their order and widths, all set on its header;
    the picture tools, every tool in one pull-down;
    how RAW files show, what shows and its two switches in one pull-down.
    The pointer tool, which the pane holds with the picture tools, is a line of its own and kept on its own, and a folder's view or tab view saved while it was kept with them keeps it with them still.
    The lines' checkboxes stand where the left column's do, so the two columns read alike;
    the lines' controls start 30 pt further right for them, room for a name such as Picture Tools with its dot, the controls narrower rather than the popover wider, and the right column is 20 pt wider.
    The panel is as tall whichever view shows (room for the Viewer's eight lines), so the popover is 800 pt wide (room for "Several Shown" changed, whole) and about 430 pt tall, whatever is chosen.
    No taller than the room over the status bar up to the top of the screen: past it, the settings scroll and the buttons stay at its foot.
    Every value a folder's view keeps has a control.
    A changed row has an orange dot whose tooltip says what is saved.
    No control has the keyboard as it opens.
    Folders First is a pop-up.
    **A change is unsaved setting by setting, as it shows**: each line of each view's options is a setting apiece, so a change of Preview Grid's background marks that line alone, its dot by the line's checkbox and on Preview Grid's icon (a view with one line has the dot by the view's checkbox);
    the View and Closes To are one;
    a setting changed back by hand is no change, and the List's columns are compared as they show (which are shown, their order and widths; a hidden column's place shows nowhere, as one shown again takes its standard place).
    A setting not kept follows the pane: a change of it is the pane's and marks nothing;
    checked again, it is kept with the value on screen, unsaved ("Saved: not kept").
    **The Viewer's options, in every view, keep its background and sidecar choice, Read or Edit and picture tools**, with Background, Sidecar Files, Read or Edit, Picture Tools, Pointer Tool and RAW Files lines under it, each kept on its own, so a folder kept in the List can keep a black Viewer, or notes that open to be edited, without the Viewer being its view, and the Viewer shows them however it came ("The Viewer has its own captions, background behind pictures and sidecar choice");
    its Captions line leads them, and its Filmstrip line follows it ("The filmstrip", "It has a size and captions of its own"), so the Viewer's are eight lines.
    The picture tools are one pull-down, ticked as the Picture menu ticks them, its title naming those shown;
    Tab View Options has the same pull-down.
    The pointer tool is a pop-up of its own on a line of its own, Pointer Tool, under it, rather than sharing Picture Tools' line, though the popover, which keeps one height, grows by it, about 28 pt, for every view;
    it is kept on its own as every line is, though the pane holds it with the picture tools;
    Tab View Options has the same line under its Viewer row.
    How RAW files show is a line of its own, RAW Files, one pull-down too, with its own checkbox;
    Tab View Options has the same line.
    A Read or Edit, a tool, a pointer tool or a RAW choice made in the Viewer in a folder whose view keeps that line is that view's, unsaved until Save, as its look is, and the pane's where the view doesn't keep it;
    one chosen there shows on the text or picture shown, but a text with edits not saved stays as it is.
    Follow isn't a folder's: it says how two panes go together, and a tab view keeps it.
    **The View is the folder's own where it keeps one, under the pane's Viewer view too**: the view Save keeps and Esc goes back to, so in a folder kept in Preview Grid the View is Preview Grid while the Viewer shows;
    where the folder keeps no view, it is what shows, the Viewer.
    A view chosen there shows, the pane's Viewer view giving way to it, the folder's own one too.
- **A setting a folder starts to keep is given back to the pane**.
  What is changed in a folder before it is customized is the pane's, and would be carried to every folder after it;
  so once the folder keeps a setting, the pane goes back to the value it carried in.
  Of the app's columns and sizes, the pane puts back only what it changed itself in that folder, and only where it is still as the pane left it;
  a view's size and each line of its options goes back only for the line the folder comes to keep.
- **A folder's view can cover the folders inside it, and the nearest view wins whole**.
  With Apply to Subfolders, every folder below without a view of its own uses it.
  A folder uses one view only, its own or the nearest covering one above, never settings from several, so what is on screen can always be explained.
  A view that keeps nothing and covers the folders inside is how a branch stops using a view from above;
  anywhere else that switch is dimmed.
  Save in a folder that uses a view from above gives that folder its own view;
  the folder above is changed in it, by Go to.
  Not built: settings looked up one at a time across levels, as a folder could take its view from one folder and its order from another;
  Update asking which folder to save to, and the folder above's options listing the folders inside (Folder Views lists those instead).
- **A folder's view shows as a symbol at the right end of the status bar**, in every folder, left of the size slider: accent when the folder has its own view, the label's color when it comes from a folder above, grey when it has none, with an orange dot while something is unsaved;
  13.5 pt in an 18 pt place.
  A click opens Folder View Options.
  It is there in every folder, as it is a way to the options, and keeps its place whether or not the view has a slider, so an open popover doesn't move.
  Search results, and a pane that let go of its folder, have none, and Folder View Options closes with it.
  Not built: a pill with words, as it took 130 to 190 pt from the path.
- **The Folder View commands are a submenu of the list's right-click menu and of the toolbar's View Mode Menu, and the first group of Layout**, with tab views and window views.
  An item's right-click menu has none, as "this folder" would be ambiguous there.
  The names are whole ("Update Folder View") as the palette, Help and Settings show them alone.
  The toolbar button is in Customize Toolbar only.
  - Manage Folder Views… opens the Views window on its Folder Views pane, listing every customized folder as a tree, one row a folder: its icon and path, with a Subfolders tag when its view covers the folders inside and Not Found (or Disk Not Connected) when the folder isn't there.
    What the view keeps is in Folder View Options, not on the row, as views keep too many lines to show there without running over the paths;
    Subfolders stays, as it matters.
    Remove forgets the selected folders' customizations, Remove with Subfolders those inside them too;
    neither asks, as each says what it does.
    Remove All… asks.
- **Folders' views are kept in `folder-views.json`, and a folder's view is found by its full path only**.
  In Application Support, with nothing written into the folders, so views work on disks and shares that can't be written;
  finding one is a look in memory, with no call to the disk, so opening a folder reads nothing from the disk on the main thread to find its view.
  Files that name a `volume` and `fileID` load, and those are dropped at the next write.
  - With it: a folder renamed or moved outside Browsey loses its view and stays in Folder Views as Not Found;
    a folder at the same path on another disk of the same name uses the same view.
    Views are never removed on their own.
  - A rename or move made in Browsey, and its Undo, take the folder's view and every view below it along, the new place resolved to its real path once.
    One operation's views are all taken before any is put back, so a batch rename that swaps names leaves each folder its own.
  - A folder reached through a link shows the view saved for its real path, which its listing gives;
    it is read once more only where that view's order differs.
  - A view's parts are read one by one, a missing one taking its default, so a column added to the app costs no folder its columns.
    A file that can't be read is renamed to `folder-views.json.unreadable` just before it would be written over, so nothing in it is lost.
  - Not built: `app-state.json`, as it is written with every tab and window change;
    SQLite, more than a few hundred entries need;
    an extended attribute on each folder, as it writes into the folders and fails on many disks.

## Previews

- **Preview Grid and Preview Rows are two views**, as each keeps its own size, captions and sidecar files.
  View ▸ as Preview Grid (⌘4) and as Preview Rows (⌘5), the toolbar's view switch (`photo.on.rectangle`, `rectangle.grid.1x2`), Starts In and a folder's View list have them among the six views, the Viewer's included.
  Each keeps its own size, its captions (what, then where) and how it shows sidecar files, the pane's and the app's as set last, by a tab view and by a folder's view (Preview Grid's and Preview Rows' options in each, each with its Size, Captions, Background and Sidecar Files lines, a folder's view keeping each apart).
  Both start with the name below each picture and with sidecar files folded into their pictures.
  There is no command to go from one to the other: ⌘4 and ⌘5 do it.
  Opening Files' second column is "Preview Grid and Rows", the two opening pictures alike.
  In the code they are one view where the two are the same (`PreviewsViewController`, `PreviewsLayout` naming which).
  What below says of "the Previews view" is said of both, each with its own options.
- **Previews is the fourth view, a browser of pictures that scrolls as the other views do**.
  A preview view shows a pane's files as large previews.
  Everything else is the Icons view's: selection, keys, drags, rename, every command;
  it scrolls, selects and keeps its place as the other views do.
  The plan is [plans/previews-and-viewer.md](../plans/previews-and-viewer.md).
  - **Any size from 64 to 512 pt** by the status bar's slider, Make Bigger and Make Smaller (⌘+, ⌘-) and a pinch on the trackpad;
    Default Size gives 160 in Grid and 192 in Rows.
    The size is a row's height in Rows and a place's side in Grid.
    **Grid starts at 160, Rows at 192**.
    A pane, app or file with a size of its own keeps it;
    only what has none starts at the default.
    **Grid and Rows each have their own size**: the same number showed pictures at very different sizes in the two, and they step differently (Rows by the pictures a row holds, Grid by 8 points).
    The slider, Make Bigger, Make Smaller, Default Size (each layout's own), a pinch and the size the status bar shows act on the size of the layout shown;
    switching layout brings back that layout's last size, and nothing is converted between them.
    Each layout's size is kept wherever the size was: the pane's own (`PaneViewSizes.previewSizes`, a `PreviewSizes` of `grid` and `rows`), with its saved tab and at quit;
    the app's as set last in any pane, each layout on its own (`previewPointSizes`), which a pane with none to copy starts from;
    a pane opened from another (Duplicate Tab, a second pane) takes that pane's;
    a tab view and a folder's view keep each preview view's apart;
    and search results have both of their own (`searchPreviewSizes`).
    As every size is, the pane's are its own from its first folder on: a layout the pane never set keeps the app's as they were then, not as another pane sets them after.
    **A preview view's size in Folder View Options and Tab View Options is chosen from a list or typed**, for more choice than the list's steps, in a combo box as the Fonts panel's size is: the list has every fourth step of the slider (64, 96 … 512), and the size on screen where it is between two;
    a number typed, with or without "pt", is held to 64–512 in steps of 8, as the slider's are.
    In the popover a size typed is taken by Return, Tab or a click elsewhere (Return then doesn't press Save, and the popover's buttons take a size still being typed first), and Escape drops it with the popover;
    in the sheet it is kept as it is typed, as Return saves the sheet at once, and held once the field is left.
    The Icons view's size and the Compact List's width stay pop-ups: their lists have every step already.
    Folder View Options has each preview view's options apart, with its size.
    A file saved with one size starts both layouts at it, so nothing jumps;
    a layout's size that a file doesn't have, or has as something other than a number, is the other layout's, then the default.
    Grid goes in steps of 8 points.
    **In Rows, Make Bigger and Make Smaller go by the pictures a full row holds, as Photos steps its grid**, so ⌘+ reaches the largest size and the same view steps the same after a scroll.
    Each step is the row height at which pictures of the folder's shape on average fill the pane's width with one picture fewer or more a row, from the most at the smallest size down to the fewest the sizes allow (one, or two in a wide pane);
    worked out from the whole folder's shapes and the pane's width, so the steps are the same wherever the pane is scrolled.
    The largest size is a step too where mixed shapes still hold fewer a row there;
    pictures that all fit in one row go 8 points a step.
    The slider and a pinch set any size, as in Grid.
    A row filled to the pane's width changes only when a picture more or fewer fits, which is why the steps go by pictures and not by points.
  - **Two layouts: Grid at first, and Rows**.
    Rows lays every picture at the row's height and its width by its own shape, and fills each row to the pane's width by growing its height a little, or shrinking it where that is the nearer to the size chosen (taking the next picture in), as Photos and Lightroom lay out;
    the last row of each group keeps the size chosen.
    A file without a picture (a document Quick Look draws, a folder) takes its preview's shape, or a square;
    **a movie's shape is read from its header, as a picture's is**, its first video track's as it is shown (a phone's portrait clip upright), with AVFoundation, which reads the movie's header (its `moov` box, wherever it is in the file) and none of its frames, following no reference of a reference movie to another file or the network;
    a movie AVFoundation can't read (an MKV, a WebM, an AVI, a damaged file) is laid out 16:9, most movies' shape, and takes its preview's shape as a document does, while a TypeScript file (`.ts`, which macOS takes for a movie too) is a square (`FileCategory`).
    **A shape past eight times as wide as high, or three times as high as wide, is laid out at that and fills its place, its middle shown**, so a panorama doesn't make a row a few points high nor a strip a place a few points wide (the owner, 2026-12-13).
    **A picture is drawn at most twice its pixels, a point a pixel, or at an icon's size where that is larger** (two thirds of the row's height, 128 points at 192), in Rows and Grid alike, so a small picture isn't blown up across a row (the owner, 2026-12-13): in Rows it fills its place, cropped where its shape is another, where that enlarges it no more; otherwise it is drawn whole inside its place, as large as that allows, standing on its foot in the middle across, and laid out about as wide as it is drawn, or as an icon.
    So a 16×16 favicon is drawn 128 by 128, as the document icon beside it, an 88×31 button 176 by 62, a 468×60 banner 936 by 120 beside the other pictures of its row, and a 12000×400 panorama fills its 8:1 place at every size.
    **A row whose pictures are all drawn so, smaller than their places, is as high as its tallest picture, never under half the size chosen** (the owner, 2026-12-13), with room for the caption below them where captions are over the pictures, so a row of buttons or favicons has no empty band over it; its places keep their widths, and the icon's size goes by the size chosen, not the shorter row.
    A picture's size in pixels is read from its header with its shape; a drawing that scales (an SVG, an EPS), a PDF and a movie have none, and are drawn as their shapes say.
    A picture filling a place of another shape shows only its middle, so its preview is asked for as much larger as its middle needs to cover the place, up to 2048 pixels, the largest the disk keeps (`PreviewDiskCache.buckets`): the time to make it is the time to decode the picture either way (a 20000×2000 JPEG 15 ms at 2048 against 14 at 768), and it is no larger in memory than an ordinary photo's preview.
    Grid has square places of the size, the columns sharing the pane's width, each picture whole and in the middle of its square.
    The pictures' and movies' shapes are read from their files' headers (ImageIO's properties, never the pixels; AVFoundation's, never the frames) ahead of their previews, the files in view first and then the rest of the folder, in Grid too, off the main thread ("What the folder on screen needs is read for it, ahead of the scroll" in [app.md](app.md)), so a row is laid out once:
    those known already are in place before the first row is laid out, the files in view are told of as soon as they are read, and as the pane scrolls the files coming into view, and the next screen the way it goes, are read before the rest.
    A movie's header is read for 10 seconds at most: one given up (a share that stopped answering), or no longer wanted as the pane went to another folder, has no shape for now, isn't kept as having none, and is read again by the next reading of the folder; a movie's sidecars (its subtitles, a camera's low-resolution copy) aren't read with it, nor have it read again when they change.
    A document's shape, or that of a movie whose header can't be read, comes with its preview once that is checked against the file, and follows a new preview of another shape, as a file edited has, or goes back to 16:9 or a square when the file turns out to have no preview (not when one is only slow to come);
    the old picture shown while a file changed is checked says nothing of its shape.
    **The shapes learned from previews are kept for the reading of the folder**, whatever a filter shows: a movie a filter hid and brought back is laid out at its shape at once.
    Another reading of the folder (another order, a folder that may have changed unseen) lays a movie out by the preview kept of it in memory, unless the file was said to have changed;
    a file changed, put in or taken out gives up what was learned of it, a movie put in being laid out 16:9 until its own preview comes.
    Shapes that come are laid out at once for the items within a screen of the view, from the row they change until the rows fall in step with those before;
    those further away wait until the scroll rests, at most once a second, so a folder being read doesn't lay itself out ten times a second for items no one sees (while rows wait to show too).
    Files put in or taken out go in place, as in the Icons view, the shapes known kept;
    a file changed in place (a picture cropped or turned and saved, one still being copied in when it was first read) has its header read again.
    A file in iCloud only is not read, and is looked at again by the next reading of the folder, so its shape comes once it is on the Mac.
    **Rows fill in from the top, and a row shown never moves**:
    a row shows once the shapes of its pictures are known, and that of the picture after it, which it looked at to choose between growing and shrinking;
    every row after the first that isn't waits with it, and the rows before it never move whatever shapes come (`PreviewPlaces.settledEnd`).
    Their previews are asked for while they wait, so a row shows whole;
    the files in view are read first and told a frame's worth at a time.
    **A file whose read takes more than half a second, while its row waits on screen, is late**: its row shows with it as a square, and the rows after go on as theirs come.
    The files behind it in the list aren't late, as another reader goes on to them ([the previews' pipeline](../records/previews-pipeline.md)).
    Its shape, once it comes, is drawn whole inside its place, narrower or wider, standing on its foot, within the size its pixels allow: no place moves, so the row keeps its edge at the pane's right (the owner, 2026-12-13, where a narrower one took its own width and the row ended short).
    So is a shape that comes for a picture shown, or for the picture a row shown looked at, while that row is on screen or above it (a document's or a movie's, from its preview);
    below the screen, where nothing seen moves, it is laid out with the rows after it, as a new layout would.
    A file put in, or changed in place (turned, cropped), is laid out by its shape with the rows after it, which its coming moved already.
    The next listing lays a late picture out by its shape;
    so does any new layout of the pane (another width, size or order).
    On a disk where every read is slow, the rows come in as their files are read;
    where every reader is held (a share that stopped answering), the first row waiting on screen shows at once with the files not read yet as squares.
    **A pane gone past the rows waiting** (a jump deep into a folder never seen, Back to a place far down it) shows them laid out with the shapes known, and moves them as the rest come: waiting would leave its screen empty until every shape above it is read.
    Grid waits for nothing, as no shape moves its squares.
    **Two readers read a folder's files, a camera's RAWs as any other file**: two read a folder of RAWs about 1.7 times as fast as one.
    The app crashed once in macOS's RAW decoder with three reads at once, but many reads at once didn't crash it again in any test ([the investigation](../records/raw-reads-at-once/README.md)), and the pictures of the Previews view go through the same decoder four at a time.
    How the readers share the list is in [the previews' pipeline](../records/previews-pipeline.md).
    **The facts read are kept on disk between launches**: the shape, the exposure, the pages and the date taken of each file, beside the previews' cache, checked against each file's modification time and size, so a folder seen before is laid out once, at once, after a relaunch too.
    Files and folders are told apart byte by byte: two names that differ only in how an accent is written (a share or a disk that keeps both) each have their own facts. A file's facts are let go, at its folder's next write, only once nothing in the folder may be it, its name written either way.
    Nothing is kept for a folder on an encrypted volume other than the cache's own, as for the previews, asked each time.
    Nor for a link, or a picture whose sidecar is one, as the listing gives it or as found when it is read (a file replaced by a link since), nor looked up for one: what it leads to may be on an encrypted disk, which the look at the link's own folder wouldn't see.
    A disk of this Mac's that doesn't say whether it is encrypted is taken for one, here and for the previews; a share isn't.
    How they are kept is in [the previews' pipeline](../records/previews-pipeline.md).
  - **Captions: what they show, None, Name or Details, and where, Below or On Top**, named so as captions are of every item, not only pictures.
    Name below at first.
    Details is the name and a second line: the exposure for a picture with EXIF ("1/250 s · f/8 · ISO 100", written as the Info panel and the viewer write it), otherwise the file's size and, for a PDF, its pages.
    **Below is on one line for each row, as Finder sets icons on a line**: a picture that doesn't fill its room (in Grid, one not square; in Rows, one drawn at the most its pixels allow, or one that came late) and an icon (a folder, a file with no picture, two thirds of the room) stand on the room's foot in its middle across, and every caption of a row is under the rooms, on one line.
    On Top is white on a fade from clear to dark at the picture's foot, for pictures and movies' frames only: a folder, a document's page, an icon, and a picture drawn smaller than its place (its pixels too few) or too thin to carry it (a panorama in Grid, a strip, under 24 points or under its caption's height) keep their caption below them, inside their place, with no fade, as the dark fade spoiled their light shapes and would cover a small picture.
    The name loses its middle where it doesn't fit, balanced around "…" as Finder does, with what a search matched marked.
  - The status bar has the view's options left of the slider, small as the slider is;
    View ▸ Captions has the same, under the preview views, dimmed in the other views, and the captions' place is dimmed while they show nothing.
    **The options are one small pull-down**, with the captions' symbol: its menu has the view's Captions (what, then where) and Sidecar Files, under headings and checked (Sidecar Files in every folder, as the toolbar's view menu has it, so the menu is the same in every folder), the same groups as the toolbar's view menu lists (`PreviewOptionGroup`).
    What each chose shows already, in the pictures and in the status text's "with sidecars" while they fold, so one button does, and leaves the path its room.
  - **The toolbar's view menu has the view's own options under the five views**, checked, dimmed and named as the View menu has them: in a preview view, Captions (what, then where) and Sidecar Files under headings, then the size;
    in Icons and the Compact List, the size (Make Bigger, Make Smaller, Default Size);
    the List has none.
    Hidden Files and Folder View ▸ end it in every view.
  - **A click in Previews takes only what is drawn**, so a click on empty space doesn't select the nearest item: the picture or the icon as drawn, a few points around it, and the caption's text as wide as it shows;
    **a picture drawn thin takes a click on itself thickened to a third of its row's height or square's side, never under 32 points** (the owner, 2026-12-13): a wide one upward from its foot, a tall one to each side of its middle, so a panorama in Grid (160 by 5 points, taken on 160 by 53) or a 1-pixel strip isn't taken only on a sliver; a picture drawn at least that thick takes it on itself, so the room above an ordinary wide photo in its Grid square stays empty space;
    the room above a wide picture in its square, beside a short name, around an icon, is empty space, where a click clears the selection and a drag starts a box, which touches an item on screen only where a click would take it.
  - **The list keeps the keyboard through the status bar and the view's options**, so using the status bar, ⌘+ or ⌘− never leaves the list without it: the bar's controls never take the keyboard, using one gives it to that pane's list as a click on the bar does, and the commands that change how a pane shows its folder (the view, its size, layout, captions, sidecars, Hidden Files, Folders First, the background, Sort By and Group By) give it back to the list if the change left it with nothing or in the status bar, at once and again once the change has settled.
  - **In a narrow pane the status bar gives way in an order**: first the view's options, then the slider (with the size it shows), then the status text's details, the room left on the disk first, then the size and its Calculate size, refresh button or Stop (its first part stays: "3 of 120 selected"), then the status text;
    the path keeps 160 points or three tenths of the room, whichever is more, shortening its middle folders as it does;
    the folder view's symbol at the right end stays.
    Each comes back in the reverse order as the pane widens, and nothing is drawn over the path.
    Everything that gives way is in the toolbar's view menu and the View menu.
  - **The layout, the captions and their place are kept with the size**, as any other view options are: the pane's own, the app's as set last, kept with its tab, by a tab view and by a folder's view that keep that preview view's options (Folder View Options' and Tab View Options' Each View's Options), and at quit.
    How sidecar files show is kept with them, as one of the Previews view's options (below).
    Search results have their own, as their size.
  - **On the pictures: the tags at the top right as dots** on a dark backdrop, and the clipboard's badge beside them, on the corners of what is drawn, the picture or the icon (an icon is two thirds of its place: the corners of the place left them far from it);
    **the format at the top left only where Settings → Previews ▸ Show the format on pictures turns it on, off at first**, as the pictures are busy enough and a caption's name already ends in the extension, one value for the whole app, not a pane's, its group below the Viewer's zoom switch and above the icon previews' kinds, and then only where the folder has pictures of more than one format (to tell a RAW from a JPEG of the same shot; a document's page says what it is; RAW for a camera's RAW, JPG for a JPEG, the extension in capitals for the rest).
    The switch is the app's, in a section "Preview Grid and Preview Rows" above the icon previews' switches, not each view's as the captions are: whether one wants the format drawn is a taste, not something of a folder.
  - **The selection never tints the picture**, as a tint shows the picture in the wrong colors.
    **In Preview Grid and Preview Rows alike it is a ring of 3 points in the accent on the edge of what is drawn, a thin gap of the background inside it**, as Photos marks a picture, each picture having its own shape there;
    grey where the pane hasn't the keyboard or the window is behind.
    The ring stays within the place, so it never reaches over the next.
    Around a picture drawn smaller than its place and under 24 points on a side, the ring is just outside it rather than over it, reaching at most a few points into the gap around its place, never over the next, and its tags, badges and stars go on the corners of its icon's square (where its icon would be), so they don't cover it.
    The ring over the picture reads on any picture and background, where a thin light border around the place hardly shows.
    **A caption below is on the Icons view's pill**, in its text color, in both;
    a caption on top keeps its fade.
  - **Groups** have their titles over their rows, held at the top as the group scrolls, as in the Icons view;
    each group starts a row of its own.
    The titles, and the captions under the pictures, are light over grey or black ("Background behind pictures").
  - **Each place shows its picture's average color at once, and the picture fades in over it in a tenth of a second when it comes late**;
    one that comes sooner shows at once, as those read ahead of the scroll do, so a scroll down doesn't show every row fading in from its color;
    no fade with Reduce Motion.
    Another picture of the file a place shows (the folder read again, a sharper size, another screen) takes its place without a fade, and lets a fade under way end.
    The color is kept after the preview itself is let go: a place scrolled back to, or a folder gone back into, shows its color while the picture comes again.
    The first time, before a color is known, a place shows a faint grey;
    a page or a cut-out, which has transparency, has no color behind it, and a file that isn't a picture shows its icon if its preview hasn't come in a fifth of a second.
    The timings and how the colors are kept are in [the previews' pipeline](../records/previews-pipeline.md).
  - Previews are asked for at a size sharp on the screen, and again once a new size has rested.
    **An item the view no longer shows takes back the preview it asked for** (Icons, Preview Grid and Preview Rows alike): an item a filter took out, scrolled away from or dropped by another size, and every item of a view switched or a pane closed.
    AppKit keeps such items ready for other places, and their previews, still asked for, were made before those on screen: a filter typed a key at a time made the previews of every list it went through.
    A preview being made when it is taken back is stopped; one made already stays in memory, so the item shown again has it at once.
    A file that changes while its preview is being made shows what was read, and is checked again at once for the item that asked.
    **A preview kept is checked against its file once for each reading of the folder** (its date and size, which a file changed differs by), not at each key typed in the filter: a filter typed, changed or cleared, its mode and the bar's filters narrow the same reading.
    Every other redraw of the list is a new reading (another order, the folder read again in full, Refresh), and so is a folder that may have changed while its tab was away (a file come down from iCloud, which keeps its date and size): an item drawn after it checks its preview, however the list was drawn since.
    The pages ahead of the scroll load before they show, the way the pane last scrolled, and fewer the other way, so the rows a scroll brings in have their pictures;
    more with More ("Use more memory, disk and processor for speed", below), and fewer at the smallest sizes, where the pictures coming in would hold the scroll's frames up.
    Sizes, counts and the measurements behind them are in [the previews' pipeline](../records/previews-pipeline.md).
  - **Every picture ImageIO reads is read by ImageIO, with a cache of the app's own on disk; everything else is Quick Look's**, from the numbers and the recommendation in [the record](../records/previews-quick-look-and-imageio.md).
    A picture is a file of a kind of image ImageIO lists (JPEG, HEIC, PNG, TIFF, WebP, GIF, whose first frame shows, a camera's RAW, a DNG…), but not an icon file (`.icns`, `.ico`, `.cur`), which Quick Look draws as the icon it is;
    documents, PDFs, vector drawings, movies and folders are Quick Look's, and so is a file in iCloud only, which Quick Look has the system's preview of and ImageIO would download, and a picture ImageIO can't read.
    The picture the file holds of itself is taken when it is large enough (a RAW's own JPEG, as its camera shows it; a HEIC's thumbnail at the smallest sizes), and the image itself is decoded otherwise (a RAW from its sensor's data).
    A file that doesn't answer (on a share gone away) doesn't hold every first visit's pictures up.
    Each picture is made in the colour space of the screen its window is on, so two windows on screens of other spaces each get pictures made for theirs, and a window moved to a screen of another space gets its pictures again.
    The viewer's pictures aren't kept on disk.
    How pictures are read, made and their colours handled is in [the previews' pipeline](../records/previews-pipeline.md).
  - **The disk cache** (`PreviewDiskCache`): previews are kept on disk in the user's Caches (`~/Library/Caches/app.browsey.mac/Previews-2/`, the facts in `PreviewFacts-5/` beside it), so a folder seen before shows at once, after a relaunch too.
    Each cache's folder is named with the format of what is in it (`CacheFormats`): a build that writes another format starts a folder of its own, and 20 s after launch the folders of older formats are removed, the one named `Previews` alone of the builds before included, each by its own entries only, files in its 256 folders of entries named as it names them, never through a link (the folder too where nothing else is left in it) once no build has written it for a day (an older build may be running beside this one); never a newer format's, and never in a test or while a scenario drives the app (a timed run uses this Mac's own caches); a folder whose last write can't be told is left.
    The facts are trimmed back to 80% of 100 MB of disk or of 20,000 folders once past either, the least recently used going first, at launch and after every 200 folders or 20 MB written.
    The caches' trims take only their own entries too.
    Nothing is written beside the pictures, so it serves disks and shares that can't be written;
    the system may empty it when space is short.
    A rename or a move on the same volume keeps a picture's entry;
    a copy is another file.
    A file changed is made again, so an old picture never shows;
    a file changed while its folder is on screen shows its new picture.
    A file in iCloud only is never read nor written, so nothing is downloaded.
    **A picture of an encrypted volume other than the cache's own** (an encrypted external disk, an encrypted disk image) **is neither written nor read**: the cache is on the startup disk, and only the trim would remove such a picture, so it would stay readable there after the encrypted disk was ejected.
    Unencrypted volumes and network shares keep the cache, and so does the startup disk itself, encrypted by FileVault or not;
    an encrypted volume's pictures are made again on every visit.
    Its size is bounded, larger with More, the least recently used first out.
    There is no command to empty it: the system's own cleaning and the limit keep it, and an entry never shows for a file it wasn't made from.
    How it is kept, its limits and the measurements behind it are in [the previews' pipeline](../records/previews-pipeline.md).
  - Their cache in memory is apart from the Icons view's, a share of the Mac's memory, larger with More, the oldest let go when macOS says memory is short;
    leaving a preview view lets nothing go.
    With More, the previews of the last three folders a pane left are kept apart, so the next folder's don't push them out and Back shows them at once.
    Those let go come back from the disk cache, or from Quick Look's cache for what isn't a picture.
    Its budget is in [the previews' pipeline](../records/previews-pipeline.md).
  - Not built: a triage mode with single-letter keys, as tag keys with ⌃ do it in every view;
    one picture at a time in the view, as the viewer shows one picture.
- **Background behind pictures: Window, Neutral Gray or Black**.
  **Each preview view has its own, kept by the pane**, so Grid and Rows can have different backgrounds: kept with the view's captions (`PreviewLook.background`), so with the tab and at quit, by tab views, by folder views and for search results, as the captions are;
  View ▸ Background Behind Pictures, the status bar's options and the toolbar's view menu set the one of the preview view on screen, and Folder View Options and Tab View Options have a Background line in each preview view's group.
  **The Viewer view has its own** ("The Viewer has its own captions, background behind pictures and sidecar choice" below), set there by the same commands;
  the viewer's ⋯ menu has none.
  In the List, the Icons view and the Compact List the commands are dimmed, as Captions are.
  **The Viewer shows its own however it came**, and the commands change the Viewer's there.
  A Viewer view following the other pane keeps the background of the pane it is in, not the one it follows.
  An earlier file's one background for the app becomes both views', and a pane saved without one takes the app's.
  Window is the pane's own background, at first;
  Neutral Gray is 18% gray, a photographer's gray card, 118 of 255 in sRGB, the same in light and dark, so a picture is judged against the same gray;
  Black is black.
  Over gray and black the captions and the group titles are light, and so is what the pane says in place of items (an empty folder, Loading, no matches), which in the theme's colors would all but vanish there.
  Over gray nothing written is dimmed: 18% gray is midway between black and white, so white on it is about 4.6 to 1 and no color does better, and anything dimmed falls well below what reads easily;
  what matters less is told by its size and weight.
  Over black the details stay dimmed, as the dark look has them, at 6 to 1 or more.
- **Sidecar files show as files, or fold into their pictures**, Fold into Pictures at first.
  A sidecar is a file a photo editor keeps beside a picture: a name that is a picture's (or a movie's) with `.xmp`, `.acr` (Lightroom Classic's heavy edits beside the XMP since 15.0), `.aae`, `.thm`, `.lrv`, `.dop`, `.pp3`, `.on1`, `.cos`, or `.srt` beside a movie, in the same folder;
  both `IMG_0138.xmp` and darktable's `IMG_0138.ARW.xmp`.
  `IMG_0138.ARW.xmp` belongs to `IMG_0138.ARW` alone, `IMG_0138.xmp` to every picture named `IMG_0138` (a RAW and its JPEG);
  a file of those extensions with no picture of its name is an item as any other, so nothing goes unseen.
  Names are compared as the folder's disk compares them: any case on a disk that ignores it, an accent encoded either way.
  Which items are sidecars of which pictures is worked out from the listing's names alone, in one pass, off the main thread as the folder is read (`SidecarIndex`, `ListingSidecars`);
  a folder with no file of those extensions costs a look at each extension, and choosing the other way of showing them reads nothing again.
  - **Only the Previews view folds them**, **and the Viewer view's strip, by a choice of its own**, however the Viewer came: Preview Grid, Preview Rows and the Viewer view fold, each with its own choice ("The Viewer has its own captions, background behind pictures and sidecar choice").
    Other views are about files, and hiding XMPs there would be surprising.
    In the Icons view, the List and the Compact List every sidecar shows as a file, whatever the pane's choice, which is kept: back in a preview view or the Viewer view they fold again.
    Switching views takes the items shown again from the listing as it was read, with or without its sidecars, and reads nothing again;
    a sidecar selected in another view with one of its pictures leaves the selection as a view that folds folds it away.
  - **A sidecar selected alone stays shown in a view that folds**, and stays selected: Space on an XMP selected in the List opens that XMP in the Viewer, rather than the item beside it, and Preview Grid and Preview Rows show it too, the other sidecars folded (`sidecarsKeptShown`).
    It stays shown with the selection moved off it and through the folder read again (a save of it in the Viewer, a rating written to it, another app writing it), so nothing shifts under the person.
    It folds once the pane leaves the view (into one that shows sidecars as files, or into one that folds with it no longer selected), goes to another folder, or shows or closes search results (closed, the folder's own selection comes back, the results' let go of first).
    **Every way of folding keeps it alike**: a view switched to, Fold into Pictures chosen in View ▸ Sidecar Files or the status bar, and a fold that comes with a folder's or a tab view's options or Folder View Options, so folding never makes the selection give way to the item beside it (`keepSidecarsShown`, one rule for all of them).
    Show as Files shows every sidecar, and Fold into Pictures chosen again keeps only those selected alone then.
    A sidecar selected with any of its pictures folds into them as the view comes, as it belongs to that picture.
  - **View ▸ Sidecar Files ▸ Show as Files, or Fold into Pictures, at first**, beside Hidden Files, checked;
    no keys;
    dimmed outside the preview views and the Viewer view.
    The choice is each preview view's own, the pane's and the app's as set last, kept as the view's captions are, as one of its options: with its tab, in a pane opened from it, at quit (`PaneViewSizes.previewSidecars`), by a tab view and by a folder's view that keep that view's options (`PreviewViewKeeps.sidecars`; a change while the folder's view keeps them is the view's, unsaved until Save, as a layout chosen is).
    Folder View Options and Tab View Options each have a Sidecar Files line in each preview view's options.
  - **The status bar's options have the same**, dimmed where the toolbar's view menu dims it, over search results, and nowhere else, whether or not the folder has sidecars, so it agrees with the toolbar.
  - **Folded, the sidecars leave the Previews view**, or the Viewer view's steps and filmstrip where its own choice folds them, and the filter bar's counts, which follow what is shown.
    A picture that has some shows the first one's extension in capitals, "XMP", **on its caption's name line** (look B and F of the badges mock), where above a caption on the picture it would be a second band of marks over the name: after the name under the picture, the two in the middle of the caption together, in a box of the caption's colors (the details' color on the text's faint, white on the pill of a selected name);
    at the right end of the name's line on a caption on the picture's foot, white on a faint white box;
    and with no caption at the bottom right of what is drawn, white on the format's dark box.
    The name is cut in its middle to leave the badge its room;
    the badge gives way only before the name would be under 40 points.
    The rename field covers the line and the badge with it.
    The status bar's count says how many: "7 items · 6 with sidecars".
  - **Search results fold their sidecars with a choice of their own**: Show as Files or Fold into Pictures, one for each preview view, kept with the results' sizes and captions in the pane's settings and by a tab view;
    the app's as set last starts results that have none;
    Fold into Pictures at first.
    A folder's choice and the results' never change each other.
    View ▸ Sidecar Files, the status bar's options and the toolbar's view menu choose the results' over results;
    only the preview views and the Viewer view fold, as in a folder.
    - **The walk finds them, nothing more read**: it notes each name with a sidecar's extension in the folder it is listing and, at the end of the folder (`browsey_search_folder_done`), keeps those whose picture it matched (`SidecarIndex`), as results' sidecars beside the results;
      `kind:image` finds the XMPs of the pictures it finds.
      A link is noted as a file, picture or sidecar, as a folder's listing pairs it, though links are results only when asked for.
      Each result and each sidecar beside it has its time and size as the folder's listing gives them, dot-named or not, so what is read of it is kept as a folder's item's is;
      a link has neither, as in a listing, and what was read of it (its facts, what a shared sidecar says it is for) holds only until the folder is listed, or the search run, again.
      A sidecar the search matched folds into its picture where the picture is a result too, and is an item where it isn't (`ext:xmp`).
      The pane pairs them per folder (`ListingSidecars.ofResults`);
      Show Last Search Results folds as before, the sidecars kept with the results.
      A folder the walk didn't list to its end (the search stopped, or met its limit) keeps no sidecars: one it noted might be shared with a picture it hadn't reached, and taken for one picture's alone would be moved with it;
      its pictures show no mark and a write from the results leaves their sidecars where they are, the status saying the results stopped short.
      **One rule pairs them**, so no pairing acts on the wrong file: only a folder the walk on screen listed to its end, holding a result and a sidecar, pairs its sidecars (`SearchUpdate.foldersListedWhole`), and there everything the walk found counts for which pictures share a sidecar: the results the typed text narrowed away as well as those shown, and the companions;
      only the results shown are items.
      So a sidecar a RAW and its JPEG share stays shared when typing narrows the results to one of them, and a Move to Trash or Delete Immediately of it leaves the sidecar, a Move copies it.
      A new search, narrowed or not, keeps nothing of what the last walk found beside its results: the results it keeps pair nothing until its own walk lists their folders.
      A write from this tab that puts a name into such a folder (a picture renamed, a sidecar copied) may give a sidecar there a picture the results don't know of (`Trip.ARW` beside a `Trip.JPG` renamed from the results): the sidecars that name could belong to are unpaired at once, the folder is listed again off the main thread, and its sidecars pair again as the folder is now.
      A change made in another window or app is not seen until the search runs again, as the results don't watch their folders.
  - Writes carry the sidecars of a folded picture: "Sidecars go with their pictures while folded" in [file-operations.md](file-operations.md).
  - Not built: hiding sidecars with no mark, which gives no sign that a Move to Trash takes more than is seen;
    stacks that open to their files, a second selection model and keys for files never looked at.

- **A picture's XMP is read and shown, never written**: stars and rejections where pictures are drawn, labels and keywords in the Info panel, a sidecar's turn of a RAW applied;
  nothing sorts, groups or searches by them, and the filter bar's Rating menu is the one way to narrow by them.
  The plan is [plans/photo-culling.md](../plans/photo-culling.md).
  - Read from a picture's sidecars (as `SidecarIndex` pairs them, and by name beside the picture for the views that read no facts) and from its own XMP, by ImageIO, field by field from the packet that wins (`XMPSummary`);
    a rating of 0 unrates as a rating would, from a sidecar or from the picture's own XMP an app has written since (dated), but not the 0 a camera writes into its own pictures, which says only that nothing rated them yet.
    **A picture's own XMP with no date gives way to its XMP sidecar, for every field and every picture**, as what a camera wrote, stars included, is older than any app's word on it;
    both dated, the newer wins;
    the picture's own dated beside a sidecar with no date wins for a picture that isn't a RAW and gives way for a RAW.
    A sidecar that names another picture's extension is that picture's alone, for reading, and for folding and the writes that carry it once read after the folder shows.
    **The views that read no facts keep a picture's own XMP while its file is unchanged, and read a RAW's one RAW of a disk at a time** (`OwnXMPReads`), as the app crashed in macOS's RAW decoder with several such reads at once.
    The Icons view, the filmstrip and Info's picture find a RAW's own XMP from the picture alone, and Info and the viewer every picture's;
    for a RAW, ImageIO has macOS's RAW decoder set the picture up to answer, and the app crashed in it with three such reads at once, the Icons view asking for every RAW a sidecar turns three times for each picture drawn and again for each one checked, side by side.
    What a picture says is kept by its path while the file's device, inode, time and size stay the same, so a picture is read once and later asks cost a `stat`.
    The lock is the disk's, so a disk that stopped answering holds back only its own RAWs, which reading it would hold anyway, never a listing or another disk's;
    pictures other than RAWs don't go through the RAW decoder and aren't held back.
    On a slow disk that still answers (a share), a first visit to a folder of RAWs that sidecars turn reads them in a line, and later visits read nothing ([the previews' pipeline](../records/previews-pipeline.md)).
  - The rating and the turn travel with the facts (`PreviewFacts`), checked against the picture's and its sidecars' stamps, kept on disk with them;
    a sidecar in iCloud only isn't read, which would download it: the picture's own shape, exposure and date are its facts for now, laid out and shown at once, but kept neither as final nor on disk, and read again as a picture in iCloud only is, so the stars and a RAW's turn come once the sidecar is on the Mac (kept under a stamp a download doesn't change, they would never come);
    the Rating filter keeps such a rating as for now too, and asks for it again once a listing.
    Only a sidecar whose contents are read (XMP, `.pp3`) holds the facts back so: one only named (an editing app's file, a camera's thumbnail) says the same in iCloud as on the Mac;
    a picture's own XMP is read from the header already open, at no measurable cost.
    A RAW with sidecars waits for its facts before its preview is asked for, so it is never drawn on its side and then turned;
    previews are kept by the turn, so a sidecar rewritten with the same turn makes nothing again.
    A sidecar changed on disk reaches every view of its picture in the window: the viewers of both panes, whichever pane's list found it (one in the other pane follows this one's), with their filmstrips and the pictures they keep, made ahead or viewed before, and the Info panel's picture, drawn again by a new turn though the file itself didn't change;
    search results draw a picture again when its sidecars come or go.
  - The stars at the picture's bottom left in the format badge's dark box, "★4" under 100 points wide, a white ✕ on red for Rejected (look A of the ratings mock);
    where a picture is too small for every badge the stars stay and the format's and the sidecars' badges give way.
    **On a caption on the picture's foot, "★4" before the name on its line**, white with no box (the ✕ keeps its red box), the name after it (look F of the badges mock): always counted there, as the line is only as wide as the picture and five stars would leave a portrait's name a few letters.
    Under the picture and with no caption they stay at the bottom left, in full where there is room, where they read at a glance down a column (look B, chosen over C, which put them on the caption's line too: centred names put the stars at another place under each picture).
    The items shown together have the same.
  - The Info panel's Dimensions stay as the file stores them, as Finder's;
    the turn a sidecar gives a RAW is a row of Rating & Keywords.
  - Search results show the stars of a picture's own XMP;
    their sidecars come with search results' sidecars (above).
  - **What the stars and the sidecars cost is taken where a folder has sidecars**: the facts of a folder without XMP files read none ([the previews' pipeline](../records/previews-pipeline.md), `docs/records/photo-culling-speed.md`).
    The facts take each picture's sidecars from the folder's listing.
    So do the Viewer's (its picture's stars, label and turn, and a RAW's saved edits), the Info panel's and All Metadata's, for a picture of the folder the pane shows: what the folder's listing pairs with it, as it is kept (no copy is made), with nothing looked for beside it but one look at each sidecar found, which must still be a file there and not a link.
    Not where the listing can't say, where a picture's sidecars are looked for beside it by name: search results; a picture the folder doesn't list (another item's Get Info, a file the listing hasn't caught up with); a folder on a share, whose changes from another Mac its watch may not hear, or on FAT or exFAT, which keep two spellings of an accent as two names (only this Mac's own APFS and HFS+ disks); a listing of several folders (the unified Trash); and a picture whose name without its extension is a picture's (`IMG.ARW.JPG`, exported), whose `IMG.ARW.xmp` the listing leaves unpaired.
    **A sidecar hidden by its flag** (`chflags hidden`, Windows' hidden attribute), while hidden files aren't shown, is read with its picture as any other: the folder's read keeps such files aside, unlisted (`DirectorySnapshot.hiddenSidecars`), and pairs them with its pictures for what is read of them alone (`ListingSidecars.byName`), so their stars and turn show in the Previews views, the Viewer and Info, and their changes are found as any sidecar's.
    They aren't shown, folded (no mark, not counted in the status bar) or carried by a write on their picture, as no hidden file is; a listing of several folders keeps none, as it would pair one disk's with another's pictures.
    A folder read again that finds a picture's sidecars came, went or changed (by their times and sizes, whatever the change named) has every view of the window show it anew, and what the Viewer made of it is made again, whether or not a Viewer shows it then.
    What the Viewer made of a picture remembers the listing's sidecars it was read with, and is made again when asked with a listing that says otherwise (a sidecar edited while the folder wasn't shown).
    **Where no listing says them** (search results, whose folders nothing watches, a share, a tab come back unwatched), a picture the Viewer shows from what it made before it was shown has its sidecars looked at again by name once it rests 150 ms, off the main thread, and is read again where its stars or turn differ; and the Viewer's own watch of the folder of the picture shown has it look at them as soon as one of their names changes.
    The other looks (the turn of a RAW's picture in Icons, the filmstrip and Info's picture, and Convert Images) are always by name.
    By name, each sidecar is looked for under the name its app gives it beside `IMG.ARW` (`OtherSidecars.namings`): an XMP, a RawTherapee `.pp3` and an ON1 `.on1` by either `IMG.ARW.xmp` or `IMG.xmp`, a DxO `.dop` by `IMG.ARW.dop`, a Photos `.aae` by `IMG.AAE`; and in capitals as well only where the folder's disk tells case apart or doesn't say, asked at each look, as a disk that ignores case finds `IMG.XMP` asked for as `IMG.xmp`.
    That is 8 looks for a picture's sidecars on a disk that ignores case (16 where it tells case apart), and 2 for its XMP alone, in place of 28 and 4.

## The viewer

- **The Viewer is a sixth view of the folder, as Icons and List are** (see [plans/viewer-as-a-view.md](../plans/viewer-as-a-view.md)).
  One file large, the folder's items in the filmstrip under it, and one selection, the pane's, with no list hidden under it.
  View ▸ as Viewer (⌘6, the next key after the five views: Finder's Gallery is ⌘4, which is Preview Grid here), a sixth segment of the toolbar's view control, and the right-click's View As;
  Starts In, a folder's View and a tab view's list the six views, so a folder, a tab view or a window view can keep it, and a shoot's folder opens in it.
  It shows a folder or search results, which keep a view of their own;
  over results Paste is dimmed and Reveal in Folder goes to the result's folder.
  Why: a viewer that covered a live list made every command choose between the file shown and the list's selection out of sight (what waited, what acted on the file shown, the clipboard's own rules, Paste going into the hidden folder), and Space on several items, Compare and Survey each kept their pictures their own way.
  Not built: the Viewer as today's ways in only, never a saved view, built as a view underneath, as a folder could never open in it, and Esc and ✕ would be its only ways out.
  - **Space, Return and a double-click choose the Viewer view, as ⌘6 does**.
    Space (Open in Viewer), Return or a double-click set to Show in Viewer, Compare from another view, Open in Other Pane on a file, ⌘6, View ▸ as Viewer and the toolbar's segment all make the Viewer the pane's view, or search results' view over them, the view on screen before the one it goes back to (`BrowserPane.setMode`, `keepViewerAsPanesView`).
    What is on screen is what is kept: Remember View, Folder View Options' Keep box and Save Tab View… keep the Viewer, closing to the view it goes back to, and a new tab, a new window or a second pane opened from a pane in the Viewer view starts in it, on the same selection and file, Markdown as its Preview or its source as there, read rather than edited, going back to the same view ("A new tab is where you are" in [windows-and-panes.md](windows-and-panes.md)).
    **Choosing it in a folder that keeps a view leaves the folder's view as it is**: ⌘6 and Space make the Viewer the pane's view, nothing marked unsaved, where ⌘1 to ⌘5 change the folder's view on screen;
    a folder is given the Viewer in Folder View Options, by Remember View or by its Keep box.
    Space shows whatever is selected, folders alone and nothing too ("The Viewer shows the selection" below).
    **It comes up in one go**: Space, Return, a double-click, Open in Viewer and Compare from a list keep the view before on screen while the file is read and its picture made, for at most 150 ms, then the Viewer view comes up with the file, its background, bar, filmstrip and status bar in one frame;
    a second Space brings it up at once;
    Esc, or another folder, view or search meanwhile, takes it back.
    ⌘6, View ▸ as Viewer and the toolbar's segment come up the same way, a second ⌘6 bringing it up at once and another view chosen meanwhile taking it back.
    However it comes up, a picture file is begun from the list before it is read, and no "No Files Here" shows while a file is read.
    **Each pane keeps one viewer**: a pane's viewer is made on its first Viewer view and kept, put away between its Viewer views (letting go of what it showed), so a Space after the first builds nothing;
    its PDF view, movie player, card, find bar and conflict bar are made the first time a file needs them.
  - **The file shown is the selection's lead**, the item last clicked or moved to;
    the other selected items are ringed in the strip, more lightly.
    Switching views keeps the selection, the list scrolled to it, as it does between the other views.
    ← and → select the next and previous item, folders too, as a list's arrows do, as the Viewer is a view like any other, stopping at the ends;
    a folder shows its card;
    with several selected they move the lead among them and keep the selection, the bar saying "3 of 12 selected", the status bar's right side the selection's count as in every view.
    ⇧→ and ⇧← (Extend Selection Right and Left in Settings → Shortcuts' Viewer group) run the selection from its anchor to the next or previous item, as a list's ⇧ and an arrow do;
    held down they repeat.
    They do so over every kind of file, text being read and a PDF too, as ← and → do;
    text being edited and the find bar keep them, as they keep ← and →.
    **⌘A selects what is in front**: with one item shown, inside it, what Copy then copies: all of a text's source or of Markdown's Preview, all of a PDF's text, every page, the text of a document Quick Look shows as a page (a Word document, HTML), every line Live Text found while it is the pointer tool, else the whole picture as Select Area's area, Select Area chosen first from no pointer tool or the Zoom tool, as M chooses it (the pane's and the app's);
    with two or more shown together, Compare's two among them, or nothing selected, every item the strip shows, folders too, the item leading kept.
    The keyboard goes to the file shown where it was elsewhere in the viewer, so Copy copies what was selected;
    the pane's selection doesn't change with one item shown.
    Where there is nothing to select (a movie, a sound, a card, an animation, a picture not drawn yet, Live Text still finding the text or having found none, an empty text, a document Quick Look shows as pictures (Keynote, Pages and Numbers documents, slides) or to look at (a spreadsheet), as text that can't be selected (RTF, OpenDocument text) or with no page in it (a font), one Quick Look hasn't loaded yet, a folder with nothing in it), Edit ▸ Select All is dimmed and ⌘A beeps;
    a PDF with no text in it (a scan) beeps, as whether it has any isn't known before it is asked (reading a PDF's text each time the menu is brought up to date would cost too much).
    The strip has no Select All of its own, as it never takes the keyboard: a click on its first item and a ⇧-click on its last, or Deselect All then Invert Selection, select every item.
    Not built: a strip that takes the keyboard, or one "in front" after a click on it, as too much risk and work for little gain.
    Deselect All selects nothing, as in a list, and the Viewer says so;
    Invert Selection inverts, the first item leading.
    Items that went from the selection (the Trash, another app, a filter) leave the item that took their place selected, or the one before it at the end;
    nothing selected otherwise (a folder just opened, Deselect All) says "No Selection", → then selecting the first item and ← the last;
    with nothing left in the folder, the Viewer says so.
    A selected file that goes (the Trash, another app, a filter that hides it) leaves the selection, the next file taking its place, as ⌘⌫ goes on.
  - **The strip is the list**: the same items in the same order, after the filters and hidden files, with sidecars as the Viewer's own choice folds them.
    **Folders are in it, as their icons**: one selected shows a card (its name, how many items its listing has, and Open), and Return, a double-click or Open goes into it, the pane staying in the Viewer view;
    the arrows stop at folders as at files.
    The home folder's Desktop, Documents and Downloads aren't counted for a card, as macOS would ask for permission first though nothing was opened.
    A click selects as a list's does: alone and shown, ⌘ adds or takes out, ⇧ runs from the anchor.
    The strip never takes the keyboard, which stays with the large area.
    A right-click follows the list's rule (on a selected item, the menu is for the selection; on another, for that item, selected first), and on the strip's empty part opens the list's background menu (New Folder, Paste, View As, Sort By).
  - **Esc goes back one level at a time**: a find bar, text selected in a picture (Live Text) or an area drawn on it (Select Area), then Edit (to Read), then Compare (to the selection as it shows, the selection kept), then out of the Viewer view to the view before.
    Several items shown together are no level of their own: Esc over them goes back to the view before, the selection kept.
    The bar's ✕ and Close Viewer leave it at once, after asking about edits not saved.
    **⌘W closes the pane, or the tab, as in any view**, as the Viewer is a view: after asking about edits not saved, it closes the pane the Viewer is in, or the tab where it is the only one, as "⌘W closes the pane it is in first" says;
    ⌘\\ and Reopen Closed Tab bring it back in the Viewer view.
    Esc, the ✕, Close Viewer and ⌘1 to ⌘5 leave the Viewer.
    **Esc in the sidebar closes the active pane's Viewer view**, as Esc there means to see a different view: with the keyboard in the folder tree or Favorites, Esc does what the ✕ does, at once, with no level of its own first (Edit, Compare, a find bar), asking about edits not saved, and to the same view Esc in the Viewer goes to ("Esc goes to the folder's view, else the view the pane was in").
    The keyboard stays in the sidebar.
    A filter typed in the tree ends first, and a name typed in Favorites is cleared first;
    held down, Esc closes nothing, so a held Esc that ended the filter leaves the Viewer open.
    Another pane's Viewer view is left alone.
    **Esc goes to the folder's view, else the view the pane was in**: over a folder that keeps a view, that view (its Closes To where it is the Viewer);
    else the last view other than the Viewer the pane showed folders in, whatever a folder's view showed on the way (`viewBeforeViewer`);
    with none, Icons, as a new window starts.
    The pane's own view goes back to that one too, so the Viewer left doesn't come back in the next folder.
    **The view the Viewer was opened from comes back where it was scrolled**, over the same folder or results: the item shown stays where it was on screen, and a file the Viewer went to that is out of that view is brought into view from there, moving as little as it needs (`ContentPaneController.placeBeforeViewer`).
    Another view, or another folder, starts at the top and brings the selection into view, as switching views does.
    Search results go back to the view they were in before it, kept apart from the folder's (`searchViewBeforeViewer`).
    **A folder's view or a tab view that starts in the Viewer says the view it closes to**, as closing the Viewer needs a view to fall back to: Closes To beside the View in Folder View Options and Starts In in Tab View Options, any view but the Viewer, kept with the view.
    A folder that opens in the Viewer by its own view closes to it.
    **The Viewer entered from a view closes to that view**, by two rules: Esc goes back where it came from, and Closes To is for a folder or tab view that starts in the Viewer.
    In Folder View Options the View chosen back to the Viewer takes the Closes To saved with it, so choosing it again there is no change.
    **Closing the folder's own Viewer is no change**: Esc, the ✕ and Close Viewer in a folder whose view saved is the Viewer show the view it closes to with the folder's view still the Viewer, nothing marked unsaved, until a view is chosen for the folder, ⌘6 opens it again, the folder's view changes its view, or the pane leaves the folder (`BrowserPane.viewerClosed`);
    so a folder that opens in the Viewer shows no change to save after Esc.
    The view showing is always its Closes To, so one changed meanwhile shows at once, and a view chosen for search results leaves it closed for when they end.
    Folder View Options says the folder's view meanwhile (the Viewer), a tab view saved meanwhile keeps the view showing, and a session keeps none of it: coming back to the folder, a relaunch too, opens its Viewer again.
    A folder's view saved by an earlier version without a Closes To has Icons.
    A folder renamed or moved while on screen is the same folder still: its own Viewer closed for now stays closed.
    In a tab view it is the view the Viewer opens over (`PaneKeeps.opensViewer`), so a tab view an earlier version saved as opening the Viewer reads as Starts In Viewer, closing to the view it kept.
    ⌘1 to ⌘5 switch at once, the selection kept and the list scrolled to it.
  - **Back and Forward are folder steps only**, as in every other view;
    looking at files is selecting.
  - **Going to another folder keeps the Viewer view, unless the folder's own view keeps another**: the tree, the path bar, a folder's card and Return on a folder, a double-click in the strip, Back and Forward, Enclosing Folder, Go, a favorite, a folder link, after asking about edits not saved;
    the new folder shows its remembered selection, or nothing selected.
    Where the folder keeps no view, or keeps the Viewer, or keeps only other settings, the Viewer view goes on as the pane's view.
    **A folder whose own view keeps another view shows it, as over any view**: the pane's Viewer view is left as Esc leaves it, the pane going back to the view it had before the Viewer, so the Viewer doesn't come back in the next folder (`BrowserPane.attemptNavigation`).
    ⌘6 or Space in that folder brings the Viewer back over its view.
    **A tab view, or a window view's tab, that sends a pane to a folder and opens the Viewer there shows the Viewer in that folder**, whatever the folder's own view keeps and with Close the Viewer when opening another folder on: the pane goes there as one sent to show a file does (`showingFileIn`), as the Viewer is what was asked for there.
    The Viewer a folder's own view brought goes on as the pane's view where the next folder keeps no view, by the same rule.
    **Search results' Viewer view is theirs alone**: a folder gone to from results in the Viewer view shows the view it would show from results in any other view (its own view's, else the pane's), and so does the folder they cover once the search is cleared, the view it had before the search;
    the results' own view stays the Viewer, so Back brings them back in it and the next search opens in it.
    Only the pane's own Viewer view, under results shown in their own view, goes on into a folder gone to from them, as from the folder (`BrowserPane.attemptNavigation`, `TabSearch.refreshDisplay`).
    Why: results and folders each keep a view of their own ("A pane's search results have a view of their own"), a search started from the Viewer view already showed its results in theirs, and the Viewer carried one way only came back where it had been left (results in the List, the Viewer chosen over them, a folder gone into, Back, Esc, then another folder opened in the Viewer).
    Cost: a folder opened from results in the Viewer view shows in its own view, and Space brings the Viewer back.
    **Where the pane goes to show a file, the Viewer stays whatever the folder keeps**: Follow, Open in Other Pane on a file, a Markdown link to a file, a file a saved session showed elsewhere (`BrowserPane.showingFileIn`), as the file is what was asked for.
    Why: opening a folder from the folder pane and finding the Viewer over a folder saved in another view reads as the saved view not being honored.
    Cost: browsing pictures in the Viewer through the tree drops out of it at a folder saved in another view, and Space brings it back.
    **Settings → General ▸ Leave the Viewer when going to another folder**, on at first: on, every folder gone to shows as a folder whose own view keeps another does, the pane going back to the view it had before the Viewer (a folder whose own view is the Viewer still shows it), the ways that go to show a file still keeping it.
    The app's, not the pane's: it says how one browses, not how a folder shows.
    It lets both ways of browsing stand.
    A disk ejected or a folder that can't be read takes the pane where the list would go, staying in the Viewer view.
  - **Commands act on the selection, as in a list, however many items show**, as Capture One does, clean and consistent with the rest of the app: the keys, the menu bar and a right-click on any item shown act on everything selected, Compare's two too;
    to act on one, take the others out (a place's ✕, ⌫ on the lead, a ⌘-click in the strip) or select it alone.
    What has the keyboard keeps its keys: text being edited takes typing and its editing keys, and a text, a PDF or a movie with a selection of its own copies that with ⌘C (Copy File copies the file);
    with nothing selected in it, ⌘C over a movie, a sound, a PDF or text being read copies the file, as over a picture or a card.
    Paste, Paste as File and Move Items Here go into the folder shown, and what comes in appears in the strip, selected.
    Rename asks in the Rename dialog for one item and opens the Rename sheet for several, as there is no row to edit;
    New Folder, New File and New Folder with Selection are named in the Rename dialog, then selected.
    Reveal in Folder switches to the view before, the item selected, its folder opened first over search results;
    Show Original, from the menu or a card's button, leaves the Viewer view first too.
    Over search results both open the folder first and leave the Viewer view there, so the view search results show in stays as it was.
    **Return on any card does what its button does, and a double-click in the strip opens what a list's double-click opens**: an app opens, an installer, a disk image, an archive (extracted, as ⌘O extracts it) or a script opens, a link whose original isn't shown shows it, a folder goes in, whatever Opening Files says, as a list opens them.
    Return on a file the viewer shows does nothing, as it is shown already, Return being the text's in Edit and a card's one button being what Return presses in macOS.
    **A double-click in the strip on a file the viewer shows does what Opening Files says for Preview Grid and Rows**: Show in Viewer (as at first) leaves it shown, as it is already;
    Open with Its App opens it in its app;
    ⌥-double-click makes the other choice once, as in a list.
    The Viewer has no column of its own ("Not built: … a setting of its own for Opening Files" below);
    the preview views' is the one whose reason fits it, a view of pictures being for looking at them.
    A double-click on the large picture still zooms.
    A double-click in the strip acts on the item double-clicked, as its first click selects it alone.
    **The strip marks what is cut or copied**, as the list and the Icons view do with Settings' Mark copied and cut items: a cut item dimmed, the scissors or the copy badge at its place's bottom right, the tags having the top right.
    Quick Look and Share start from the item's place in the strip.
    Sort By, Folders First, Hidden Files, Sidecar Files, the filters and the folder view commands work, reordering or narrowing the strip.
    **Group By is dimmed**, as the strip has no groups, and so are Columns and Open in Viewer;
    Captions are the Viewer's own ("The Viewer has its own captions, background behind pictures and sidecar choice").
    The size commands zoom the file;
    the status bar says on its left what shows (a picture's pixels and zoom, a page, a line), its right the selection's count and size as in every view.
    **The status bar stays the file's through a step**, so the folder's "1 of 240 selected · 12 MB" doesn't flash at every step: while the next file is read, what was said of the one before stays for up to 0.4 s, then the line is empty;
    the folder's line and path come back only where nothing is said of what shows (a folder's card, no file), never between two files.
  - **Edits not saved are asked about whenever the selection would leave them**: an arrow, a click in the strip, a view switch, a folder change (the sidebar letting go of the folder too), a search beginning or ending, Follow turned on, a tab view, a window view in place of the window, and the writes that take the file or a folder it is in away (Move to Trash, Move To… once its folder is chosen, Move to Other Pane, New Folder with Selection);
    Save, Don't Save or Cancel, Cancel keeping the file and its edits.
    A write that would be refused is refused before it asks, and a drag doesn't spring folders open over edits.
    Delete Immediately, which asks first already, lets them go with the file.
    A filter that hides the file keeps it on screen with its edits, nothing selected, until another file is chosen;
    a write that makes something (New Folder, Paste, Duplicate) leaves the selection on the file rather than asking;
    Merge All Windows leaves a window with edits where it is, and a disk ejected takes such a tab Home rather than closing it.
  - **⌘↑ and ⌘↓ in a text being read scroll it to its top and its end**, as in any text, before Enclosing Folder and Open take them.
  - **Drag and drop as from and onto a list**: a drag from the strip drags the selection, or the item pressed alone where it wasn't selected before the press;
    in Compare, a picture pressed that wasn't selected goes alone.
    Files dropped on the large area or the strip's empty part go into the folder shown, on a folder of the strip or a folder's card into that folder, copied or moved by the list's rules.
  - **Type-to-filter is the one filter the Viewer doesn't have**: its letters are the viewer's tools ("the viewer never filters, so its letters are free");
    every other filter works, and a name typed in another view shows in the filter bar ("A filtered Viewer says so" in [names-and-search.md](names-and-search.md)).
  - **Kept with the pane**: panes, tabs and windows keep the Viewer view as they keep any view, with the view it goes back to, the selection's lead, Read or Edit and the tools, Compare not kept;
    a tab duplicated in the Viewer view is in it, and a pane whose Viewer view is under search results in a view of their own comes back in it over its folder.
    A pane an earlier version saved as a passing look comes back with the Viewer as its view.
    A pane an earlier version saved with a file shown in place opens in the Viewer view on that file, the view it had as the one before;
    a file it showed beside the other pane's list comes back as a Viewer view on its own.
  - A right-click on the large area with no item shown (nothing selected, a folder with nothing in it) gives the folder's menu, as a list's empty part does.
  - Not built: inline rename in the Viewer, as the dialog names;
    a setting of its own for Opening Files, as the strip's double-click follows the preview views' column.
- **The Viewer has its own captions, background behind pictures and sidecar choice**.
  **Its captions are those of several items shown together**, a setting of the pane's, as a preview view's captions are: View ▸ Captions (None, Name, Details, then Under or Over) sets them in the Viewer view, a line of the Viewer's options in Folder View Options and Tab View Options keeps them, names under at first.
  **Named "Several Shown" in the Viewer**, as "Captions" there would read as Preview Grid's and Rows': the heading of the status bar's options and the toolbar's view menu in the Viewer view, the heading over View ▸ Captions' first choices (which names Preview Grid or Preview Rows in those views), and the line in Folder View Options and Tab View Options.
  View ▸ Background Behind Pictures (Window, Neutral Gray, Black) and View ▸ Sidecar Files (Show as Files, Fold into Pictures) set them in the Viewer view, and the toolbar's view menu and the status bar's options (left of the folder view's symbol under a file) have them under headings, as Preview Grid and Rows have them, its captions with them.
  Window and Fold into Pictures at first, as culling with Space then ⌘⌫ then carries a RAW's XMP along.
  Its own shows however the Viewer came: ⌘6, Space, Return, a double-click, Compare, a folder that opens in it, Follow, a link, Open in Other Pane, a tab view that starts in the Viewer;
  the commands change its own there.
  The Viewer entered from Preview Grid on black shows its own, Window at first, until the Viewer is set to black once.
  Why: the Viewer looks one way, and the Viewer's options in Folder View Options are always what it shows.
  Its own is the pane's and the app's as set last, as a preview view's options are: kept with the pane in its tab and at quit, taken by a pane opened from it;
  **a folder's view keeps it in the Viewer's options of Folder View Options, offered in every view, and a tab view in the Viewer's options of Tab View Options' View page**.
  A change made in the Viewer in a folder whose view keeps it is that view's, unsaved until Save.
  One sidecar choice serves the Viewer over a folder and over search results, where the preview views have one each;
  over search results a folder's view doesn't decide it.

- **The Viewer shows the selection** (see [plans/viewer-shows-the-selection.md](../plans/viewer-shows-the-selection.md)), as Capture One's viewer shows the images selected with no mode to enter: one item alone;
  two or more together, every kind, up to twelve places;
  Compare's two while Compare is on.
  There is no mode to enter or leave for several, and no Return to show one of several alone.
  - **Every item selected has a place**, in the list's order, laid out in balanced rows (`SeveralLayout`: a picture as wide as its shape at its row's height, each row its own height, so the smallest picture is as large as it can be).
    A picture is drawn;
    anything whose content can be drawn (a PDF, a document, a slide, a movie) shows its preview at its shape, as large as a picture's place;
    what has only its icon (a folder, an app, an archive) shows it at 128 points at most, on its row's line, taking no more room.
  - **Twelve places at most**: twelve selected show all twelve;
    thirteen or more show eleven and a twelfth place, "and N more…", the page the lead's (pages of eleven from the first, the last filled from the end, so twelve places show whenever more than twelve are selected, never a last page of two);
    ← and → past the eleventh turn the page, and a click on "and N more…" turns to the next, round from the last to the first.
    Entering the Viewer view with more than twelve selected opens on the first page, the first item leading, unless an item was asked to lead (a double-click on it): ⌘A and a run selected leave the lead at their end, which would open on the last page;
    the list keeps that lead after Esc.
    A Viewer view following the other pane does the same when it is given another set of more than twelve;
    within the same set, the lead moved is followed to its page.
  - **The lead is the keyboard's place**, the selection's own: a thin ring in the accent, ← and → move it across every item and page, ↑ and ↓ a row, and a click on an item's place moves it there (on a picture a double-click zooming it too);
    the bar names it and says its place, "3 of 12 selected";
    the Info panel describes it.
    It decides nothing of what commands act on.
  - **A place's ✕ takes its item out of the selection, ⌫ the lead**, nothing done to the files;
    one left shows alone.
    Return does nothing, as over a picture shown alone.
  - **Over several, the zoom, the turn, J and the navigator, the exposure warnings and focus peaking act on every picture; the histogram and the info are off**, as sharpness and clipping are what a burst is checked for side by side, and ⌘+, ⌘−, ⌘0 and ⌘9 are wanted there: the zoom commands and the bar's zoom act on the lead, the others following with Sync Pictures on, and a zoom over several is not kept for the next picture shown alone;
    J switches every RAW shown to the other of what the lead was set to show (the first RAW where the lead isn't one), whatever each draws yet, all alike;
    one chosen embedded by J stays so when zoomed, and a RAW coming in (a page turned, the selection grown or changed) takes J's choice while several stay shown, so they never end mixed;
    the histogram and the info would cover most of a small place;
    C begins Compare from two pictures selected or more (the lead the select where it is a picture, else the first), and Compare ended shows the selection as it is.
  - **The strip chooses what is selected, the places the lead**: a plain click in the strip selects that item alone, selected already or not, as in Icons and the lists;
    ⌘-click and ⇧-click as a list's, of any kind, with no count.
    ⇧→ and ⇧← run the selection from its anchor to the next or previous item, folders too, as the arrows go.
    Not built: Capture One's click on a selected item moving the lead, as the strip would differ from every list.
  - **Nothing selected shows an empty Viewer**, "No Selection": ⌘6 selects nothing, as no view's key changes the selection;
    a folder opened in the Viewer view starts with nothing selected;
    Space with nothing selected opens it so;
    Follow shows it when the pane it follows has nothing selected;
    → and ← then select the first and the last item.
    Items that leave the list leaving nothing selected (Move to Trash) have the item that took their place selected, as a step would go on.
  - **A new order keeps what is shown**, as it keeps the selection in every view, in its new place in the strip.
  - **The status bar is every view's**: on the right the selection's count and size, Calculate for folders, as in every view;
    on the left, in place of the path, only what the item on screen is (a picture's pixels and zoom, a PDF's page, a text's line and format), giving way first;
    with nothing said of it, the path, as in every view.
    The selection's size is as the file is now: one another app rewrote since its details were read takes the size the folder read again gives, though the Viewer view has no rows on screen to read its details again as the List's do; one the listing gives no size (a link) has its details read again.
    The Info panel's facts and total of several items (their kinds, dates, modes and sizes) follow the same rule (`DetailsNow`, one for all of them), so a folder another app wrote into shows its new date, and a file rewritten its new size, though no row on screen reads them again.
  - **Memory, RAWs and reading ahead**: each picture among several is made at its place's size, made again larger if its place grows, and at the screen's once it shows alone;
    a RAW shows its embedded JPEG until zoomed;
    nothing is read ahead while several show, the next page neither.
    Items that leave stay in the cache as any file stepped away from.
    How the pictures are sized and kept is in [the previews' pipeline](../records/previews-pipeline.md).
- **Compare's key from anywhere is ⌃⌘Y, View ▸ Compare** ([the mock](../mocks/letters-and-filter.html)).
  In the Viewer it is the viewer's C, beginning or ending Compare (the Picture menu's Compare too), from two pictures selected or more;
  with several shown, of the lead and the picture after it.
  What it does from another view is in "The Viewer shows the selection".
  - ⌃⌘Y sits beside Quick Look's ⌘Y;
    ⌥⌘Y is Finder's Quick Look slideshow.
  - Settings → Shortcuts has one Compare row under View with two lines of keys, "App" (⌃⌘Y) and "Viewer" (C), as the tag keys' rows have (`ViewerKeyRows`);
    the Viewer group has no Compare of its own, and the palette lists one Compare.
  - **Letters still filter the list; no command outside the viewer takes a key without ⌘, ⌃ or ⌥.**
    Not built: a key that starts the filter (/) with single keys for a short list of commands (Compare, Survey, the tag keys), single keys set per view, a selection of two pictures or more turning the viewer's letters into commands, or ⌥ and the viewer's letter.
    Each brought edge cases (keyboard layouts, text fields, the folder tree, which commands may have one key) for the one gain of a modifier less on a few culling commands, which ⌃1 to ⌃7 and the ⌘ keys already serve.
    Of the viewer's other commands none is brought to the list: its tools only change what the viewer shows next, rotation is on screen only, and the zooms and Compare's moves need the viewer open.
- **Zoom to Next Face is D (⇧Z alternate), Zoom to Previous Face ⇧D** ([plans/photo-culling.md](../plans/photo-culling.md)): the next face's eyes, or the one before, round from the last to the first and back, as D / ⇧Z is always the next face, and Z or ⌘0 fits.
  It zooms at the zoom the picture has when zoomed in already, and a picture fitted at the zoom last chosen in the pane, at first 100%, so a shoot is checked at the zoom chosen, briefly showing "Face 1 of 3" in a floating HUD at the picture's bottom right (clear of Info over Picture's tags and facts, the top-right overlays, and Scores' line among several shown) and keeping it in the status bar while zoomed in until panned away or fitted again (panning keeps the walk's place so D still advances).
  Faces go left to right, one above another the largest first (`PictureFaces`);
  a picture fitted again since starts the walk over.
  Faces are found by Vision on the Mac (`FaceFinder`), from the picture drawn, the first time D (or ⇧Z) is pressed for the file, and kept with it.
  No face and no subject either (a blank or flat frame;
  with no face it walks the subjects, below): a notification at the bottom right of the window, "No faces found", kept up while D (or ⇧Z) is pressed again, not a beep, as a beep didn't say why.
  **Pressed before the picture is drawn** (just stepped to), it waits and zooms once the picture shows, the presses meanwhile adding up, rather than beeping for a picture a moment from showing;
  another picture acted on by then lets them go.
  **In Compare and over several, with Sync Pictures on, one count walks every picture** (with Sync Pictures off, the lead alone walks its faces): the walk's count starts at the first face and goes up by one each D (or ⇧Z), down each ⇧D.
  Every picture shows its own face at the count, round its own faces, faces taken left to right (`PictureFaces.face(at:among:)`), so every picture with a face lands on one and each with more than one moves on at every step.
  One with no face follows the guide (the select, or the lead among several) on the same part of itself, as a frame in which Vision missed a face would otherwise go elsewhere.
  A guide with no face walks its subjects instead, and the others theirs, a face or not (below, "Focus Point is A…");
  a guide with neither zooms where it is.
  Not built: each other picture going to its face in the spot of the guide's, or to its face nearest the guide's, as with a guide of one face every other picture with someone in that spot stayed on that face press after press, and nearest left a picture with faces of its own unzoomed where none was near;
  nor the picture with the most faces as the guide, as which picture that is would be hidden, and it changes as the selection does.
  Quick presses add up.
  The pictures then move together with the differences kept, as Sync Pictures moves them.
  **The count starts over when the pictures are fitted again** (Z, a double-click, ⌘0), **when another set of pictures is shown** (the selection changed, a page turned, one taken out), and when the Viewer closes or a picture is shown alone;
  not when the lead moves, a picture is panned or Sync Pictures is turned, nor in Compare when the candidate steps.
  Another guide (Make Select, Swap, another picture made the lead) goes on at the count.
  A candidate stepped to, or a picture coming in among several shown, goes to its face for the count once drawn;
  a picture not drawn yet doesn't hold the others back.
  **Its button leads the bar's zoom**, so it is found: `person.crop.rectangle`, a click the next face and an ⌥-click the one before, as ⇧D.
  It is over a picture only, not a PDF, which has the zoom too;
  left out for room after the zoom's steps and before the zoom;
  in ⋯ after the picture's zooms.
- **Focus Peaking is ⌃P**: a picture tool kept per pane as the others, off at first.
  It draws green over each sharp edge, from the picture drawn and, zoomed past it, from the part at its own pixels, whose marks take the place of the picture drawn's also where nothing in the part is sharp, so the smaller picture's marks don't show again over a soft part ([the previews' pipeline](../records/previews-pipeline.md) says what counts as sharp).
  Its button is the first the bar leaves out for room;
  ⌃P and the Picture menu always have it.
  It works over several shown too, on every picture.
- **Focus Point is A, Zoom to Focus Point ⇧A, Scores Q, and D (or ⇧Z) goes to the subject on a picture with no face** ([plans/viewer-focus-and-scores.md](../plans/viewer-focus-and-scores.md)): the Viewer only, and only the pictures on screen (the one shown, Compare's two, up to eleven shown together), each costing something only while it is on.
  Nothing is shown for the filmstrip or the folder views, which would mean reading pictures not on screen.
  - **Focus Point** is a picture tool kept per pane as the others are, off at first, with a button in the default bar (`viewfinder`).
    It draws yellow corner brackets, 2 points over a dark edge at any zoom, around each area the camera focused on (`FocusAreas`).
    They are read the first time it is on or ⇧A is pressed for the file, from its header and maker's notes, never its pixels: Sony's FocusLocation (a point, drawn as a square of 6% of the shorter side), Canon's AFInfo2 (its areas in focus;
    EOS bodies only, as the compacts are said to count the areas' height the other way, unchecked), in a TIFF-based RAW (ARW, CR2) or a JPEG, else EXIF's SubjectArea or SubjectLocation (an iPhone's).
    Nikon's DSLRs record a numbered AF point, whose place would need a table of each body's points, Canon's CR3 and Sony's and Canon's HEIF keep their notes in an ISO media file the reader doesn't open, and no Fuji original was at hand: theirs show none, and the status bar says "Focus point not read for this camera" while the tool is on.
    A file of a camera the reader knows that records none (an export, mostly), or of no camera at all (a screenshot, a scan), says "No focus point recorded".
  - **⇧A** walks the focus areas as D / ⇧Z walks faces (`ViewerPictures.zoomToSpot`): at the zoom the picture has zoomed in, else the zoom last chosen in the pane, as Z;
    round several areas;
    in Compare and over several each picture to its own with Sync Pictures on;
    pressed before the picture is drawn, it waits for it, as D / ⇧Z does.
    None: a notification in the status bar's words, "No focus point recorded", or "Focus point not read for this camera" for a camera whose point isn't read (a Nikon, a Fuji, a Canon CR3), as most of those files have none read and a beep on each said nothing of why.
    It is kept up while ⇧A is pressed again.
    It is in the Picture menu after the tools, and in ⋯ with the picture's zooms;
    its button is in Show in Toolbar, unticked at first.
  - **Scores** is a picture tool kept per pane, off at first, its button in Show in Toolbar, unticked at first.
    It is a panel at the top right, under the histogram, with the sharpness (0 to 100, Sharp from 60, Soft from 35, Blurry below), Vision's aesthetics score as Quality, and the faces and how many have an eye closed, in orange;
    each face is boxed over the picture with Vision's face capture quality, orange with "Eyes closed" where one is.
    Over several shown it is one line at the right of each picture's foot ("Sharp 82 · 1 of 3 with eyes closed"), as a panel would cover a small place;
    in Compare each half has its own panel, "Sharper" on the sharper by 8 points or more.
  - **What a score is**: it is worked out from a smaller copy of the same size for every picture, so a picture scores about the same alone and among eleven ([the previews' pipeline](../records/previews-pipeline.md)).
    The sharpness is measured across the eyes of its largest face (a face's smooth skin has few edges sharp or not), else where the camera focused, else the middle half.
    The eyes come first, as the plan says, so a portrait whose focus missed the eyes reads soft though the place the camera locked on is crisp.
    Closed eyes are found by Core Image's face detector, matched to Vision's faces by where they are.
  - **When**: a picture is scored once while it shows, a moment after it is drawn, so an arrow held down scores none of those passed.
    One no longer shown when its turn comes is skipped, and a picture whose panel is hidden (behind several shown, in a pane not laid out yet) has nothing worked out until it shows again, its tools then run as its panel shows;
    the picture scored is the one drawn once the rest is over.
    Core Image looks for closed eyes only where Vision found a face.
    What was found of a picture stays with it through a read again that changes nothing of it (its sidecar's stars), and goes with its file from one side of Compare to the other at Make Select and Swap, so neither works it out again.
    How many are scored at once and what it costs are in [the previews' pipeline](../records/previews-pipeline.md).
  - **D (or ⇧Z) on a picture with no face** goes round its subjects as Vision's attention saliency finds them, the largest first, briefly showing a floating HUD at the picture's bottom right (clear of Info over Picture's tags and facts, the top-right overlays, and Scores' line among several shown) and saying "Subject 1 of 2 · no faces" in the status bar while the picture stays zoomed in, with no box drawn over the picture;
    the commands are Zoom to Next Face or Subject and Zoom to Previous Face or Subject.
    Subjects are looked for only when D (or ⇧Z) finds no face, and kept with the file.
- **Live Text is T: the text in the picture shown is found on the Mac, to select and copy, its dates, addresses, numbers and links to click** ([plans/live-text.md](../plans/live-text.md)): VisionKit's own overlay, the one Preview and Photos use, over the picture shown alone in the Viewer view, however it came.
  It is never over several shown, in Compare, in Preview Grid or Rows, the Info panel's picture, the Navigator or Quick Look.
  - **A pointer tool** ("The pointer tools: Zoom, Select Area and Live Text"), kept per pane as the picture tools are, off at first, so a Mac that never turns it on never analyzes a picture;
    the Live Text choice of the Pointer Tool line in Tab View Options and Folder View Options.
    Its button (`text.viewfinder`) is in the default bar in the pointer tools' group, blue while on;
    with several shown or in Compare the button and the menu item are dimmed, and T beeps;
    back on one picture it acts again as the pane has it.
    On a Mac whose VisionKit reads no text, neither shows.
  - **No network**: only text is asked for, never Visual Look Up, whose results come from Apple's servers, so no Look Up and no Copy Subject;
    the overlay's menus lose Look Up and Translate where they offer them (`PictureTextMenu`).
    What the overlay's menu offers for selected text is Search With Google (it opens the browser, the browser's own connection, as a link opened from a file is), Copy Text, Share Text…, Copy Image and Share Image…;
    for a phone number, an address, a date or a link, the system's actions for it (a call or a message, Add to Contacts, Show Address and Copy Map URL, a new event, the link opened) above those.
    Quick Look Link is taken out too, as it loads the page in the app.
    Show Address stays: macOS's own map card, a system service's, as Open Link is the browser's;
    it can be told from Add To Contacts only by its English title.
  - **No floating controls; Browsey's own Live Text banner**: VisionKit's corner button and its bar of quick actions along the picture's foot are hidden, as nothing in Browsey floats over a picture as a bar of buttons.
    While Live Text is on for a picture shown alone, every line found is outlined and the picture dimmed a little around them, and an accent-tinted banner under the viewer's bar (in the filter bars' style, hiding with the bars in full screen) makes the active mode unmistakable even when the Live Text toolbar button is hidden: it shows whether it is scanning, found no text, or how many lines were found, with a **Copy All Text** link when text is found (briefly confirming "Copied") and a `×` button to turn Live Text off.
  - **A press on text selects it; anywhere else the picture behaves as before**: a drag over text selects, a double-click a word;
    a click on a date, an address, a number or a link gives its actions;
    elsewhere a click clears a selection and does nothing more, a drag moves the picture and a double-click zooms it, so a press a little off the text never zooms instead of selecting.
    **⌘C copies the selected text** while there is some, else the file as before (Edit ▸ Copy, one command acting on what is selected);
    ⌘A selects every line found ("⌘A selects what is in front").
    **Esc clears a selection first**, then goes back a level as before;
    it doesn't turn Live Text off.
    The arrows, T and the other keys stay the Viewer's while text is selected.
  - **No Copy Text in Picture**: ⌘A then ⌘C copies every line found, with the keys everyone knows, while Live Text is on, as such a command would need it on too.
    It has no button, Picture menu item, row in Settings → Shortcuts or in the command palette;
    a key given to it and a Show in Toolbar tick for it are let go as the settings are read, and a bar left with the default's ticks follows the default again.
  - **When**: the picture drawn is analyzed once, a moment after it is drawn (an arrow held down analyzes none of those passed), at the size it is drawn at, the screen's, as VisionKit makes a picture smaller itself, so a larger copy reads no more ([the previews' pipeline](../records/previews-pipeline.md));
    it refuses one past 8,192 pixels on a side.
    Turned, it is analyzed again for the turn it shows at, as VisionKit places the text it finds on the picture as it is analyzed;
    each turn's is kept while that picture stays drawn, so turning back or Live Text off and on finds nothing again.
    A RAW's embedded JPEG and the RAW rendered after it are each analyzed, as each is drawn, the text found in the one before showing meanwhile where the two are the same shape at the same turn, so the outlines don't blink;
    a picture drawn anew (another file, the same changed on disk, one picture again after several) is analyzed anew.
    Nothing is analyzed while it is off, for a picture not on screen, or ahead of the one shown.
  - **Not for an animation** (a GIF of several frames): its text would be its first frame's over every frame;
    T beeps and the item is dimmed.
    A force click or a three-finger tap over the text doesn't bring up Look Up.
  - **QR codes and barcodes are not found**: VisionKit on macOS returns none, so there are no codes to click ([the previews' pipeline](../records/previews-pipeline.md) has the check).
- **The pointer tools: Zoom, Select Area and Live Text, one at a time, and a double-click to zoom** ([plans/pointer-tools.md](../plans/pointer-tools.md)): what a single press on a picture does is the pointer tool's, and a double-click zooms with any of them.
  - **A double-click zooms** (Zoom to Fit or Last Zoom, as Z), **a ⇧-double-click to 100% or fit** (as ⌃Z), at the point double-clicked;
    a click zooms nothing, giving the picture the keyboard and, among several, making it the lead, as a click that zoomed zoomed by accident (a click to give the keyboard, to pick the lead, or one just off Live Text's text).
    ⇧ rather than ⌥, as ⌥ already does the other way from Sync Pictures for a click or a gesture, and keeps doing it.
    A click and a double-click add up (the first click of a double-click does what a click does), so no click waits to see whether a second comes.
  - **One pointer tool at a time, or none**: turning one on turns the one on before off, and its own key, button or item turns it off.
    **Kept per pane** as the picture tools are (the pane's, and the app's as chosen last;
    with a saved tab, at quit, by tab views and folder views): Folder View Options and Tab View Options have a Pointer Tool line of its own under Picture Tools (None, Zoom, Select Area, Live Text;
    Live Text only where the Mac reads text in pictures).
    Settings saved with Live Text on read back with Live Text as the pointer tool.
  - **Zoom Tool** (no key at first, `plus.magnifyingglass`): a click zooms as Z does, a ⇧-click as ⌃Z, the second click of a double-click doing nothing more, so a double-click zooms once with it too.
    The pointer is the system's zoom in, or zoom out where a click makes the picture smaller (a picture smaller than the pane, shown as it opens, is enlarged by a click, so its pointer is zoom in).
    A drag moves a zoomed picture and a press held zooms while held, as with no tool.
    It works over every picture shown: one, several, Compare.
  - **Select Area (M, `rectangle.dashed`)**: a drag over the picture's room draws an area on the picture, in the pixels of the picture as it shows (whole pixels, inside it, at least one each way);
    a drag inside it moves it, held inside the picture;
    one on a handle (the corners, and the middles of the edges where the area is long enough) resizes it, turning over past the edge across.
    **Its size in pixels shows beside it**, in a dark capsule out from the corner being dragged, inside the area where the view's edge would cut it off, at its lower right at rest, not in the bottom bar where it would be missed.
    The picture outside it is dimmed a little.
    A drag past the pane's edge with the picture zoomed moves the picture, a step each frame.
    A click outside it clears it.
    A double-click inside it (on a handle too, as an area a few points wide is all handles) is **Zoom to Area**: the area fills the pane, the side that fits first touching its margin and the picture keeping its shape, at the area's middle, the area kept.
    Again, the zoom changing nothing on screen (the area at the picture's edge too), the picture fits, as every zoom here goes back.
    It is a zoom chosen by hand, as ⌘+ and a pinch are, as Z and a double-click are one, so the zoom one goes to the other goes to: Z, a double-click, the holds and the faces go to it once the area is gone, a tiny area's 1600% too until another is chosen.
    Not built: a limit on what counts as a zoom chosen, as a rule harder to say than the zoom it guards against, which the bar shows.
    **Z with an area drawn is Zoom to Area**, Z again fitting;
    ⌃Z stays 100% or fit.
    Drawing, moving, resizing or clearing an area chooses no zoom.
    An area that fills the pane already with the picture fitted (as wide as the picture where its width decides the fit) has nothing to zoom to: Z, a double-click in it and its menu item make the ordinary zoom at its middle instead, so Z always changes what shows.
    A double-click outside it zooms as anywhere, and a ⇧-double-click goes to 100% anywhere.
    Zoom to Area is in the area's right-click menu after Copy Selected Area, never in the Picture menu, which is long enough;
    no setting zooms to an area as it is drawn, which would take the overview away just as the area is checked.
    Esc clears it first;
    another file, a turn, the file changed to another size, several shown and the tool turned off clear it;
    a zoom, a move and a resized pane keep it.
    It works over one picture shown alone and still: with several shown, in Compare and over an animation, its button and its item are dimmed and M beeps.
  - **⌘C copies the area** while there is one, as it copies Live Text's selection (Edit ▸ Copy, its title still Copy), and **Copy Selected Area** and **Zoom to Area** lead the right-click menu inside the area, above the turns and the file's items, as the text's items lead it over text;
    the file's Copy Image stays in its place there, copying the whole picture.
    **What is copied is the file's own pixels**, turned as the picture shows: a picture ImageIO reads is decoded as the file stores it and cut there, then turned upright, its colour space kept.
    A RAW is rendered from its data, whichever version is drawn, as the embedded JPEG J shows is the camera's preview, often smaller than the sensor's pixels the size counts, with the saved edits or the auto adjustment the pane's RAW Files applies to its picture, so the copy looks as the picture shows;
    a RAW macOS can't render is cut from its embedded JPEG, then the picture's pixels.
    A CMYK or Lab picture, which a PNG can't hold, is rendered to RGB instead, and a float one drawn into RGB;
    a picture turned (by its orientation or in the Viewer) is drawn anew, at 16 bits a colour where the file has more than 8 (a 16-bit TIFF or PNG), so its own pixels are kept, and at 8 otherwise.
    It goes on the clipboard as a PNG, which every app pasting a picture reads (Copy Contents gives a JPEG as its own bytes alone), without the light above white;
    the PNG is ImageIO's own, at its settings ([the previews' pipeline](../records/previews-pipeline.md)).
    The clipboard is left as it was until the copy is ready, and isn't written if something else was copied meanwhile;
    past half a second a toast says "Copying…", as Copy Contents' does for a slow disk, then "Copied area" with the size of the picture put there, or that it couldn't be made.
    How copies asked for one after another are made is in [the previews' pipeline](../records/previews-pipeline.md).
  - **With no tool, the pointer over a picture is the open hand**, fitted or zoomed, the closed hand while a drag moves it, as Capture One shows it, over a picture alone, among several and in Compare;
    **over the picture itself only**, the room around it (the sides of a portrait picture fitted, the gaps between pictures) keeping the arrow, as the Zoom tool's pointer does.
    The hand shows over a picture that fits the pane too, as an arrow there would say nothing of what a press does (a double-click zooms, a press held shows the loupe);
    the magnifier stays the Zoom tool's, so the tools still tell apart.
    A drag at fit moves nothing, which the hand promises a little past.
    **With Live Text on, the picture has no pointer of its own**: the arrow, VisionKit's I-beam over its text, as with the hand under the text the I-beam showed only now and then, VisionKit setting it itself.
    The ✕ of a picture among several is left out of the hand (a hole in its place, set again as the ✕ shows, hides or moves), so the arrow shows over what takes the picture out, whatever AppKit would make of two places one over the other.
    Other files keep their views' own pointers, which already say what a press does: the I-beam over text and Markdown, PDFKit's over a PDF, Quick Look's over its documents, the player's over a movie, the arrow over a card and a tile among several.
  - **Live Text becomes a pointer tool**: on, it takes the press over text as before;
    turned off by Zoom or Select Area, its outlines go and nothing is analyzed.
  - Not built: an area of a presentation, a document or text, whose pictures are Quick Look's at a fixed size or which have no size of their own.
- **A fitted picture comes within 6 points of the pane's edges**, near the 5 or so Capture One leaves, as 16 looked too much and 4 too tight: the same room on every side, so the side that decides the fit (the top and bottom of a portrait or a landscape in a wide pane, the left and right of a landscape in a narrow one) is 6 points from the edges and the other two take what is left.
  This holds for a picture alone, each half of Compare, and Zoom to Area's fill.
  Among several, a picture's place has its gaps already and the picture takes none.
- **Sync Pictures (L) zooms and moves the pictures shown together as one**, as Capture One's ⇧ gestures do: one toggle per pane, kept as the picture tools are, on at first, shared by Compare and several shown.
  It is a Picture menu item with its checkmark, and a button on the Viewer's bar over every picture, dimmed while fewer than two pictures show, in Show in Toolbar and ticked at first.
  - It is about how they are viewed: the zoom, the place, the faces, the turn.
    Commands that change files act on the selection whichever way it is.
  - On, a zoom (a double-click, Z, a pinch, the zoom keys, a hold) lines the others up at its zoom, the same percentage, and the same place of each as a share of its width and height;
    a fit fits them;
    a move (a drag, a scroll, a key's glide, the navigator) takes each the same distance on screen, so each keeps its own place against the others.
    Off, each moves alone, and the keys act on the lead (Compare's candidate).
  - ⌥, read as a mouse gesture begins, does the other way for that gesture;
    the keys take no ⌥ and follow the toggle.
  - Turning it on moves nothing;
    only what the person does is followed, a layout fitting a picture again (a window resized) never.
- **The other sidecars are read**: a `.pp3`'s `Rank` (1–5, RawTherapee's stars;
  0 none) and `ColorLabel` below an XMP's, in the stars, the Rating filter and Info.
  A `.aae`, `.dop` or `.on1` says its app edited the picture where no XMP names one, and beside an XMP that does, or another such file, is no disagreement on Edited, as several apps' files are no dispute about who edited it.
  A Capture One `.cos` or a Lightroom Classic `.acr` beside a picture folds into it and goes with it, but isn't read: a `.cos` is rarely beside its picture, and an `.acr` is beside an XMP that names the app.
  A drone's `.srt` gives its movie's Location in Info.
  `.thm` and `.lrv` aren't used: Quick Look was measured fast enough for movies.

- **A file is shown in its pane, in the Viewer view**.
  The plan, with what is built and what is still open (the size limits, the themes, tree-sitter), is [plans/text-viewer.md](../plans/text-viewer.md).
  How it works:
  - **The ways in, and nothing else in the menu bar.**
    File ▸ Open In ▸ Viewer (Space), and a file's right-click menu after Open With, for one file;
    View ▸ as Viewer (⌘6), the toolbar's view control and View As;
    each a view chosen.
    Open in Other Pane (⌥⌘↓) takes a file as well as a folder: the other pane shows it in its Viewer view ("Follow links a Viewer view to the other pane").
    Not in the menus: View File, a Viewer Pane toggle, Follow Selection, Next and Previous Item, Edit Text and Save, as they would be dimmed items, and a toggle that could disagree with Two Panes.
  - **The viewer shows a file's content, or a card for a file it has nothing to show of**.
    Content is what a file is opened to be looked at: pictures (camera RAWs, DNG and HEIC among them), PDFs, text and source code, Markdown, movies and sound, fonts and 3D models, and the documents Quick Look draws (Word, Excel and PowerPoint, Pages, Numbers and Keynote, RTF), the kinds Settings → Previews names;
    a name it doesn't know is content when the file holds text (a README, a Makefile).
    Apps, installers (`.pkg`, `.mpkg`), disk images, archives, scripts that run when opened (`.command`, `.tool`, compiled AppleScript), web links (`.webloc`, `.url`, `.inetloc`), other packages and files of unknown formats that aren't text are not;
    a link or an alias whose original isn't content is its own kind.
    A shell or a Python script is source code, shown as text: opening it doesn't run it.
    The rule is one, `ViewerContent` in BrowseyFoundation, and double-click and Return set to Show in Viewer go by it ([windows-and-panes.md](windows-and-panes.md), "Opening files").
    - **Stepping never skips an item**: through the folder or through a selection, every item of the list is a stop, an app or another package too, and a folder, and the count counts them all;
      only the files are read ahead.
    - **The card**, centered on the stage as Quick Look draws a file it can't preview: the file's own icon at 128 pt, its name, its kind and size (none for a package, whose size is Calculate Size's to work out), "Modified" and its date, a line its kind has, and one button, in the system's fonts, the details in the secondary color, light and dark, on the background behind pictures (grey and black take the dark look, and over grey nothing is dimmed: "Background behind pictures").
      Each button runs the command it names, by the same code, and is dimmed with a tooltip saying why where that command can't run now:
      an app's is Open, its line its version;
      an archive's Extract, as File ▸ Extract (dimmed while another file operation runs, as the menus dim it);
      a disk image's Mount, as opening it does;
      an installer's Open with Installer (the app macOS opens it with);
      a link's or an alias's Show Original, its line where it leads, the Viewer view giving way to the view before first;
      a web link's Open in the browser's name, its line the address;
      any other file's Open with its default app's name;
      a folder's Open, its line how many items it holds ("The strip is the list"), going into it in the Viewer view.
      An archive's count of items isn't shown: reading it means reading the archive.
      The tag keys, Move to Trash, the filmstrip and the bottom bar (its size) work on a card as on any file, and the bar has no picture tools for it.
    - **The right-click menu starts with Open**, above Open With, for every kind, so a card's action is there too: it is the list's item menu ("Right-click menus in the Viewer are the list's");
      ⌘O opens the selection, the file shown where it is the one selected.
      Neither is on the viewer's toolbar.
  - **What the viewer does is in the viewer**: its bar shows what applies now (Read or Edit, Save while there are edits, Follow with two panes, the next and previous file, the buttons Show in Toolbar has ticked), and its menus the rest, with the keys it takes while it has the keyboard (⌘S, ⌘F, → and ←, the picture's letters, Esc): over a picture the Picture menu what acts on it, and ⋯ what every file has.
    Save File, Next Item, Previous Item and the picture's tools can be given other keys in Settings → Shortcuts.
  - **⌘S in Edit with nothing to save does nothing, without a beep**, as an editor's Save does;
    in Read, where there is nothing to save, it does nothing quietly too, as ⌘S never beeping is simpler than quiet in one mode and a beep in the other.
  - **Next Item stops at the last file and Previous Item at the first**, as the list's arrows stop at its ends: **the key does nothing there, without a beep**, as a beep at each press past an end is annoying, and no other view beeps there;
    the bar's buttons and the ⋯ menu's items are dimmed.
    So do First Item and Last Item at their end, ⇧→ and ⇧← at the end of the selection, the arrows over several shown past their first or last, a presentation's slides and Keynote's and Pages' pages stepped past the first or last, and a PDF's pages stepped by ← and → past the first or last.
    **The rule: moving and reaching an end is quiet; a key or command that can't act beeps**, as a list's arrows and a dimmed menu item's key do in macOS.
    A zoom key at the largest or smallest zoom beeps at its press, not at each repeat while it is held.
    Compare's candidate stops so too.
    Move to Trash on the last file shows the one before it, and Compare begun on the last picture takes the one before it as the candidate.
  - **The bar says the file's tags after its name**: the dots of its colored tags, as a row of the list draws them, then every tag's name ("Green, Keep") in the bar's secondary color, cut short at the end past 220 points with all of them in the tooltip;
    nothing for a file with none.
    They are the tags as the list knows them now, so a tag key changes them at once;
    in Compare, the candidate's, whose name the bar says.
    They are left out of the bar when it is narrow after each picture tool, before the place among the folder's files.
    A viewer's key of + (Settings records ⇧= as +) is what ⇧= pressed runs, as ⌘⇧= runs a command whose key is ⌘+.
  - **A ✕ at the bar's right end leaves the Viewer**, after the ⋯ menu, with the tooltip "Close Viewer (Esc)".
    It is Close Viewer: edits not saved are asked about first, in Read or Edit, and the pane shows the view it was in before.
    It stays where it is as Save comes and goes, and a narrow bar never leaves it out.
    At the left end, macOS's side for closing, it would sit beside Previous Item, one click too far from closing while stepping through a folder.
  - **→ and ← go to the next and previous file, for every kind**, with ⌥⌘] and ⌥⌘[ as their second keys, and the list's order after the filter bar's choices;
    they select it ("The file shown is the selection's lead").
    Plain → and ← step the files, as stepping through a folder of pictures is the commonest use of the viewer, and ⌃ digits are the tag keys'.
    They work the same over every kind of file in Read, taken before the view with the keyboard (a movie, Quick Look's preview) can keep them;
    in text being edited and in the find bar they move the caret, as in any text.
    Within a file, ↑ and ↓, Space, ⇧Space and the page keys move it: they glide a PDF, a picture or text, and step a presentation's slides and Keynote's and Pages' pages.
    ⌥→ and ⌥← are the file's sideways movement: five seconds of a movie, and a picture or a PDF's page wider than the pane moved sideways;
    in text being edited they move by a word.
    ⌥↑ and ⌥↓ move within a picture as ⌥→ and ⌥← do, whatever its zoom: ⌥ with any arrow moves within the picture, and one that fits the pane has nowhere to move.
    A PDF's pages are stepped by the page keys and Go to Page, not by the arrows.
    ⌘→ and ⌘← are Back and Forward, and ⌃→ and ⌃← are macOS's for Spaces.
    Where Settings → Shortcuts gives Next and Previous Item other keys, → and ← are the file's (a PDF's page, a slide, a picture moved sideways).
    The bar's buttons are ← and → arrows, which name their keys, and not chevrons, which the toolbar's Back and Forward are.
  - **What the bar does, and the preset zooms, can be given keys, none to begin with (except ⌃Z for 100% and ⌥Z for 50%)**: First Item and Last Item (in Compare, the candidate's first and last picture past the select), Close Viewer (as the ✕: no steps back from Edit or Compare first;
    Esc still goes back a level at a time), Read or Edit (text), Follow (where the bar shows it), and Zoom to 25% or to Fit, Zoom to 50% or to Fit (⌥Z), Zoom to 100% or to Fit (⌃Z) and Zoom to 200% or to Fit (a picture, the lead among several, a PDF or Quick Look's document, which zooms from 50% and so has no 25%;
    200% to look closer than Z's 100%, 50% and 25% to see more).
    Each toggles between that scale and fit, dimmed only when the file is already both at that scale and fitted.
    In ⋯, the zooms are split into three groups by separators: one-way View zoom steps first (Zoom In, Zoom Out, Actual Size, Zoom to Fit), then the toggle zooms (Zoom to Fit or Last Zoom for pictures, then 25%, 50%, 100% and 200% or to Fit), then a picture's spot zooms (faces and focus point).
    They are rows of Settings → Shortcuts' Viewer group and of the command palette, taken while the viewer has the keyboard, as the picture's tools are, and may be a letter on its own.
    Not built: 75% and 150%, which ⌘+ and ⌘- step past.
    Its appearance and theme are its own, one for the app, in that menu.
  - **The source's selection is the theme's color, not the accent**, as a code editor's is.
  - **In Edit, the caret's line is marked**: shaded in the theme's color of the current line, from where the text starts (not the margin before it) to the right edge, and its number drawn in the theme's text color, lighter than the other numbers in a dark theme and darker in a light one.
    A selection within one line marks its line; one over several lines marks none. Read marks no line.
  - **The pane's bottom bar tells of the file** (its line, language and format, a picture's pixels and zoom) in place of the folder's path, and with several selected how many are.
    **The folder view's symbol stays at its right end, with its dot**, in the Viewer however it came: a change made in the Viewer is the folder's view's where it keeps the Viewer's options, and nothing else would show it unsaved.
  - **A viewer's Read or Edit and Follow are the pane's**.
    Each pane has its own, kept with it in a saved tab and taken by a pane opened from it, as its sizes are.
    Read or Edit starts at the one chosen last in any pane, which is the app's, and one chosen by hand is the pane's and the app's from then on.
    **Return, the bar's Read or Edit and Esc from Edit each choose it**: whichever way the text went to Edit or back to Read, the next file opens that way, so Edit chosen in the bar, then Esc, Esc, opens the next file in Read, as Return then Esc, Esc does.
    In a folder whose view keeps the Viewer's Read or Edit, Return and Esc never mark it unsaved: they change it only back to the one saved, taking back a choice made in the bar there (Edit chosen in the bar, Esc, Esc, and the next note opens as the folder saved it), and otherwise are the file's alone, as Esc out of every note in a folder kept in Edit would otherwise mark its view changed and open the next note in Read ("Closing the folder's own Viewer is no change").
    **Markdown's Source or Preview is the pane's too**: chosen in the bar or ⋯, the next Markdown file the pane opens opens the same way, after the Viewer view is closed too, and it is kept with the pane in a saved tab and taken by a pane opened from it;
    it starts at the one chosen last in any pane, which is the app's, Preview at first.
    Neither a folder's view nor a tab view keeps it, as the pane already remembers it, and the options sheet would grow for a case that may not come up (a code folder opening HTML and JSON as source while a notes folder opens Markdown as its Preview).
    A saved tab's file comes back as it showed, as Read or Edit does.
    It is one choice for every file that has a Preview, HTML, SVG, CSV and JSON too: Source chosen on a JSON file opens the next Markdown file as its source.
    Follow starts on;
    turned on or off by hand it is the pane's from then on, and Open in Other Pane links the other pane's Viewer view or not as that pane's says.
    A Viewer view entered by ⌘6, Space or a double-click starts unlinked, showing its own pane's selection, whatever the setting, as Space shows this pane's selection by its nature;
    only Open in Other Pane, a saved session and a tab view link it.
    A tab view can set both for a pane, and a folder's view its Read or Edit, over the pane's while it shows that folder ("A folder's own view").
    The picture tools follow the same rule ("Where the tools are" below).
  - **Follow links a Viewer view to the other pane**: the viewer beside the list is the Viewer view of the other pane, which can follow this pane's selection, so there is one kind of viewer.
    Follow is offered in a Viewer view whenever the tab shows two panes;
    on, the pane selects what the other pane selects, a moment after the last change (as the Info panel waits), going to its folder first where it is another;
    off, it is a pane in the Viewer view on its own selection.
    Each pane keeps its own view and selection.
    Open in Other Pane on a file opens the other pane in the Viewer view at that file, its view from then on, linked as its Follow says;
    with one pane, the second opens first.
    The keyboard stays where it was.
    **One pane follows the other at most**: Follow turned on in one turns it off in the other, so neither sends back what it was sent;
    a tab view giving both a following Viewer view makes the one not active follow.
    **Follow keeps the Viewer over a folder's own view**, as the pane goes there to show a file ("Going to another folder keeps the Viewer view, unless the folder's own view keeps another").
    **Follow replaces its own Back steps**: while the pane is still where Follow took it, the next folder Follow takes it to takes that place in Back and Forward, so Back goes to where the pane was before it followed;
    arrived somewhere another way, the next is a step of its own.
    An item the follower's filters hide leaves it on its own selection, its filters kept.
    Follow doesn't outlive the second pane: the pane left alone is unlinked, and a saved first pane without a second, or beside one that follows it, reads back unlinked.
    Two Panes closes a pane and brings it back as it was, its Viewer view and its link with it;
    a tab view keeps whether its Viewer view followed, and one of one pane closes the pane that isn't active, as Two Panes does, a Viewer view that followed it then a pane on its own.
    ⌘W in a Viewer view closes its pane, as in any view.
    Following goes on while editing: a new selection asks Save, Don't Save or Cancel when there are edits.
  - **The Viewer view keeps to its file**.
    Never because of what the pane reads on its own (its first folder, the folder again, the folder above one that went, a folder followed to its new name, Home for a disk that went) does the file shown change but as the list's selection does.
    **With edits, a command that sends the pane to another folder asks Save, Don't Save or Cancel before the pane moves**: Save or Don't Save, and the pane goes where it was sent, staying in the Viewer view unless the folder's own view keeps another ("Going to another folder keeps the Viewer view, unless the folder's own view keeps another");
    Don't Save puts the text back as the file has it, so edits let go never show as if saved.
    Choosing the folder search results show the items of moves the pane too, from the results to the folder: it asks the same.
    Cancel leaves the pane, the file and its edits as they were, and the sidebar's row goes back to the folder on screen.
    A Viewer view following the other pane isn't asked about when that pane goes elsewhere: its own pane hasn't moved, and Follow asks only once it brings another file.
    It knows its file by what it is, not by its path: renamed or moved, by this app or another, the file is shown, watched and saved where it went, its edits kept, and the selection follows it where the list shows it;
    moved out of the folder, it has left, as a file moved to the Trash leaves, the next file taking its place.
    What Browsey itself renames or moves it follows by the write, on any disk;
    what another app does, only on a disk that tells which file is which ("What moves is followed by what is known, never by a guess" in [decisions.md](../decisions.md)).
    Moved to the Trash, or no longer to be found (deleted, moved to another disk, or renamed by another app on an exFAT or FAT32 disk), the file leaves the selection and the next takes its place;
    with edits they stay, the viewer saying how it went, "was moved to the Trash" or "is no longer there", never "was deleted", which it can't know, and Save asks first, then makes a new file where it was, the one in the Trash staying there, as the viewer says in those words.
  - **Read or Edit is remembered** for the next file, and with each pane in a saved tab.
    Save is ⌘S, only in the pane that shows the file, written beside the file and put in its place so it keeps its permissions, tags and dates.
    **Save doesn't replace a version written since the one the edits were made to, as far as the file's date tells**: just before the write, the file's date is compared with the one the viewer read, wrote, or showed changed with the bar;
    a file written since that no watch told of (by another Mac, on a share) isn't replaced, the save says so and keeps the edits, and the bar then offers the edits or the file on disk, after which Save writes over it.
    What the date can't tell is left: a write with the same date, a file whose date the viewer never knew, and one written in the moment between the look and the write.
    A leave question answered Save after the file was written meanwhile, or came back, doesn't leave: the answer was about the version before, and the file stays with the bar that offers the edits or the file on disk.
    A file that went and is put back goes only where nothing is now: another file there, or a link, even one that leads nowhere, is never replaced.
    Edited means the text differs from the file.
    **Save is written off the main thread, so a disk that stops answering (a share, a USB drive) holds the save, never the app**: through `BlockingWork`, the text as it was when Save was pressed.
    What is typed meanwhile stays an edit, measured against what was saved;
    the edits count as unsaved until the save ends, so whatever would leave the file waits for it.
    One save at a time: Save asked for again while one runs saves once it ends, if there are edits made since, and does nothing otherwise, without a beep (as an editor's Save with nothing new), as a Save that did nothing during a save would leave what was typed meanwhile for a second press, and as the system's documents queue a save asked for during another.
    After half a second the bar says "Saving…" in place of "Edited", Save dimmed unless there are edits made since;
    a save that ends sooner changes nothing on screen but the edits it saved, so a quick one never flickers.
    The file's watch is held back while the save runs, and the disk looked at once it ends, against what was written: the app's own write never raises the bar that says another app changed the file, nor takes the file it replaced for one gone.
    Leaving (another file, another view or folder, Close Viewer, closing the pane, tab or window, quitting) waits for the save without a question, and goes on if it saved everything;
    edits typed during it, or during the question's own Save, are asked about after, and so is a file in another pane or tab edited while a quit or a close waited;
    one that fails keeps the file on screen with its alert, as the question's own Save does.
    One question about edits is on screen in a window at a time: the other pane's file, asked to be left meanwhile, stays with its edits, as Cancel would leave it, rather than a second question over the first, which a click meant for the first might answer;
    a pane waiting for its save holds up no question of the other pane's own, though Follow waits for both panes' questions and saves before it brings the follower another file.
    No Quit Anyway: a quit waits until the disk answers or gives up, as what else is left waits.
    Revert to Saved or Use Their Version chosen during a save goes back to the file as the save leaves it, once it ends.
    A file Browsey renames or moves after the save wrote it is the file saved, under its new name.
    One gone from its place when the save comes to write it (moved, renamed or deleted meanwhile) isn't written anew there, as a file that went is never put back unasked: the save says it couldn't, and the edits stay, to save where the file is now.
    Leaving a file with edits asks: another file selected, its pane sent to another folder, another view, leaving the Viewer view, closing the pane, the tab or the window, and quitting ("Edits not saved are asked about whenever the selection would leave them").
  - **A text's encoding is told from its bytes**: a byte-order mark names it;
    without one, UTF-8;
    a file UTF-8 can't read anywhere, with no zero byte, is Windows Latin 1, written back so on Save.
    The whole file is looked at, so a file with a byte UTF-8 can't read far into it opens as text, to read and edit, not in Quick Look.
  - **Typing in Edit keeps the line's indent and carries a list on, as a code or notes editor does**, without a setting, as editors that do this rarely have one.
    Return keeps the indent before the caret;
    on a line of only its indent it leaves that line empty, as Xcode and VS Code do, rather than with spaces at its end.
    **Each language says how it is edited, apart from how it is colored**: as prose, as code or keeping only the indent, its colors choosing only where it says nothing, so a `.log`, colored as code, carries lists on as a `.txt` does.
    Prose: Plain Text, Log, Markdown, reStructuredText, AsciiDoc, Org and Typst.
    Code: the programming languages, CSS, YAML and TOML.
    Only the indent: CSV, an ignore list (`.gitignore` and the like, whose `{` opens nothing), HTML, XML, INI and the other settings files, and diffs.
    In prose it carries a list on: `-`, `*`, `+`, `•`, `1.` and `1)` counting up (`01.` going on as `02.`), AsciiDoc's `**` and `.`, and a task's `[x]` going on as `[ ]`.
    In Markdown, Plain Text and Log a `>` quote goes on too, and a list inside it.
    Return on an item with nothing in it ends the list, the marker taken away, or takes a nested item a level out;
    on an empty quote it takes a level of the quote away.
    A `-`, `*` or a number with no space after it, a Markdown rule (`* * *`), an Org heading (a `*` at the line's start) and anything in a fenced code block or a comment are text.
    A CSV keeps only the indent, though it is shown without colors as Plain Text is: a row may start with `-` or `1.`, and its tab parts fields, so Tab always types one.
    In code, Return after `{`, `[` or `(`, or `:` in Python and YAML, ending the line before the caret (a comment after it passed over) goes a level deeper.
    Between a bracket and its closer it puts the closer on a line of its own at the opener's indent.
    A closing bracket typed with only the indent before it on its line goes back to the indent of the line above where that line opened the block, else a level less than that line's, never further right than it was;
    so a closer typed after Backspace has taken the indent back already stays where it is.
    A bracket in a string or a comment opens nothing, by the coloring's own lexing; nor does one ending a line too long to color (a minified file's), which isn't lexed.
    Tab with a selection over more than one line, or on a list item not in a quote, indents those lines a level, and Shift-Tab takes the selected lines, or the caret's, a level out, each one step of Undo;
    lines selected with nothing in them are left as they are.
    Otherwise Tab types the file's indent: spaces to the next stop in a file indented with spaces, a tab elsewhere.
    Backspace in an indent of spaces takes back to the stop before;
    with the caret right after a list's marker it takes the marker away, the item's text kept, and right after a quote's `>` that `>`.
    A level is the file's own indent as the status bar names it, else two spaces in YAML, four in Python, a tab elsewhere.
    ⌥Return and ⌥Tab type a plain line break and tab, as in any Mac text.
  - **The keyboard goes into the text when its pane is focused**, and a click anywhere in the viewer makes its pane active and gives it the keyboard.
    In Read the arrows, Space, Home and End move the text, and Tab goes on to the next pane.
    Esc in Edit goes to Read and Return in Read goes to Edit, what the next file opens in too ("A viewer's Read or Edit and Follow are the pane's");
    Esc in Read goes back a level, out of the Viewer view to the view before where nothing else is open ("Esc goes back one level at a time").
    With the keyboard in a find bar, Esc closes the bar only and gives the keyboard back to the text, in Edit and in Read, so Esc in the find bar never goes on to leave Edit too;
    the next Esc is the viewer's.
    With the bar open and the keyboard back in the text, Esc is the viewer's, as in TextEdit.
    The match Return went to stays selected, so typing replaces it, drawn in the theme's color of a match until the selection moves (a selection made before the bar opened, the bar finding nothing since, keeps the color of a selection), and in Edit its line is marked as the caret's line is: a selection within one line marks its line, as otherwise after Esc the caret would seem lost, the match in the pale color of a selection with no caret and no line marked.
  - **A PDF, a Word document, a presentation or a spreadsheet takes the keyboard and the page keys**.
    A PDF is drawn by the viewer with PDFKit, as Preview draws one, so it can zoom and step its pages;
    one locked with a password stays Quick Look's, which asks for it.
    Every other file whose content the viewer shows (a document, a font) is Quick Look's preview;
    what isn't content has its card (above).
    As the file opens the keyboard goes into it, a PDF at once and Quick Look's preview once it has loaded, so the arrows and Space move it with no click;
    only when the viewer had the keyboard, so a Viewer view following the other pane never takes it from that pane.
    The app's page and half-page keys move it, ↑ and ↓ step a presentation's slides, ⌥→ and ⌥← move a page wider than the pane sideways, Tab goes on to the next pane and Esc goes back a level, all taken before the view with the keyboard sees them.
    - **The View menu's size commands zoom the file a pane shows**: Make Bigger, Make Smaller and Default Size are Zoom In, Zoom Out and Actual Size, with ⌘+, ⌘- and ⌘0 (⌘= too, which the viewer takes before the view with the keyboard keeps it), and View ▸ Zoom to Fit (⌘9) fits it.
      A PDF opens at the pane's width, as Quick Look showed it;
      the bottom bar gives its page, of how many, and its scale.
      A Word document, a spreadsheet or a Pages document, Quick Look's web view, zooms from 50% to 500%: its page keeps its layout and grows, as wide as the pane allows and sideways past it (Quick Look's centering view widens with the page's own zoom), rather than being magnified inside the page's width Quick Look gave it, which would crop it.
      A presentation's slides, drawn by Quick Look's own pages, don't zoom: the commands are dimmed.
      They are in the viewer's ⋯ menu too, with their keys.
    - **A PDF or a Word document opens with its page as wide as the pane, and Zoom to Fit takes it back there**, Zoom to Fit being the default, the same for both kinds.
      It stays as wide as the pane as the pane is resized, until it is zoomed.
      A PDF opens at the top of its first page, at whatever zoom it opens, not where PDFKit would keep it while it sets the scale, a sixth of a page down with the top cut off.
      There is no setting for it;
      Actual Size, chosen once, goes on to the next document as any zoom does.
      A spreadsheet or a Pages document fills the pane already;
      a picture opens shrunk to fit and never enlarged, as Preview opens one, and Zoom to Fit fits it whole.
    - **↑ and ↓ glide a PDF, a picture and text in Read, as a web page's arrows do**, rather than a line for each key repeat, jumping a few times a second.
      In Edit they move the caret, as in any text.
      The speeds are about two thirds of a web view's, timed on one: a press moves about 30 points, a key held reaches about 665 points a second within a sixth of a second, and letting go stops it within about 25 points;
      ⌥→ and ⌥← too where the page or picture is wider than the pane.
      Quick Look's web view does this itself.
    - **In text they are Bigger Text, Smaller Text and Default Text Size**, the text's size in the pane, which the ⋯ menu's Bigger Text and Smaller Text set too, each pane's own ("The text's size, Wrap Lines and Line Numbers are each pane's");
      Zoom to Fit is dimmed.
    - **A picture is the viewer's, and zooms**: it opens shrunk to fit and never enlarged;
      Actual Size shows its pixels as points, as a browser does (and as Markdown's Preview draws one);
      Zoom to Fit fits it in the pane, enlarging a small one;
      a pinch zooms it.
      ↑ and ↓, and ⌥→ and ⌥←, move one larger than the pane, Space and Shift-Space a page, a drag moves it, and the bottom bar gives its size in pixels and its scale.
    - **A picture's tools are plain letters while the viewer has the keyboard**, as the viewer never filters;
      text being edited and the find bar type them.
      Z shows 100% at the middle and goes back to fit, and a double-click zooms to 100% at the point clicked and back;
      a picture smaller than the pane, which opens at 100%, Z and a click enlarge to fit and take back to 100%, so they always change what shows, back as it opened, not as a zoom chosen, so the next picture opens as pictures open;
      ⌘0 and ⌃Z still choose 100%;
      **Z and a double-click zoom to the zoom last chosen in the pane**, as Lightroom's Z goes back to the Navigator's zoom, since 100% of a 45 MP picture is closer than most culling wants: Zoom to Fit or Last Zoom, from fitted to that zoom and from any zoom back to fit, except with an area drawn, where Z is Zoom to Area;
      the zoom last chosen is where it rests after a zoom by hand (⌘+ and ⌘−, a pinch, ⌘0, Zoom to 25%, 50%, 100% or 200% or to Fit, Zoom to Area) above the picture fitted, not what Z with no area drawn, a hold or a face step does;
      kept by the pane while the app runs, through viewers closed and opened, never saved;
      100% before any is chosen, and for a picture the zoom chosen doesn't enlarge past its fit.
      The holds and the faces zoom to it too.
      Zoom to 25%, 50%, 100% (⌃Z) and 200% or to Fit each toggle between that scale and fit on pictures, PDFs and Quick Look documents (from 50% for Quick Look).
      **Settings → Previews ▸ Use actual screen pixels for zoom** (the top item on that page, under Viewer; off at first; one value for the whole app, not a pane's, as it depends on the display rather than a folder) controls how picture zoom scales on a Retina display: on, 100% shows one photo pixel on each screen pixel; off, 100% shows one photo pixel per display point, each photo pixel as 2×2 screen pixels on a 2× display. On a non-Retina display the two are the same. Because opening never enlarges past 100%, a picture smaller than the pane opens at true 1:1 physical pixels when on (half its point size on a 2× Retina display). Changing it while a picture is zoomed in resizes the picture at once around the same spot, and moving a window between a Retina and a non-Retina display adjusts automatically.
      **The keys zoom to the place last zoomed to in the pane, the mouse at the pointer**, as when culling from the keyboard the pointer rests anywhere, and a burst keeps its subject in about one place, as Lightroom's Lock Zoom Position carries a place from picture to picture: Z and the preset toggles (25%, 50%, 100%, 200%) from a fitted picture zoom the select, or the lead among several, at where it last rested zoomed in (a Z, a double-click, a drag, a face), the middle before there is one, kept by the pane as the last zoom is;
      when already zoomed in past fit, a preset toggle zooms around the current viewport center so panning and immediately switching scale never jumps back to an earlier place;
      a double-click zooms at the point clicked;
      **The mouse held springs back**, to check sharpness without losing the place: held 0.3 s without moving on a picture shown fitted, it shows the zoom last chosen at the point pressed, the part shown following the pointer while held, and fits again when let go;
      a double-click, or a click with the Zoom tool, zooms as above.
      Not with Select Area on, whose press begins an area, nor over the text Live Text found.
      In Compare and over several shown the pictures follow with Sync Pictures on.
      The window losing the keyboard, or another picture shown, lets go.
      **Z has no hold**: a Z pressed a little long would spring back where it was meant to stay, as a tap is told from a hold only by the key's repeat delay;
      Z once, then the arrows through a burst zoomed, then Z, does what a hold would, as a step keeps the zoom and the place.
      J switches a RAW between its embedded JPEG and the RAW rendered;
      H the histogram, E the exposure warnings, I the info over the picture, C Compare;
      R and ⇧R turn the picture right and left (⌘R is Refresh, so Preview's keys can't be used).
      F shows and hides the filmstrip, for every kind of file.
      Each is a row of the shortcut table under Viewer, so Settings → Shortcuts changes it;
      a viewer's command may be given a letter or an arrow on its own, which is the viewer's only while it has the keyboard, so the list still filters by it, and no other command may.
      Whichever viewer command has such a key, Save File's too, text being edited and the find bar type it, so Save File given S doesn't take the letter from the text in Edit;
      a function key, which types nothing, stays the command's there, the tag keys' and Remove All Tags' too.
      The tag keys and Remove All Tags have rows of their own there, with no key at first ("Each tag key has a row of the viewer's too" in [file-operations.md](file-operations.md)).
      The same keys for every file: a tool's key beeps where it doesn't apply.
    - **Where the tools are**: the bar shows the symbols of Histogram, Exposure Warnings, Info and Compare only while a picture shows, and Filmstrip's for every file, each key in its tooltip, so text, PDFs and documents keep their quiet bar;
      **the bar's menus hold only what applies to the file shown**, each item with its key, rather than every tool, dimmed, and text's items under a picture.
      **Over a picture, a Picture menu left of ⋯ holds what acts on the picture**, as ⋯ would otherwise have 31 rows for a JPEG and nothing was to be hidden from it: its tools (Histogram, Exposure Warnings, Focus Peaking, Info over Picture, Navigator, Embedded JPEG, which names what its tick says is shown, with the words of the badge and the setting), then the pointer tools, Zoom Tool, Select Area and Live Text, then Focus Point and Scores, Compare and its moves (Make Select, Swap) and Sync Pictures, Extend Selection Right and Left, Rotate Right and Left, each group between separators, then RAW Files under a heading: its three choices of what RAW files show, then Use Saved Edits and Auto-Adjust, in the menu itself, flat so it is more discoverable;
      over several shown too;
      none for other files.
      Not built: submenus in one ⋯, as both menus stay flat and they split by what an item acts on, which can be guessed, not by how often it is used;
      nor a Viewer and a Picture menu in the menu bar, as the viewer keeps what it does in itself.
      **⋯ holds what every file has**: Save and Revert for text, Source and Preview for Markdown in Read (as a narrow bar leaves them out and nothing else switches them), Next and Previous Item, Find, Language for text, the zoom for what zooms (one-way View steps first: Zoom In, Zoom Out, Actual Size, Zoom to Fit; then the toggle zooms: Zoom to Fit or Last Zoom for pictures, and Zoom to 25%, 50%, 100% and 200% or to Fit, several shown too; then a picture's spot zooms: Zoom to Next Face or Subject, Zoom to Previous Face or Subject, Zoom to Focus Point), then Filmstrip and Show Next File After a Tag Key, text's look for text, Toolbar (Show in Toolbar, below), Edit in Text Editor for text and RTF, and Close Viewer.
      Within a picture, a tool that doesn't apply to it (J for a JPEG, Compare with no other picture) is dimmed.
      **The two menu buttons show their symbol and a small chevron as one face, centered**, as a pop-up's arrow at the far edge leaves a gap after the symbol, and `ellipsis.circle` draws a circle inside the button's: `camera.aperture` for Picture, a photographer's sign over a generic settings one, and `ellipsis` for ⋯;
      4 pt apart, never left out for room.
    - **The bar's buttons sit in groups**, keeping the viewer's own look rather than a toolbar's: the picture's tools (Histogram, Exposure Warnings, Focus Peaking, Focus Point, then Scores where ticked, Info, the Navigator, Embedded JPEG, Use Saved Edits and Auto-Adjust where ticked), the pointer tools (the Zoom tool, Select Area and Live Text, a group of their own so one turning the others off reads as one control), Compare, its moves, Sync Pictures and Extend Selection where ticked, text's (Find, Wrap Lines, Line Numbers, Smaller and Bigger Text, Edit in Text Editor, where ticked), then the faces, Zoom to Focus Point where ticked, and the zoom (Zoom Out, the zoom, Zoom In) for a picture, a PDF or a document that zooms, then Rotate Left and Right for a picture, then Filmstrip and Show Next File After a Tag Key, then the Picture menu, ⋯ and Close;
      4 pt within a group, 12 pt between.
      **The filmstrip's group comes last, after the turn**, as Show in Toolbar lists what every file has last: the bar reads left to right as Show in Toolbar reads top to bottom, for every kind of file.
      **Each group has a shape behind it**, as groups told apart by their gaps alone read as one row: a rounded fill a little larger than its buttons (the system's tertiary fill, 2 pt past them, 8 pt corners), as a toolbar's group of items is drawn;
      its buttons draw no bezel of their own, but one that is on keeps the accent's fill.
      The steps, Follow, Save, Read or Edit, Source or Preview, the two menus and Close keep their bezels.
      Not a wider gap, which takes room, nor a line between groups, which Finder's toolbar doesn't draw.
      The zoom says the percent, as the bottom bar does, and a click sets 100% or goes back to fit, its tooltip naming the key that does the same: Zoom to 100% or to Fit (⌃Z), falling back to Actual Size and Zoom to Fit (⌘0, ⌘9) where ⌃Z has no key, not Z, which goes to the zoom last chosen;
      text's size is in ⋯, and in Smaller and Bigger Text where Show in Toolbar ticks Text Size.
      **Over a picture the bar keeps its buttons in place**, so nothing appears, disappears or moves as Compare or another picture tool is used: every picture button ticked shows over one picture alone, Compare's two and several shown alike, dimmed where it doesn't act, as its Picture menu item is: Sync Pictures, Make Select and Swap over one picture, Select Area and Live Text in Compare and over several, the histogram and the info over several, which are off there.
      Live Text still shows only on a Mac that reads text in pictures.
      A narrow pane leaves them out a step at a time, the least needed first: Focus Peaking, the Zoom tool (Z and a double-click do what it does), the buttons ticked beyond the default's, Rotate, text's buttons, the zoom's steps, the faces, the zoom, Source or Preview, the RAW's badge, Find, the focus point, Select Area, Live Text, each other picture tool, Filmstrip, Compare, the tags, the place among the folder's files;
      the Picture menu and ⋯, which hold all of it, and Close never.
    - **Show in Toolbar ticks the buttons the bar shows**: a right-click anywhere on the viewer's bar, its buttons too, as on a Mac's toolbar, and ⋯ ▸ Toolbar, list the buttons the bar can show for the kind of file shown (a picture, text, a PDF, a movie or a sound, another document) under headings (Picture Tools, Compare, Sync and Selection, Text, Zoom and Rotate, Every File), each checked while ticked, then Restore Default Toolbar.
      Ticked, a button shows wherever it applies, in its place in the order above, and a narrow pane leaves it out in the order above;
      nothing is dragged or put in another order.
      What can't be ticked: the steps and the name, Save, Read or Edit, Source or Preview, Follow, the RAW's badge, the two menus and ✕, which show by the file's state or lead to everything else.
      Unticked, a command stays in the Picture menu or ⋯ with its key.
      **The app's, not the pane's**: one choice for every viewer, kept with the viewer's settings;
      none kept until a tick changes the default, and none again once the ticks are the default's, so a bar never changed takes the buttons later versions add to the default.
      The default is the picture's four tools, the focus point, Use Saved Edits and Auto-Adjust (so they are found), the three pointer tools (so they read as one group), Compare, the filmstrip, the faces and the zoom.
      **Not the turn**: a camera's orientation is applied already, so a picture is seldom turned by hand, and R, ⇧R and the Picture menu turn it;
      its two buttons are Show in Toolbar's to tick, and their room is about the two switches'.
      Not built: the sheet of a customizable bar (dragging items in and out and in order, a preview for each kind of file), as AppKit's sheet works only for a window's own toolbar, and the bar's order and the steps it leaves out for room are the tested ones to keep.
      **The tools are each pane's, as Read or Edit is**: Filmstrip, Histogram, Exposure Warnings, Info over Picture and Navigator, at first the filmstrip and the navigator shown and the histogram, the warnings and the info hidden.
      A pane that never chose starts with the last choice made in any pane, which is the app's;
      a tool turned on or off in a pane is that pane's from then on, and the app's, so the next new pane starts with it (each tool on its own: one turned in another pane meanwhile stays as it was turned there).
      They are kept with the pane in a saved tab and at quit and come back at launch, a pane opened from it takes them (Duplicate Tab, Two Panes on the active pane's folder, Open in Other Pane), and Swap Panes moves them with their panes.
      A tab view sets them where its Picture Tools row is checked, all five together, as the pane's and the app's from then on, a viewer open in the pane showing them at once;
      unchecked, a viewer it opens shows its pane's tools, as any viewer does.
      A folder's view that keeps the Viewer's keeps them too, shown over the pane's while it shows that folder, a tool turned there being the view's, unsaved until Save ("A folder's own view").
      How RAW files show is each pane's in the same way ("A RAW shows its embedded JPEG at once").
      **The text's size, Wrap Lines and Line Numbers are each pane's** in the same way (the owner, 2026-12-13): at first 13 pt, lines wrapped and numbered.
      Bigger Text, Smaller Text and Default Text Size (in the View menu, ⋯, the bar's Smaller and Bigger Text and the command palette), Wrap Lines and Line Numbers change the active pane's text, the other pane's staying as it was;
      a pane that never chose starts with the last choice made in any pane, which is the app's, kept with the preferences, each part on its own (a size chosen in one pane and Wrap Lines turned in the other both become the app's).
      They are kept with the pane in a saved tab and at quit, a pane opened from it takes them, and a tab or a workspace saved before panes had their own gives its panes the app's.
      A tab view keeps them on a Text line of its own under the Viewer's, the size and both switches together, as the pane's and the app's from then on, a viewer open in the pane showing them at once ("Tab views" in [windows-and-panes.md](windows-and-panes.md));
      a folder's view doesn't keep them.
      Show Next File After a Tag Key, the theme, the Light or Dark appearance and Show in Toolbar stay the app's;
      the background behind pictures is the Viewer's own ("The Viewer has its own background behind pictures and sidecar choice").
      Left out of the bar when it is narrow, after Source or Preview and the RAW's badge, before the place among the folder's files.
    - **The histogram** is red, green and blue over the picture's top right, with how much of it is clipped in the shadows and the highlights, counted from what is shown (the embedded JPEG or the RAW rendered).
      Blown is a pixel whose brightest channel is at 254 or 255, blocked one whose brightest is at 0 or 1, so a deep blue sky with no red in it is neither;
      the bars are drawn against the highest level but the two ends, which much black or white would make tower.
      **The exposure warnings** draw blown highlights in red and blocked shadows in blue over the picture, a block for each pixel, following its zoom and its turn.
      **The info** is the name, the camera and lens, the exposure and focal length ("1/250 s · f/8 · ISO 100 · 35 mm") and the time taken at the bottom left, and the tags at the bottom right, on the system's dark HUD panel, so it reads over a light picture and a dark one.
    - **The navigator**: while a picture is larger than the pane, at 100%, ⌘+ or a pinch, the whole picture shows small at the top left, the part on screen marked with a light line and the rest dimmed, as Capture One's and Lightroom's Navigator show it;
      it goes when the picture fits again.
      A drag of the mark, or a click beside it, moves the picture there, held at its edges;
      a scroll or a pinch over it goes to the picture.
      The mark follows every pan, scroll, zoom and turn as it happens, and the overview is turned as the picture is.
      On the same dark HUD panel as the histogram and the info, its longest side 176 points, or less in a small pane (a third of its smaller side at most), and none in a pane too small for 80.
      The top left because the histogram has the top right and the info and the tags the foot (Lightroom's Navigator is at the top left too);
      in Compare each picture has its own, under its caption, since each picture's shape and part shown are its own and the two move together.
      **Over several shown, every picture zoomed past its place has its own, all with one longest side**, rather than each place's own size deciding whether it has one: 30% of the smallest place's shorter side, from 56 to 120 points, each overview keeping its picture's shape (wide for a landscape, tall for a portrait);
      none on any where the smallest place can't hold 56 (more than 45% of its shorter side), so it is all or none.
      **It shows the picture the viewer drew already**, the one made at the screen's size (a RAW's embedded JPEG, then the RAW rendered), scaled down: nothing is decoded or drawn for it, a pan only moves its mark, and a step holds no picture of its own, so holding → costs what it does without it ([the previews' pipeline](../records/previews-pipeline.md)).
      A picture over 50 megapixels, made in parts once zoomed, has its overview from the same picture at the screen's size.
      **On at first; the Picture menu's Navigator turns it off and on**, kept with the viewer's other picture tools, each pane's.
      It has no button in the default bar, which is full enough (Show in Toolbar can tick one), and no key, as none was asked for;
      Settings → Shortcuts can give it one.
    - **The filmstrip** shows the folder's items under the file shown, after the filter bar's choices and in the list's order, each with its tags at the top right of its place, whatever the place draws, on a dark backdrop as Preview Grid's.
      A filter changed brings back the files it hid with their previews kept, not checked again, as the list's views do, even through a filter that showed none of them;
      the folder read again (a change in it, a tab come back), the strip checks its previews against the files once for that reading, the old ones shown until their checks answer.
      A place whose preview is being checked again, or made at a new size, keeps the old one until the new one comes, and asks again if the strip is hidden before then; shown again, the strip asks for its places' previews at once.
      Hidden (turned off, or the bars hidden in full screen), it asks for no preview, and asks again for those of its places as it shows.
      Opening the Viewer view asks for the strip's first previews ahead only while the strip is on, and takes them back if the view doesn't come up.
      The tags are on the strip, as under the picture they took room from it, and on the place's corner rather than the picture's, unlike Preview Grid, as a strip's places are small and side by side: the tags line up and cover less of each picture, as they already sat on a file's icon.
      The file shown is ringed in the accent, the rest of the selection more lightly, and in Compare the select marked with a small "S";
      a click selects as a list's does ("The strip is the list").
      **It is one setting for every kind of file**, as shown or hidden by the file's kind is confusing: shown at first, F or its button in the bar turns it off or on, and it stays so for whatever file shows.
      Its previews are the Icons view's, from Quick Look, asked for only near the part of the strip on screen, so a folder of thousands costs what a screen of it does;
      they are asked for as soon as the strip has its width, so they show the first time.
      **Up to 128 points, for now**, so as not to take on the pictures' questions now.
      At 128 points the Icons view's largest previews from Quick Look, 256 pixels, are as sharp as a Retina screen shows them, and nothing about the pictures changes;
      past it they were drawn larger than they were made, and looked soft ([the record](../records/filmstrip-pictures/README.md)).
      A size kept larger, by a pane, a tab view or a folder's view, is read as 128.
      A step moves the strip only when the file shown comes within two places of an edge, as far as keeps two beside it, gliding there (at once with Reduce Motion);
      a new list opens with the file shown in its middle.
      **It scrolls as Finder's Gallery strip does**: a sideways swipe or ⇧ and the wheel move it, and an up or down swipe moves it only by its sideways drift, as AppKit gives it, slowly and back and forth.
      Not built: turning up and down into sideways, as the Compact List does, as it would differ from Finder, and a scroll view that takes the wheel itself loses AppKit's responsive scrolling, which follows a swipe on a thread of its own while the main thread is busy.
      **It has a size and captions of its own**.
      Its top edge dragged sizes its places from 48 to 128 points, 64 at first, a point for a point dragged, drawn at each size as it goes, the status bar saying "Filmstrip: 96 pt" in place of the file's status as it goes and for a moment after, as a view's size shows while its slider moves;
      ⌘+ and ⌘− stay the file's zoom.
      Its captions are the name alone, below each place: None at first, One Line (cut in the middle as Finder cuts a name, the strip a line taller) or Two Lines (wrapped, the second cut in the middle as Finder does, the strip two lines taller), in a preview view's colors (the theme's text, light over grey or black) and a size smaller, a selected item's name on the accent's pill as a preview view's is, as the secondary color was too washed out.
      A name takes the place's width and most of the gaps beside it, the pill reaching 3 points past it, two selected side by side keeping their pills apart;
      a name has as much room under it as above it.
      View ▸ Captions ▸ Filmstrip, the status bar's options and the toolbar's view menu choose them in the Viewer view, under a Filmstrip heading after the Viewer's own captions, dimmed in the other views.
      Not built: names on top, white on a fade at the picture's foot, as on a strip's small places they can't be read.
      **The pane's, as the Viewer's other options are**: kept with its tab and at quit, taken by a pane opened from it, the app's as set last, and kept by a folder's view and a tab view on a line of their own, Filmstrip, its size (which can be typed) and its captions together, after the Viewer's Captions, a line of its own rather than sharing the Captions line, though the popover grows by a line.
      Every place shows its name on hover, whatever the captions show, as a name below or on top is often cut.
      **It runs along the bottom or down the right side**.
      On Right puts it down the Viewer's right side, under its bar and over the status bar, the file shown left of it: a wide pane's landscape picture keeps its height (8% larger at 64 points with no names, in one pane beside the folder tree on a 14-inch screen; 18% at 128 points with two lines; a portrait about 10% larger in any layout), and names under its places make each place's step down the strip longer rather than the strip wider.
      A narrower pane loses by it (a landscape picture 13% smaller with two panes, 8% with the Info panel open), so At Bottom stays the first, as Finder's Gallery has it, and each pane has its own.
      Not the left, where the folder tree is.
      On the right its left edge sizes it as its top edge does at the bottom, a point for a point dragged toward the picture;
      an up or down swipe scrolls it, as a sideways one scrolls it at the bottom;
      in full screen it shows as the pointer nears the right.
      ← and → step whichever side it is on: ↑ and ↓ stay the file's own movement (a picture zoomed, a PDF, text, a presentation's slides), which stepping files would have taken from them.
      Chosen under the Filmstrip heading of the status bar's options and the toolbar's view menu (At Bottom, On Right, after its names), in the Viewer's ⋯ menu after Filmstrip, and from the command palette (Filmstrip at Bottom, Filmstrip on Right): no menu bar item, as a side is no caption and the View menu has nothing else of the strip's.
      No key at first;
      Settings → Shortcuts can give them one.
      **The pane's**, as its size and captions are: part of its look, kept with its tab and at quit, taken by a pane opened from it, the app's as set last, and kept by a folder's view and a tab view on the Filmstrip line, under its size and names.
    - **Right-click menus in the Viewer are the list's**, reused rather than built again for the Viewer.
      **The strip** follows the list's rules in every layout: on a selected item, the menu is for the selection;
      on another, for that item, selected first;
      on its empty part, the list's background menu.
      **The large area** has the list's item menu for the item under the pointer: in one file, the selection's lead, so the menu is for the selection when the lead is selected with others, Compare's and several shown's too.
      Above it, the viewer's own items for what it shows: Compare's moves (Make Select over the candidate, Swap over either), Rotate Left and Right over a picture, with their keys.
      Left out is Open in Viewer, as the Viewer shows the items already;
      New Folder with Selection names its folder in the Rename dialog.
      **Over a selection in the file shown, one Copy leads the menu, named for what it copies**: Copy Selected Text over text being read, Markdown's Preview, an HTML page, a PDF, a Quick Look document or Live Text;
      Copy Selected Rows over a table's or a tree's rows;
      Copy Selected Area over Select Area's area, Zoom to Area after it.
      The list's Copy is named Copy File beside it, as Copy Text and Copy Image below it are the file's contents, and another plain Copy in that menu would confuse;
      Edit ▸ Copy and ⌘C keep the name Copy.
      None of the system's own items for a selection (Look Up, Translate, Search with Google, Speech, Share).
      Text being edited has Cut, Copy, Paste and Select All above the file's menu (none of the system's Look Up, Translate, Search with Google, Font, Spelling, Substitutions, Transformations, Speech, Share or Services), the file's own Cut and Copy named Cut File and Copy File beside them;
      a movie, an HTML or SVG Preview and a Quick Look preview have the list's menu in place of their own, the viewer taking the keyboard first.
      The zoom and the viewer's tools stay in the Picture menu and ⋯.
      Copy Image is Copy Contents, which names it so for a picture (⇧⌘C in the list), and the turns are R and ⇧R's;
      no command was added.
      Reveal in Folder switches to the view before, the item selected;
      Move to Trash goes on to the next file, as ⌘⌫ does, and isn't offered where ⌘⌫ wouldn't take it;
      Rename asks for the name in a dialog;
      Duplicate puts the copy beside the file.
      **The keys shown are those that would act there and then on the same items**, as the menu bar's: over the selection, Compare's and several shown's too, as the keys act on it;
      ⌘C beside Copy where it copies the files (a picture, several shown, a card, text being read with nothing selected in it), none where text, a PDF's selection or a field takes ⌘C;
      ⌘X beside Cut;
      R and ⇧R beside the turns;
      no ↩ beside Rename, as Return in the Viewer is the file's (File ▸ Rename shows F2 there).
      Paste into Folder shows no ⌘V, as ⌘V pastes into the folder on screen, not the one right-clicked.
    - **A RAW shows its embedded JPEG at once, then the RAW rendered in its place**.
      The camera's own JPEG is read by ImageIO without rendering the RAW;
      Core Image's RAW filter renders the RAW off the main thread, and the picture changes in place, its zoom and place kept.
      The bar's badge says which is shown, "Embedded JPEG" or "RAW", with a spinner while rendering;
      "RAW · Edits" or "RAW · Auto" where a switch below applied something, its tooltip naming whose edits.
      **The badge names whose edits in short words**, to keep the text there small: "RAW · Edits (LR)" for Lightroom's, "(ACR)" for Camera Raw's in Photoshop or Bridge, "(C1)" for Capture One's, the tooltip naming the app in full.
      Lightroom and Camera Raw save the same settings;
      which saved them is told by the app the XMP names as having written it (`xmp:CreatorTool`), Lightroom where it is one of Lightroom's, Camera Raw for the rest and where it names none.
      Not "XMP": that is where they are kept, not whose they are, and a DNG keeps them in itself.
      Settings: RAW Files, in the Picture menu: Embedded JPEG, Then RAW (at first), Embedded JPEG Only, or RAW Only;
      J shows the other for the picture shown, its item Embedded JPEG ticked while the embedded JPEG is shown, the next file going back to the setting.
      **What RAW files show and the two switches below are each pane's**, as the picture tools are: a pane that never chose starts with the app's, the last choice made in any pane;
      a choice is the pane's from then on and the app's, part by part;
      kept with the pane, its tab, at quit, taken by a pane opened from it, and by tab views and folder views that keep the Viewer's options, on their RAW Files line.
      That line is one pull-down holding the menu's five, ticked and dimmed as there, its title naming them all in short words, "JPEG, Then RAW · Edits, Auto", the Viewer's lines 220 pt wide so it fits whole and the lines' names fit beside them.
      - **Use Saved Edits renders a RAW with the edits Lightroom or Capture One saved for it**.
        Lightroom's, Camera Raw's and Bridge's develop settings (`crs:`) are read from the XMP sidecars beside it, or from a DNG itself;
        Capture One's from a session's settings file beside it, `CaptureOne/Settings…/name.cos`, from the folder of the latest version of Capture One that has one (each version writes a folder of its own and carries the settings over, so `Settings1690` is read before `Settings1680`; the folder's number is read as a version, 17.0 after 16.9).
        Capture One's adjustments are those the picture was given (`AL`) against where Capture One started (`DL`): a picture it only saw, given none, has no edits.
        Where both apps saved edits, Capture One's are applied, not those saved last by the files' dates, as an XMP sidecar's date moves with any metadata written to it, stars or tags by this app or another, so old Lightroom edits could win over newer Capture One ones;
        Lightroom's are applied where Capture One's settings hold no adjustments.
        Of Lightroom's found in more than one place (a sidecar by the picture's whole name and one by its name without its extension, a DNG's own), those saved last are applied.
        A sidecar that says it is another picture's (`photoshop:SidecarForExtension`, a JPEG's beside a RAW of its name) gives the RAW none of its edits, as it gives it none of its stars.
        Only Adobe's develop settings (`crs:`) are read from an XMP: other apps keep their edits elsewhere (DxO, ON1, RawTherapee in files of their own, Photos and Capture One catalogs in databases), and darktable's history in its sidecars isn't read.
        A Capture One catalog keeps its edits in its own database, which isn't read.
        What is applied is tone and color only: exposure, white balance (Lightroom's in kelvins and tint; Capture One's as the gains of its multipliers over those it started from), contrast, brightness, highlights, shadows, whites, blacks, levels, the point and parametric curves, texture and clarity, vibrance and saturation, HSL by band, color grading, black and white, Capture One's color balance, sharpening and noise reduction against each app's first values, and a vignette.
        Crops, straightening, turns, lens corrections, local adjustments and masks, healing, dehaze and grain are left out: geometry would change the picture's shape between its embedded JPEG and the RAW, and every overlay kept to the uncropped picture;
        dehaze costs too much at 100% for what it gives ([the previews' pipeline](../records/previews-pipeline.md)).
        macOS renders a RAW its own way, so the picture is an estimate of the app's, not the same: the camera profile or Capture One's base look isn't reproduced.
        The edits are read as the RAW is rendered, and its part at 100% and its whole are rendered with them.
        A sidecar beside it changing while it shows reads it again, as ever;
        Capture One's settings sit in a folder that isn't watched, so a RAW shown again from what is kept looks for its edits again once it has rested a moment, so stepping past reads nothing, off the main thread, and is rendered again where they changed, the picture kept drawn until then.
        Nothing of a sidecar's develop settings or of Capture One's files is read until Use Saved Edits asks for a RAW's edits, as it is rendered (the files read ahead too) or shown again.
      - **Auto-Adjust renders a RAW with no saved edits applied with Core Image's automatic adjustment**, worked out from the picture rendered at the screen's size (its faces' skin balanced, no red-eye fix), which is never shown plain, and applied the same way to its part at 100% and its whole, so zooming in shows the picture zoomed.
        Saved edits win: a picture with them is never auto-adjusted on top of them.
        What it costs is in [the previews' pipeline](../records/previews-pipeline.md).
      - **Both switches are off at first**: today's look and speed until someone turns one on.
        They stay ticked and are dimmed under Embedded JPEG Only, which renders no RAW;
        one J renders there is adjusted as they say.
        Each has a button for the bar in Show in Toolbar, under Picture Tools after Embedded JPEG, ticked at first so they are found, showing over every picture as Embedded JPEG's does, on while its switch is and dimmed where its menu item is: only with no picture drawn and under Embedded JPEG Only, as they are the pane's settings, not the file's, so one turned on over a JPEG is how the next RAW is rendered.
      - **With either on, the picture changes twice, never three times**: the embedded JPEG, then the adjusted RAW, never the RAW unadjusted between them.
        A switch turned while a RAW shows renders it again at once, the picture rendered before standing in, the badge's spinner turning, until the adjusted one comes;
        what is kept of a file is kept for each way it is asked for, so turning a switch back shows the earlier rendering at once, and two panes asking two ways each keep their own.
        The files ahead are asked for as the switches are now.
      A camera macOS doesn't know shows its embedded JPEG, read from the file's own structure where ImageIO refuses the file, the badge saying "Embedded JPEG · RAW unsupported", its tooltip saying why.
      A RAW that holds no embedded JPEG (a DNG saved without a preview) is rendered wherever its JPEG is asked for, under Embedded JPEG Only and for the files ahead and behind too, in the one turn RAWs are rendered in, its badge saying RAW and its spinner turning until it comes.
    - **Pictures are made off the main thread at the screen's size, and the files on either side ahead**, speed coming first.
      A picture is decoded no larger than it shows fitted to the screen the viewer is on.
      **Settings → General ▸ "Use more memory, disk and processor for speed": Standard or More**, for stepping fast;
      it also reads the Previews view's previews further ahead and keeps them in memory and on disk ("Previews" above).
      The files ahead in the direction the last step went and behind it are made ready, nearest first, each with its embedded JPEG, or its picture for one that isn't a RAW: Standard makes three ahead and one behind, More six ahead and two behind;
      each renders the RAW of every file ahead, so → lands on a RAW rendered while the steps don't outrun it, and More also keeps the part made at its own pixels of the file before, so ← back and Z show it at once.
      **With More, the picture shown is made whole fitted too**: once it has rested half a second, so Z shows 100% at once.
      **A RAW landed on by a fast step is rendered at the screen's size only until it has rested**: a step that comes less than half a second after the one before has its RAW, where the files ahead hadn't rendered it, rendered at the screen's size alone, so a step past it isn't held up by the heavier rendering;
      once it rests, its whole is made.
      A RAW landed on at rest, and the first one shown, is rendered whole with its picture at once.
      The file just left keeps its whole as it kept its part, stepped back to as well as away from.
      Pictures shown together never are made whole.
      A whole is shared by every picture showing its file, counted once: Compare's after Make Select or Swap, another pane's on the same file.
      A step shows a picture after a picture without waiting for the file to be read, and holding → doesn't begin a decoding for each file stepped past;
      work begun for a file stepped past runs to its end and is kept, so a step back finds it.
      Zoomed past the size it was made at, **the picture is made whole at its own pixels where its rules allow, so a pan and any zoom up to that need nothing more**: the rules weigh its pixels against the Mac's memory, and where no whole is made the part shown is made at the share of its pixels the screen shows.
      **What is on screen is outside the pictures' memory**: the whole or the part of each picture shown takes all it needs and pushes nothing out, so looking at a large picture never empties the pictures made ahead;
      when macOS says memory is very short it is let go, the part shown made in its place.
      A whole is drawn over the picture once the view is still (zoomed in, once the zoom and the place have rested a moment, at once where they have, or on landing on a file that kept its whole; fitted with More, after the rest a step takes), never on the frames of a zoom or a pan;
      once drawn it stays, fitted too, so the next zoom shows it at once.
      An area of the picture stays drawn until its whole takes its place in one frame.
      How pictures are decoded, the sizes, the memory they are kept in and the measurements behind them are in [the previews' pipeline](../records/previews-pipeline.md).
      An animation (a GIF) plays;
      a kind ImageIO can't read is Quick Look's.
    - **Compare (C)**: the picture shown stays on the left as the select, and the next picture shows on the right as the candidate;
      it is a layout of the selection ("The Viewer shows the selection"), the candidate its lead.
      → and ← step the candidate, past the select, through the selected pictures where three or more are selected, else through the folder's, the selection following, so the tag keys and Move to Trash act on it.
      Zoom, place and rotation move together, by the share of each picture, so the same part of two pictures of other sizes shows.
      Esc or C ends it, the selection kept, and the Viewer shows it, the two together;
      another item the selection moves to ends it too, the Viewer showing the selection as it is then.
      The bottom bar tells of the candidate, its pixels, its zoom and its size, and the bar's zoom its zoom, as the bar above names it and shows its tags.
      Each half's caption is at its top left;
      where a half is too narrow for it beside the histogram, the histogram goes under it, as it goes under the navigator in any pane too narrow for both.
      **Make Select (S) and Swap (⇧S)**, Lightroom's moves: Make Select makes the candidate the select and the picture after it the candidate, passing over the old select, which leaves Compare;
      with no picture after the candidate, S stops quietly, as → does at the last, the two left as they are, its button and menu items dimmed, and ⇧S makes the last the select.
      Swap changes the two round.
      The candidate leads the selection, and stepping among the folder's pictures the selection is the two;
      the turn, zoom and place go on as they were shown, the pictures each was made as taken again, nothing read twice.
      In the Picture menu after Compare, dimmed outside it;
      a right-click in Compare has Make Select over the candidate and Swap over either, with their keys, above the file's items.
    - **Rotate for viewing (R, ⇧R)**: the picture turns on screen only, a quarter at a time, while the viewer shows it;
      nothing is written, and the next picture opens upright.
    - **HDR as HDR**: a picture with a gain map, and a ProRAW, are made with the light above white they hold and drawn with the display's extra brightness where the display has it (Core Animation's high dynamic range);
      on another display, and for any other picture, within the standard range.
      A picture made without the light above white it holds is made again with it, the one made shown meanwhile, when its window goes to a display that shows it or the displays' settings change, and when it is stepped onto after being made ahead without it.
      One made with it stays so on a display without, which draws it within its own range, as a picture made for a larger screen does for a smaller, as making it again each way made it again without end for two windows on displays of each kind showing one photo;
      it costs twice the memory of the plainer picture while kept.
      One that holds no light above white is the same on either, and made once.
      macOS brings the display's extra brightness up over a moment once HDR is on screen, and down again once it goes, so such a photo brightens as it opens, each time, most visibly in the dark theme: the system's, kept (the owner, 2026-12-14, "Leave it"); the picture drawn is the one made, not made again.
      **Settings → Previews ▸ Show HDR photos in HDR** (under Viewer, below Use actual screen pixels for zoom; on at first; one value for the whole app, not a pane's, as whether HDR is wanted depends on the person and the display, not on a folder) turns it off: off, every picture is made within the standard range, whatever the display.
      Turned off, every picture the viewer keeps is let go (in memory only), as one made with the light would otherwise do for one asked for without; turned on, nothing is, as a picture made without the light is made again with it as it is asked for on a display that shows it.
      Either way, the picture on screen stays as it is until another file shows (the owner: "it is ok to keep the photo being displayed as is and until the user moves to the next photo"), and is made the new way when it is shown again.
      Zoomed in before then, its whole is made the new way and takes its place.
      **The bar's badge says HDR for a picture that holds it**, after a RAW's part where it has one (`RAW · HDR`, `RAW · Edits (LR) · HDR`): `HDR` drawn with the light above white;
      `HDR · Off` drawn without it as the setting was off when it was made (its tooltip saying so), which it says until another file shows, the setting turned on again or not;
      and `HDR` on a display that can't show it, however it was made and whatever the setting, its tooltip saying the display shows it in standard range, the bar following the window to another display.
      A RAW's embedded JPEG, which holds none, says only `Embedded JPEG`.
      **The badge, its RAW part and its HDR part, is the picture's the bar names**: the candidate's in Compare (where it was the select's, so a plain candidate beside an HDR select said HDR), the lead's with several shown.
      In a bar too narrow for it the badge is left out, as it is for a RAW: "HDR · Off" goes sooner than "HDR".
      With two panes or windows on the same photo, the photo made again for one (stepped away from and back to after the setting changed) is drawn in the other too, as it is the same file's. The status bar doesn't say HDR (the owner, 2026-12-14, "Let's just do badge and info panel. not status").
    - **Full screen is the system's (⌃⌘F)**: with a picture shown in a pane alone, the viewer's bar and the filmstrip hide until the pointer nears the top or the foot (the right, for a strip there), and the window's toolbar hides with the menu bar, as the system hides them;
      the keys work as ever.
      With two panes a picture doesn't hide the window's toolbar.
    - **The background behind pictures** is the Viewer's own, the pane's or its folder's view's (View ▸ Background Behind Pictures: Window, Neutral Gray, Black; "The Viewer has its own background behind pictures and sidecar choice"), however it came.
      Neutral gray is 18% of white's light, the photographer's middle gray, which sRGB writes as 46%, the same in light and dark.
      **The bars are dark over Neutral Gray and Black**, as white bars framed the picture in glare in the light theme: while a picture, or the card of a file without one, shows on gray or black, the viewer's bar, its filmstrip and find bar, and the pane's status bar under it take the dark look, as the card does;
      over Window, and over text, a PDF or a document, the theme's.
      A picture in full screen has them dark whatever the background.
    - **⌘⌫ moves the selection to the Trash and goes on to the next file**, on the selection, Compare's and several shown's too;
      the last file goes and the one before it shows.
      Undo brings it back.
      Edits not saved are asked about first.
    - **The next file of a kind opens at the zoom the one before was given (a number, or Fit)**: stepping through a folder of PDFs, pictures or documents, with Next Item or a viewer following the list, keeps a chosen scale (⌘+, ⌘−, a pinch, ⌘0, or a preset / ⌃Z to a percentage), each kind its own;
      going back to Fit (⌘9, Z, or the second press of any preset or ⌃Z) clears the kept scale so the next file opens as its kind opens (for pictures, a large picture shrunk to fit and a small picture at its real size — never carrying an enlarged Fit to the next picture).
      A viewer opened anew starts as a file opens.
      **A picture zoomed in opens on the same part as the one before**, so two similar pictures can be compared quickly around the same area: the middle of what showed, as a share of the picture's width and height, upright (a point of a picture shown turned is taken back to where it is on the picture upright, as the next one opens upright), as near as the new picture's edges allow;
      a picture of another size or shape shows the same part of the scene, as Compare lines two pictures up.
      Fitted, or as it opened, the next opens whole;
      the zoom itself is kept as a scale, not a share.
    - **⌘F finds in what the viewer shows, in its own bar**: a PDF, Markdown's Preview (where the system's find bar would leave for the source), and a document Quick Look shows: a Word document, a spreadsheet, a web archive, OpenDocument text, RTF and RTFD.
      Every match is marked, without regard to case or accents, Return and Shift-Return go to the next and the one before, and Done or Esc closes it;
      it stays open, and looks again, from one file to the next.
      The source has the system's find bar, with Replace while editing.
      A document Quick Look shows in a web view is found in by the app's own script, in its page and in the frames in it, a spreadsheet's sheet coming in a frame of its own;
      it marks the matches with the page's highlights and leaves the text as it is.
      A match doesn't run from one paragraph to the next, and a spreadsheet is found in on the sheet shown.
      Quick Look shows Keynote, Pages and Numbers documents as pictures, and draws a PowerPoint presentation's slides itself, so these have no find.
    - **⌘C copies what is selected in the file shown, and the file where nothing is**, as it copies a picture's area: text in the source, Markdown's Preview, an HTML page, a PDF, a Quick Look document or Live Text, and a table's or a tree's rows.
      Select All selects inside the file shown ("⌘A selects what is in front").
    - **The text of a Word document or HTML can be selected, as a PDF's can**.
      Quick Look shows them in a web view it gives a style sheet of its own, which turns selecting off and keeps the arrow pointer;
      the viewer takes that style sheet out as each loads, so the pointer is the I-beam over text.
      Finder's Quick Look keeps it off.
      A presentation's slides are pictures Quick Look draws, with no text to select.
      **A spreadsheet is shown to look at, its text not selectable, as a Keynote document's slides are**: Quick Look's style sheet stays, ⌘C copies the file, Select All beeps, and the right-click is the file's menu;
      find still marks its matches.
      Its sheet comes in a frame loaded before the app's script can be put in it, so whether cells were selected couldn't be told, and ⌘C couldn't choose between them and the file.
    - **Go ▸ Go to Page… (⌥⌘G)** asks for a page of a PDF, or a slide of a presentation, by its number;
      one the file doesn't have is refused under the field.
      The bottom bar says "Page 3 of 12", or "Slide 3 of 40", as the page changes.
    - **Keynote's slides and Pages' pages step as a presentation's do**.
      Quick Look shows them as pictures one below another in a web view;
      the viewer reads them as pages, so ↑ and ↓ step a slide or a page, Go to Page goes to one, and the bottom bar says "Slide 2 of 3" or "Page 2 of 3" as the page scrolls.
    - **RTF is shown as the document it is, by Quick Look**, not as its markup: the system calls it text, but its text is RTF's codes.
      Edit in Text Editor opens it in the app that edits it.
      RTF, RTFD and OpenDocument text stay Quick Look's, their text not selectable.
    - **A movie or a sound plays in the pane, with AVKit's player**, paused as it opens: Space plays and pauses, and ⌥→ and ⌥← go five seconds forward and back.
      It stops when the viewer shows another file or leaves the window, so nothing plays out of sight.
      Muted with its controls, the next movie or sound opens muted too, past pictures between them, and sound turned back on carries the same way, so a camera's clips aren't unmuted one after another.
      Leaving the Viewer forgets it (the pane keeps its viewer for its next Viewer view, so putting it away unmutes it), so it is no setting.
      A kind the system can't play (an AVI, an MKV) is Quick Look's.
    - **Space is the file's while it has the keyboard**: it scrolls a PDF, a document or a picture and plays a movie, never the selection's Open in Viewer or Quick Look.
    - **What Quick Look's preview answers to beyond its headers is used, asked first**: the part of the preview it gives the keyboard to, its pages and the moment it has loaded, the calls Finder's own Quick Look uses.
      Each is asked whether it is there before it is called, so a macOS without one shows the preview without what it gave.
      Not built: Quick Look's own setting to give the keyboard on as it loads, as it takes the keyboard from the other pane, whose selection a Viewer view following it shows.
  - **Space opens the selected file in the viewer**: it chooses the Viewer view, as ⌘6 does;
    ⌘Y is Quick Look, which shows the selection in the Viewer as in a list, Space staying the file's there.
    The viewer shows what Quick Look shows and more (it draws a Word document, a presentation or a movie the system can't play with Quick Look's own preview), with the keyboard, the page keys and zoom;
    Quick Look isn't its fallback on folders: the Viewer shows them as it shows any selection, and nothing selected says so.
    Several items selected: below.
    Settings → Shortcuts can give Space back to Quick Look, and no other command can have it.
  - **Several items selected show together**, as in "The Viewer shows the selection" above.
    Space, Return and a double-click set to Show in Viewer, on one of several selected items, show the selection in the Viewer view, together, the item they were on leading (for a double-click, the one double-clicked);
    → and ← move the lead through every item selected, page by page, and stop at the ends;
    the bar says "3 of 12 selected" in place of "3 of 400", and the strip shows the whole folder, the selection ringed.
    The commands act on the selection, as in a list: the tag keys and ⌘⌫ on all of it ("Commands act on the selection").
    **⌘C over a picture copies the file, as ⌘X cuts it**, so the two act on the same thing, and the clipboard's Add commands take the file too;
    Copy Image (⇧⌘C) copies its pixels.
    Text, a PDF or a movie with a selection of its own copies that.
  - **Highlighting is the app's own lexer**, a line at a time with a state carried between lines;
    no dependency.
    **A line longer than 20,000 UTF-16 units (its line break, a CR of CRLF included, not counted) is shown without colors**, the state going through it as it came in, as VS Code does past 20,000 characters: a minified file's one line of megabytes was lexed and colored whole at every look and every key, two seconds a key, and no line written by hand is that long.
    A character outside the Basic Multilingual Plane (most emoji) is two units, so a line of 10,001 such characters is past it.
    Typing in such a line costs the coloring next to nothing: the line breaks an edit makes are found by the text's own search, as the paragraph AppKit says an edit is in is all of the line.
    The editing rules don't lex it either, for the block an opener at its end would start: Return in it keeps its indent and never goes deeper, and a closing bracket typed on the line after it stays where it is typed; a list in it goes on as in any line.
  - **Code inside other text is colored as its own language**: a `<script>` as JavaScript and a `<style>` as CSS, or as their `lang` or `type` names (`lang="ts"`, `type="application/ld+json"`), in HTML, Vue and Svelte;
    a Markdown fence, a reST code block, an AsciiDoc `[source,…]` block, an Org `#+BEGIN_SRC` block and a Typst raw block as the language they name.
    Only one level: code inside that code is its text.
    A script ends at its first `</script`, in a string or not, as in a browser.
  - **A file's language is found by its whole name, its extension, then its `#!` line;
    a name with no extension goes by its `#!` line first**, so a script called `build` stays a script while a `BUILD` file is Bazel's.
    The `#!` line is read past `env`, its options and a runner to the program it runs (`env -S uv run --script` is Python).
  - **Markdown's Preview shows the pictures on the disk, never one on the web**.
    A relative path is read from the file's folder;
    the picture is drawn at its pixels as points, as a browser shows it, shrunk to fit the pane and never enlarged.
    An HTML `<img>`, as READMEs write one to size or center a picture, is drawn the same way at its `width` and `height`, centered by `align="center"`, with the tags around it left out.
    A picture that starts a list item has the bullet at its top.
    One on the web shows as its description: fetching it tells whoever serves it that the file was read (a tracking pixel), and the viewer reads nothing from the network.
    The text shows first and the pictures once they are read, the Preview keeping its place, so a file of a hundred photos never shows nothing for seconds;
    they are read again when the file changes on disk, those shown staying until then.
    The pictures of one file are drawn at a limited size and a limited total, so a file of many photos can't take gigabytes;
    one past that is told by its size in pixels and not drawn ([the previews' pipeline](../records/previews-pipeline.md) has the limits).
    A picture that is a symbolic link is read as its original.
  - **HTML, SVG, CSV and JSON have a Preview, as Markdown does**.
    Which files have one is the text's language and its name: HTML named `.html`, `.htm`, `.xhtml` or `.shtml`, not a template (Vue, Svelte, Handlebars, Jinja), which is no page a browser shows;
    XML named `.svg`;
    CSV, TSV and the other separated values;
    JSON in every name the JSON language has, JSON Lines (`.jsonl`, `.ndjson`) as a list of its lines.
    A language chosen by hand goes by the same rule.
    Each is made from the text as typed, so Esc from Edit shows the edits before they are saved, as Markdown's does.
    - **An HTML page reads nothing from the network and runs none of its scripts**, for the reason Markdown's Preview fetches no picture: a picture or a style sheet on the web would tell whoever serves it that the file was read.
      The page is shown by a web view, the system's WebKit, given the page by the app: the text from the viewer, and what it names beside it (style sheets, pictures, fonts, frames) from the disk, at most 64 MB each.
      A rule list blocks every other load, and each page says so again in its content security policy with DNS prefetching off;
      with a server on this Mac, no request reached it, pictures, style sheets, frames, fonts, prefetches and preconnects alike.
      The page's scripts are off (WebKit's own switch), which the app's find still runs beside.
      Nothing is kept between pages: no cookies, storage or cache.
      A link clicked is followed as in Markdown's Preview (a file in the app, a web page in its browser, a place in the page in the page);
      nothing else leaves the page: a form, a page sending itself elsewhere, a force click's preview.
      What a page names is read from anywhere on the disk, as a browser reads a page opened from the disk: nothing read leaves the page.
      The text's size zooms the page, as it sizes Markdown's.
    - **An SVG drawing is shown as a picture**, in the app's page around it, as a browser shows one in a page: fitted to the room, enlarged too, as a drawing loses nothing by it, on the background behind pictures;
      zoomed by the zoom commands as a picture is, from a tenth of its fitted size, to its own size (its `width` and `height`, or its `viewBox`), and back to fit;
      the middle of the room stays where it was.
      As a picture it loads nothing beside it.
      No find: its text is a picture's.
    - **A CSV or TSV file is a table**, its first row the columns' titles, as GitHub shows one;
      each row has its number in a column of its own, in the color of line numbers, and a column whose values are mostly numbers is aligned right.
      The separator is the name's (a tab for `.tsv`), else the one a file's first lines hold most of among a comma, a tab, a semicolon (a spreadsheet's CSV where the comma is the decimal mark) and a bar.
      A field's line breaks show as spaces.
      Copy copies the rows selected as tab-separated text.
      The columns' titles are drawn on the theme's background over the table, not as the system's see-through header inside its scroll view, which shows the rows through it and fades them below it;
      the JSON tree's the same.
      The first row is always the titles, the rest data in the file's order;
      ⌥→ and ⌥← scroll the table a column sideways.
      Not built, to keep the table simple: telling whether the first row is titles, sorting by a column, Edit opening the source at a row.
    - **JSON is a tree in the file's order**: the app's own reader keeps an object's names in the order written, as the system's doesn't, and reads what JSONC and JSON5 add (comments, a comma after the last item, single quotes, names without quotes);
      nested more than 256 deep is an error.
      A file of up to a thousand values opens whole;
      a larger one with its first level open.
      ⌥→ and ⌥← open and close the items selected, as ← and → are the viewer's next and previous file in Read;
      ⌘→ and ⌘← are Back and Forward.
      Copy copies a value as JSON, a string as its text;
      several rows as JSON with their names, a row within one also selected left out, as its JSON holds it, wrapped in the braces or the brackets of the object or the array they are all in so they read as JSON again, and from different ones one after another, a comma between them.
      JSON that can't be read says the line and column where it goes wrong, in place of the tree.
    - **They take the keys of text in Read**: Return is Edit in the source, Space a page, Esc and Tab the viewer's;
      the app's page and half-page keys (⌃D, ⌃U, Page Up, Page Down) and Home and End move a row selected, alone, as in the file list, the rows moving as far where it lands out of view, so it keeps its place on screen;
      with none selected they move the rows, as text being read, and Space and ⇧Space always do;
      find finds in the page, the table's cells or the tree's names and values, off the main thread for a table or a tree.
    - **Each view is made the first time a file needs it, and kept**: the web view has a process of its own once made;
      what a file showed is let go when another file is shown.
      A table and a tree are read off the main thread, the source a click away meanwhile.
  - **Markdown's Preview is made off the main thread**, so the window never waits on a long file's parse when a file is shown, a picture lands or the theme or size changes ([the previews' pipeline](../records/previews-pipeline.md) has the timings).
    Made again from the same file (its pictures read, its theme or size changed, edits let go or read back), the Preview it showed stays until the new one replaces it, never empty.
    The Viewer view coming up on a Markdown file shown as its Preview waits for the Preview as it waits for a picture ("It comes up in one go"): it is made while the view before stays, and comes up drawn, the viewer showing that one rather than making it again;
    past the wait it comes up, and the Preview shows once made.
    Stepped to from another file's Preview, that one shows while the next is made, for as long as that wait at most, then nothing, so another file's Preview never stays over it.
    A Preview made for text asked for before another is let go;
    the find bar finds in the one made.
  - **A link in Markdown's Preview opens what it names, in the app where it can**.
    A relative path is read from the file's folder, as a picture's is.
    `#name` goes to that heading of the file, by the name GitHub gives it (its text in lowercase, spaces as hyphens, punctuation left out; a second heading of the same text `-1`), with no step of Back;
    one the file doesn't have beeps.
    **A file in the same folder is selected**, and shown at the heading the link names, if any;
    Back stays a folder step, and the selection is how to go back.
    A file in another folder opens its folder first, a step of Back, the pane staying in the Viewer view there, and is selected.
    A Viewer view following the other pane stops following it.
    A folder opens in the pane as a step of Back, and a package (an app, a bundle) is selected in its folder, never opened or launched.
    One that isn't there says so in an alert, and so does one the folder doesn't show, hidden or a sidecar folded into its picture.
    A web page or an email address opens in the app the system has for it, which is a click's choice, not the viewer reading the network.
    **A link of any other kind is asked about first** ("Open This Link in “System Settings”?", the link under it, Cancel the default), as it has another app do something (`x-apple-systempreferences:`, `ssh://`, an app's own), which a file from anywhere could otherwise have it do with a click; one no app opens beeps.
    A file with edits not saved is asked about first.

## Quick Look and drawing

- **Quick Look is ⌘Y**, as in Finder;
  Space, Finder's other key for it, shows the selection in the Viewer view (above).
  The File menu, Help and the toolbar's tooltip name ⌘Y;
  Open in Viewer's item shows Space, which the window handles, as Rename's shows F2.
  Quick Look's button is Finder's eye, and no other button shows an eye.
- **The Info panel shows the file's own picture**.
  Where Quick Look has a preview (a photo, a PDF's first page) the panel's large icon is that preview, in its own proportions;
  the icon shows until it comes, and stays for a file with none, for folders and for several items.
  It is read for the one item shown, from the Icons view's store.
  The List's rows keep the icon.
- **The Info panel shows all an item has, in sections that keep their places** (from the page "Browsey Info Proposals").
  General (Kind; in one place, Opens with for a file, Contains for a folder, Original for a link or an alias; Size, with its size on disk where there is room and its exact bytes in its tooltip and its Copy, an alias's own; Tags; Where), Dates (Created, Modified, Last opened, Added; a disk's only Created and Modified), a section for what the item is (Image, Movie, Sound, Document, Text, Application, Volume or Disk Image), Sharing & Permissions (Owner and Group, each who it is and what it may do on one line; Everyone; Mode as `644 · rw-r--r--`; Locked, Hidden and a hidden extension when set), Downloaded for a file that says where it came from, and More (the path, its type, iCloud, its Disk, its file ID and links, its extended attributes, Finder's comments).
  Original takes the second row of a link or an alias, where a file has Opens with and a folder Contains, so every item but a disk has the same five rows in General in the same places, and Size, Tags and Where never move up a row from a file to an alias;
  a link or an alias has no Opens with, as Finder's Get Info has none for an alias, the Open button and Open With having the app.
  An alias's Size is its own, as Finder's.
  More names the disk Disk, as Volume is the word of the disk's own section and its Kind.
  Attributes are named in words where macOS or Finder keeps them (Quarantined, Downloaded from, Download date, Tags, Finder comment, Finder info, Resource fork, Last opened date, Text encoding, App access, Protected by macOS, Code signature once for all its parts), any other by its own name, and com.apple.provenance, which macOS puts on nearly every file, is left out;
  their own names are the row's tooltip, as the raw names are noise for most files.
  The item's own section comes right after Dates, before Sharing & Permissions, for every kind, as what a picture is, its camera and exposure, is what is looked for first in a folder of photos.
  General and Dates keep their rows from item to item, a dash where a value isn't known or read yet, so moving from item to item moves nothing there;
  the section of what a file is comes from its name, so it is there, with its dashes, before anything is read, and has the same rows for every file of its kind, but for a picture's EXIF.
  - **Image is Dimensions and Color for every picture, then what its EXIF says, each row only where the picture has it** (from the plan "The Previews view and the viewer for pictures"): HDR (`Gain map`, or `ProRAW` for an Apple camera's RAW, as the viewer renders it with its HDR; read from the file's list of its auxiliary pictures where ImageIO gives one, without decoding the gain map), Camera, Lens, Focal Length (`50 mm (75 mm equivalent)`, the 35 mm equivalent where the file gives one that differs), Exposure (`1/250 s · f/8 · ISO 200`), Compensation (in thirds and halves, `−2/3 EV`; none at 0 EV, which most cameras write on every picture), Mode (the exposure program), Metering, White Balance (`Manual (Daylight)`), Flash (`Fired, auto, red-eye reduction`, `Off`), Taken (the camera's clock, as Date Taken reads it, with the offset it wrote after it where there is room: `Nov 24, 2026, 9:12 AM (UTC+3)`), Location, and Previews, what the file holds besides its picture: `Embedded JPEG 8192 × 5464 · RAW` for a camera RAW, `Thumbnail 160 × 120` for a JPEG or a HEIC with one of its own.
    The EXIF rows come in with the rest of the picture's details, in the panel's one change, so a picture without EXIF (a screenshot) has no rows of dashes.
    There is no Resolution (its dpi): it says nothing of a photo, and All Metadata… has it.
    All of it is read from the picture's header by ImageIO, off the main thread, for the one item shown, a RAW's (CR2, CR3, NEF, ARW, RAF, DNG…) too, the size of its embedded JPEG and of a JPEG's or a HEIC's thumbnail without decoding the picture ([the previews' pipeline](../records/previews-pipeline.md) says how).
    A picture kept only in the cloud has what Spotlight says of it.
  - **All Metadata… ends Image**: the system's small push button, as Edit… is, at the section's end where the values end, for a picture whose header ImageIO read (never one kept only in the cloud, which reading would download).
    It opens a popover beside the panel, read when it opens, of every field ImageIO reads of the picture, grouped by where the file keeps it (Image, the plain values, then EXIF, EXIF Aux, TIFF, GPS, IPTC, DNG, then any other A to Z), A to Z within each, its name in words (ImageIO's own its tooltip) and its value as people read it: an exposure, an aperture, a focal length and a compensation as the rows say them, a mode in words, a date as the app writes one with its seconds, a version with dots, a list joined with commas.
    A maker's own notes (`{MakerCanon}`, `{MakerApple}`) are left out: their fields are the maker's, mostly numbers no one can read.
    **The picture's XMP follows, by namespace** (`docs/plans/photo-culling.md`): a group for each namespace of its own XMP ("XMP · Dublin Core"), then of each XMP sidecar ("IMG_0138.xmp · Camera Raw");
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
    ⌘C copies the fields selected and ⌘A selects them all, as in a text.
    It is not a command of the menus or the palette, as Edit… isn't: it acts on what the panel shows.
  A click on a section's title folds it;
  what is folded stays folded for every item and every window, and from one launch to the next, a preference (`infoFoldedSections`);
  More is folded until it is first opened.
  Every section folds, and says so with a chevron at the right end of its title.
  The titles are in the text's own color and weight 600 at the rows' size, with a rule between one section and the next and none between the rows, as small grey titles with a chevron at their left and a rule under every row look amateurish.
  Owner and Group are one line each, `demo (you) · Read & Write`, which shortens to the room it has: `demo (you) · rw`, then the name cut short at its end, `de… (you) · rw`;
  its tooltip and its Copy have the whole of it, as the name on a second line would make the rows twice as tall as they need be.
  There is no You can row.
  Where is the folder it is in, as text on one line cut at its start so the folder it is in stays, with a small button that copies the item's path;
  no other row has a copy button.
  It is not a link, as a click that opened the folder would move the panel to it and leave the list where it was, and More has no Path of its own, which would say the same.
  A right-click anywhere gives a Copy: a row's title or value copies its value whole, a dash too, Opens with the app's name;
  the name and the line under it theirs;
  a section's title its rows, a "Label: value" line each.
  Plain text is selectable;
  a right-click on a value selects the whole of it, whichever word it lands on, and gives the system's text menu, whose Copy copies it, every value alike, where the system's own right-click selects the word under the pointer, all of a one-word value and part of a longer one.
  That menu's Copy copies the row's value whole, as a right-click on its title does, where what shows was shortened to fit: Size with its bytes, an owner's access in words.
  Where keeps the system's right-click, which selects in it.
  Its text is drawn by the system's own text field, so selecting it doesn't move it, as text drawn by the app's own text box moves by up to 1.5 pt when the selection's editor lays the letters out a little wider or narrower.
  Values are one line each, their whole text in their tooltip and there to select, so no row grows as its value comes in;
  the tags, the attributes and the comments take their lines.
  The name under the icon is one line too, cut short at its end, the whole of it in its tooltip, to select and in its Copy, so nothing under it moves from item to item.
  A list in More (Attributes, Comments) takes a line for each item however short they are, and is as wide as its longest line, so the room beside it gives the row's Copy as beside any value.
  What would be a second line goes first where a value doesn't fit: Size `18 KB (20 KB on disk)`, then `18 KB`;
  Dimensions `4032 × 3024 (12.2 MP)`, then `4032 × 3024`;
  Color `Display P3 · 8-bit, alpha`, then `Display P3 · 8-bit`, then `Display P3`;
  Focal Length with its equivalent, then the length;
  White Balance with its light, then the balance;
  a RAW's Previews, `Embedded JPEG 8192 × 5464 · RAW`, then `JPEG 8192 × 5464 · RAW`;
  Available with what is purgeable, then the space;
  From the site, the whole address in its tooltip and its Copy.
  A disk's Sharing & Permissions has no Edit…: it says whether the disk respects ownership, and only where it does Owner, Group and Everyone, as the startup disk is the system's, owned by root on a disk that can only be read, where Edit… would lead to a popover that changes nothing and looks dangerous, and a disk that ignores ownership gives its owner and mode no say.
  Its Ownership row is there, not in Volume.
  A disk's Kind is Volume in the panel, where its listing calls it a folder.
  A disk image (a .dmg, .sparseimage, .sparsebundle, .iso and the rest DiskImageMounter opens) has Disk Image: Format (`Compressed (LZFSE)`, `Read-only`, `Read/write`, `DVD/CD master`, `Sparse`, `Sparse bundle`), File system (as Disk Utility names it, each one once, in the order of the partitions, the EFI System Partition left out), Capacity (what it holds once mounted) and Encrypted.
  They are read from the image's own bytes, never by attaching it or asking hdiutil or diskutil, as hdiutil's imageinfo takes 30 to 400 ms, is deprecated, names no file system for ExFAT or UDF, fails on an ISO with UDF and waits for a password on an encrypted image, and diskutil can't read a sparse image.
  What is read: UDIF stored as it is or compressed with zlib, bzip2, LZFSE or LZMA, sparse images and bundles, raw images;
  GPT, Apple and MBR partition maps with 512-byte sectors;
  APFS, Mac OS Extended (journaled, case-sensitive), ExFAT, MS-DOS (FAT12, 16, 32), NTFS, ISO 9660 and UDF.
  Anything else is a dash, never a guess: an encrypted image says only that it is, ADC compression and split images say no file system, and raw bytes in which no disk is recognized say nothing.
  A link to an image says what the image it leads to holds, as a link to a picture says the picture's size;
  a folder named as an image file ("Backups.img") is a folder, with no Disk Image, as only a sparse bundle is an image kept in one.
  The images are often downloads, so nothing in one is trusted: every offset is checked against the file, a place in one that is past any disk isn't followed, only plain files are read, so a pipe where a sparse bundle keeps a file isn't waited for, and no plist or chunk over 16 MB is read.
  No Mounted row, which would need hdiutil, and no Signed by.
  The panel has no quick actions: what they would do is in the menus, the right-click menus and the toolbar.
  - **It changes once, whole, and in place**.
    Another item is read at once, and the panel keeps the item it shows until its quick answers are in (its properties, its details, its apps, its tags), then shows it in one change: 20 to 40 ms on a local disk.
    Past 100 ms (`InfoMetrics.holdGrace`, under the tenth of a second within which a change still reads as immediate) it shows it with what the list knows of it and a dash for the rest, and each answer fills its value where it is;
    the 100 ms run from the first change not yet shown, so an arrow key held down shows an item every tenth of a second at least.
    While it keeps the item before, what its buttons and links act on is that item: Tags… and Edit… stay with it, and Open, Open With and the size controls do nothing for that moment.
    Answers that come within a frame of each other are shown in one change, and the panel is built anew only when its rows are others.
    The apps a kind of file opens with are kept by its extension, so the next file of a kind shows them at once while macOS is asked again, and Opens with never empties from one PDF to the next.
    A folder read again waits 80 ms before it is read.
    The hero's icon and picture load only for another item, the Open button's app icon only for another app, and its title keeps the icon's room while the icon comes.
  - **What is read for it is read in the background, after the item settles.**
    Most of it comes from the file system's attributes.
    A picture's header, a PDF's pages and a movie's or a sound's tracks are read from the file itself, which costs less than asking Spotlight (a millisecond or less against three to six) and needs no index;
    Spotlight is asked for a file kept only in iCloud, which reading would download, and for what only it reads (a Word or Pages document).
    A disk's name and format are kept for each disk while the app runs, as asking for them took 6 ms an item;
    the lines of a text file are counted only for one on disk under 10 MB, once for the file as it is: a folder read again asks for its item's details again, and a file that hasn't changed (its file ID, size and time) isn't read whole a second time, so five changes in the folder don't read a 10 MB log five times, while one that couldn't be read is asked again.
    An app's version and the rest of its Info.plist are read from the file each time, not through `Bundle`, which answers what it read first for as long as the app runs, so an app updated meanwhile would show its version of before.
    Who signed an app and whether Apple notarized it is a code check without going online, read after the rest with a dash until it comes, as it costs a few ms, up to a few hundred for a large app.
  - **Several items show only what fits.**
    Kinds (each kind with how many, the most first), Contains with folders among them, Size, Tags, Where (their folder, or "Several folders");
    Created and Modified as one range each;
    Mode (each with how many).
    A value that grows with the items is on one line, or says how many there are where it doesn't fit ("3 kinds", "3 modes").
    All of it comes from the window's listing;
    nothing more is read for several items.
- **Permissions are changed from the Info panel**.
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
- **There is no Info Row**, a strip under the list with the item's icon, name, kind, the one fact of its kind and when it changed, as its value is small.
  Almost all it would say is said elsewhere: its name and icon by the list, its kind and when it changed by the List's columns and the Info panel, the one fact of its kind (a picture's size in pixels, a song's length, a document's pages) by the Info panel.
  What only it would say is in the status bar: Calculate for a folder not measured yet, and the room left on the disk (below).
  There is no View ▸ Info Row or toolbar button for it, and ⇧⌘I has no command.
  Folders are measured by themselves only while the Info panel is open;
  the status bar, always on screen, starts no measurement.
- **The status bar says the room left on the disk where it is asked for**.
  At a disk's top folder with nothing selected ("4 items · 1.3 TB available"), and for a disk that is the one item selected, its own.
  With Settings → General ▸ Show available space in every folder, in every folder too, with a selection or without, after the size and its control: "17 items · 3.2 GB · 1.3 TB available".
  The setting is the app's, one value everywhere, and off at first, so the line stays short, as Finder too shows it only with its status bar, which is off at first.
  None over search results, or in a Trash that lists other disks' items.
  It is the file system's count of free blocks (`statfs`, a few microseconds), not Finder's, which adds what macOS can clear (snapshots, caches) and takes a system service some 6 ms;
  the two read the same ("1.3 TB") but on a nearly full disk, and the free blocks are what a copy can count on.
  It is kept by disk, the mount a folder is in by the kernel's mount table, which asks no disk: every folder on one disk shares what was read of it, so a pane going into another folder there keeps saying it while it is read again, and the line stays still.
  It is read off the main thread, at most once at a time for a disk shown, and again when a pane goes to another folder, when a folder shown is read again (every folder shown, so two panes on one disk agree, at most every 2 s), when a write of the app's ends and when the app comes to the front.
  No timer reads it, so a change made elsewhere shows at the next of those.
  In a narrow pane it is the first of the status text's details to give way.
- **The folders drawn by the system are the real special folders, by path:** the startup disk's `/Applications`, `/Developer`, `/Library`, `/System` and `/Users`, and the home folder's Applications, Desktop, Documents, Downloads, Library, Movies, Music, Pictures and Public.
  A folder of one of these names elsewhere is someone's own and an ordinary folder, tag color and all.
- **A folder is one item when the system says it is a package**.
  A folder with one of 37 known package extensions (`.app`, `.rtfd`, `.photoslibrary`, `.sparsebundle`, `.key` and the rest) is one without asking.
  A folder with any other extension is one when it has the bundle bit, which the folder read gives already, or when its extension is a package type macOS or an installed app declares (a UTM or Parallels machine, a script bundle, a `.dSYM`), asked of the type database once per extension per read, about 6 µs.
  It then shows with the system's kind, sorts with the files and isn't in the tree.
  A name without an extension is a plain folder.
  Search results go by the list and the type alone, as a search reads nothing of an item but its folder's entry.
  The folder itself is never asked (`isPackageKey`): that read cost 2.2 s for the 186 folders of `~/Library/Group Containers`, as macOS checks every look into another app's data, and could ask for permission.
- **The startup disk is shown by its real name**, as other disks are, and windows and the Go menu follow a rename.
  Help and Settings → Shortcuts keep "Macintosh HD", as they name a command.
