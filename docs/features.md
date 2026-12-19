# Everything Browsey does

The [README](../README.md) has the highlights.
This page is the complete reference by area, a line or two per capability.
How to use Browsey, with pictures, is in [the guide](https://browsey.app/) (Help ▸ Browsey Help); the app's own Quick Reference (Help ▸ Quick Reference) lists every shortcut, including the ones you changed.

- [Getting around](#getting-around)
- [Tabs, panes, windows and saved views](#tabs-panes-windows-and-saved-views)
- [Search and filtering](#search-and-filtering)
- [Copying, moving and undoing](#copying-moving-and-undoing)
- [Renaming](#renaming)
- [Archives and images](#archives-and-images)
- [Views](#views)
- [The Viewer](#the-viewer)
- [Sizes and information](#sizes-and-information)
- [Keyboard and commands](#keyboard-and-commands)
- [Looks and settings](#looks-and-settings)
- [With the rest of the Mac](#with-the-rest-of-the-mac)

## Getting around

### Folder tree and sidebar

- **A real folder tree** beside the file list: expand any folder to look inside without leaving where you are, or root the tree at one folder while you work in it.
  `⇧⌘H` returns to Home.
- **Type to filter the tree**: it shows the folders whose names match (Fuzzy or Contains; each tab keeps its choice), with the folders above them and the path to the folder you're in.
  Nothing opens until you press Space, Return or `→`, and `Esc` ends the filter.
- **Folder tree options**, each turned on or off from the bar at the tree's foot, View ▸ Folder Tree, or the toolbar (the first two are on at first):
  - Fold branches you have left into a single row with a link back to where you were.
  - Shorten folders with many subfolders to the ones near your current path.
  - Keep parent folders pinned at the top as you scroll.
  - Show a pointer back to the current folder when it scrolls out of sight.
  - Expand a folder with a single click.
  - Show Favorites and Locations in their own section above the tree, or at its top.
  - Folding and shortening wait until your pointer or keyboard leaves the tree, so rows never jump under the cursor.
- **Favorites** above the tree, reordered by dragging, each with an icon of your choice (right-click ▸ *Change Icon…*).
- **Locations**: Home, Macintosh HD, external disks and disk images with an Eject button, mounted servers, and the Trash.

### Jumping and history

- **Go To (`⌘K` or `⇧⌘G`)** finds your Favorites, the folders you visit most and the folders inside the one you're in, from a few letters of their names.
  Start with `/`, `~` or `./` to type a path, with Tab completion;
  a file's path opens its folder with the file selected.
  `⌘↩`, or a click with `⌘` held, opens it in a new tab instead.
- **The path bar**: click any segment to go there, click a `›` to list the folders at that level, or double-click the bar to type a path, with suggestions.
- **Back and Forward** keep multi-step history: press and hold either button to pick from the folders it leads to.
- **The Go menu** has Home, Documents, Desktop, Downloads, Library, Macintosh HD, Applications and the Trash, with Finder's keys (`⇧⌘H` Home, `⇧⌘O` Documents, `⇧⌘D` Desktop, `⌥⌘L` Downloads, `⇧⌘A` Applications).
- **Live folder updates**: files added, renamed, or removed by other apps appear as they happen.

## Tabs, panes, windows and saved views

<p align="center">
  <img src="screenshots/icon-view-tabs.png" alt="A folder of photos in Icons view with a marquee selection box over ten items, inside a window with three tabs" width="900">
</p>

### Tabs and dual panes

- **Tabs**, up to 25 per window, each keeping its own folder, history, folder tree, view, sort order, and search.
  `⌘T` opens a tab and `⌘N` a window on the folder you're in, with the same selection and scroll; `⇧⌘T` reopens the last closed tab as you left it.
  To open them on Home or another folder instead, set *New windows and tabs open in* in Settings → General.
- **Two panes** in any tab (`⌘\`), each with its own folder, history, view, filter, and search.
  `⌃⌥C` (or `F5`) copies the selection to the other pane and `⌃⌥M` (or `F6`) moves it;
  `⌃⌘↓` opens the selected folder in a new tab, `⌥⌘↓` opens it in the other pane (or shows the selected file there in the Viewer), and `⌘U` swaps the two panes.
- **Duplicate Pane** (View ▸ Panes, or the toolbar) opens a copy of the active pane beside it, replacing the other pane if there are two.
  It has no key at first; give it one in Settings → Shortcuts.
- **Working across panes**: `Tab` cycles through the folder tree, left pane, and right pane;
  `⌥`-click a folder in the tree to open it in the other pane;
  drag files straight across;
  right-click for the *Other Pane* submenu (or *Open in Other Pane* in a single-pane tab).
  Showing hidden files applies to both panes of a tab.
- **Active-pane indicator**: a thin line along the top of the active pane, dimmed while the sidebar or search field has the keyboard.
- **Closing panes and tabs**: `⌘W` closes the active pane when a tab has two, or the tab when it has one;
  `⌥⌘W` closes the tab with both panes.
  `⌘\` brings a closed pane back as it was.
  When you close a tab you just opened, before switching to another tab, the tab you opened it from comes back to the front.
- **Windows**, each with its own tabs: break a tab out into its own window, or merge all windows back into one.

### Saved views and session restore

- **Tab views**: save any parts of a tab under a name (for example, two panes with List on the left and Preview Grid on the right, with or without their folders) and apply it to any tab from Layout or `⌥⌘1` to `⌥⌘5`.
  A tab view can also keep the options of every view and how search results show, and a pane can start in the Viewer.
  Parts left unchecked stay as the tab already has them.
  Any tab view can be the default for new tabs.
- **Window views**: save a window with its tabs, and optionally its size and panels.
  Each tab is kept as it is, opens with a tab view, or opens as a plain new tab.
  Layout ▸ Open Window View opens one in a new window, and Layout ▸ Open Window View in This Window in place of the current one;
  the first five can be given keys in Settings → Shortcuts.
  The Views window lists folder views, tab views, and window views to reorder, rename, edit, or delete them.
- **Restore on launch**: optionally reopen your windows, tabs, and panes right where you left off.

## Search and filtering

<p align="center">
  <img src="screenshots/search-groups.png" alt="Search results for trip in a project, grouped under the relative folder each result lives in: app › src › components, app › src › pages, and app › tests" width="900">
</p>

### Disk-walking search

- **Search as you type**, through the disk under the current folder, by name or full path, as plain text, a glob or a regular expression.
  One click widens the search to Home, the folder's disk, or the whole startup disk.
- **Plain text matching** ignores case and accents: `resume` finds `Résumé`.
- **Search options** (the magnifier's menu, or Options in the results bar), each pane's own: match names or full paths, Plain Text, Glob or Regex, and Search Subfolders and Skip .git Folders (both on at first).
  Hidden files are searched while the list shows them (`⇧⌘.`), or when a condition asks for them (`is:hidden`).
- **Conditions** typed in the search field, with a name or on their own (`kind:pdf size:>10mb modified:week`):
  - **Kind & type**: `kind:pdf` (the Kind column), `category:code`, `ext:docx`, `ext:none` (no extension).
  - **Size & dates**: `size:>10mb`, `modified:7d`, `created:`, `added:`, `opened:`.
    `size:1mb` matches 1 MB up to 2 MB, `>=` and `<=` include the value, `7d` means within the last seven days, and `>7d` older than that.
  - **Tags & attributes**: `tag:red`, `color:red` (tag color regardless of name), `owner:me`, `perm:755` (or `???r-x???`), `from:github.com` (download origin).
  - **State**: `is:` and `not:` take `file`, `folder`, `alias`, `link`, `hidden`, `locked`, `readonly`, `executable`, `empty`, `tagged`, `cloud` (not downloaded; a search never downloads it), `downloaded`, and `broken` (broken symlink or alias).
  - **Leaving out folders**: `skip:node_modules` leaves out folders of that name anywhere in the tree.
  - **Logic & quoting**: spaces require all terms, commas give alternatives (`tag:red,blue`), `!` negates (`kind:!pdf`, `!draft`), and double quotes keep spaces (`"annual report"`).
- **Suggestions and Advanced Search**: a list under the search field suggests keywords, values, and Syntax Help, and the magnifier menu lists every condition.
  **Advanced Search… (`⌥⌘F`)** opens a larger sheet that explains how the query reads and lets you click conditions in.

<p align="center">
  <img src="screenshots/advanced-search.png" alt="The Advanced Search sheet showing a multi-condition query (ext:swift,json modified:30d skip:fixtures) with syntax tinting, a plain-English breakdown, and clickable condition chips" width="900">
</p>

- **Quick on large folders**: a search never opens a file's contents, and results narrow after a short pause in typing.

### Working with search results

- **Group and sort results** by folder, name, kind, category, date, size, or tag.
- **Results in any view**, with their own columns, sizes and sort order, and a filter field to trim them by name or folder without searching again.
  Search stops at 50,000 results.
- **A search for each tab**, running in the background while you work elsewhere.
  `⇧⌘R` (File ▸ Reveal in Folder) shows the selected result in its folder, and Edit ▸ Show Last Search Results brings back the previous results.
- **Stable results**: items you move away or delete leave the list, and items you rename stay.
  Items a copy or move puts inside the folder searched show a *Search Again* prompt; changes made by other apps show when you search again.

### Filtering the current folder

- **Type to filter** in any file list, with no field to click first.
  **Fuzzy** keeps names containing your letters in order, with the matches highlighted;
  **Contains** keeps names that have exactly what you typed.
  `Esc` restores the full list, and `⌘F` turns your typed filter into a subfolder search.
  Space still opens the Viewer, and `⇧Space` types a space.
- **The Filter Bar (`⇧⌘F`, or the toolbar funnel)** narrows the folder by tags, star ratings, category, date and extension, and by names you add to show or hide.
  You can choose several values in each menu, and each value shows how many items choosing it would leave.
  - **Rating** lists `★★★★★` down to `★`, then Unrated and Rejected, where the folder has pictures.
  - **Date** starts with Today, Yesterday, Previous 7 Days and Previous 30 Days, then lists years, months or days.
    Open a year to its months and a month to its days with the arrow beside it, or `→` and `←`.
    Uncheck a month inside a checked year to leave it out: "2022 except June".
  - A picker at the top of the Date menu chooses the date: Date Modified, Date Created, Date Last Opened, Date Added or Date Taken.
    Each pane keeps its own.
  Filter choices follow you across folders, are kept when you quit, and are kept by tab views;
  hiding the bar pauses filtering and keeps your choices.

## Copying, moving and undoing

### Cut, copy, gather and paste

- **True cut, copy, and paste** (`⌘X`, `⌘C`, `⌘V`) across tabs and windows.
  Cut and copied items stay marked, and a toolbar button counts and lists them.
- **Gather across multiple folders**: *Add to Copied Items* (`⌃⌘C`) and *Add to Cut Items* (`⌃⌘X`) add to the clipboard instead of replacing it.
  A single `⌘V` copies the copied items and moves the cut ones, as one Undo step;
  *Move Items Here* (`⌥⌘V`) moves everything on the clipboard.
  The Clipboard button's list separates cuts from copies, and a click switches an item between them.
  Adding an item with the same name as one already gathered asks whether to keep both, replace the earlier one, or not add it.
- **Clipboard hygiene**: a paste that moves items clears what it pasted, leaving only skipped or failed items so you can retry.
  Items renamed or moved in Browsey stay on the clipboard;
  items deleted or moved by other apps come off with a notice.
- **Works with the Mac's clipboard**: files you copy or cut in Browsey paste in Finder, Mail and other apps, and files copied there paste in Browsey with `⌘V` (`⌥⌘V` moves them).
  Files cut in Browsey paste in Finder as copies; press `⌥⌘V` in Finder to move them.
  Copying text or a picture never takes your files off Browsey's clipboard; the Clipboard list then offers *Copy Again for Other Apps*.
  When you remove, rename or paste items, or clear the clipboard, Browsey updates what other apps paste too, unless something else has been copied since.
  A gathered batch replaced by a copy can be put back while a red dot shows on the Clipboard button.

### Paste as File and Copy Contents

- **Paste as File (`⇧⌘V`)** saves an image or text copied in another app (such as a screenshot or snippet) as a new file in the folder on screen and opens its name for editing.
  It keeps a PNG, JPEG, HEIC or GIF in its format and saves any other picture as PNG, takes the text when a copy holds both, and asks before saving something a password manager marked private.
  `⌘V` with an image or text but no files on the clipboard says so and shows the key for Paste as File.
- **Paste as File into a specific folder**: right-click a folder in the file list, the folder tree or Favorites and choose *Paste into Folder* ▸ *Paste Image as File into Folder* or *Paste Text as File into Folder*.
  A folder not on screen gets a message with a *Show* button.
- **Copy Contents (`⇧⌘C`)** puts a selected file's image or text on the clipboard for other apps.
  It asks before copying files likely to hold secrets (such as `.env` or private SSH keys) and hides them from clipboard history apps.

### Conflicts, safety and Undo

- **Clear conflict resolution**: before anything is overwritten, choose for each item (*Skip*, *Keep Both*, *Replace*, or *Merge* for folders) or for all of them (*Skip*, *Add Missing*, which pastes only what the destination doesn't have, *Keep Both*, *Replace if Newer*, or *Replace All*).
  Each item shows what will happen to it and the size and date of both files, with an arrow after the newer one.
  The sheet counts how the files compare and what will go to the Trash.
  Every replaced item goes to the Trash; on a disk without a Trash, you're asked before anything is deleted.
- **Replace if Newer** updates a backup: it merges matching folders and replaces a file only when the one being copied is newer.
  It is offered on APFS, HFS+, exFAT and SMB disks, not on FAT, whose dates can be an hour off.
- **Safe writes**: a move to another disk deletes the original only once its copy is safely written, and a Replace cut short by a quit or crash is finished cleanly at the next launch.
- **Undo and Redo (`⌘Z`, `⇧⌘Z`)** cover renames, moves, copies, folder merges, tags, Move to Trash, New Folder, New Folder with Selection, Compress, Extract, Convert Images, and Paste as File, one step at a time.
  An optional toolbar button lists the undo steps.
  A step that can't be undone (such as Empty Trash) doesn't block Undo: Undo says once why, then goes on to earlier steps.

### Everyday file actions

- **Standard Finder commands**: *Move To* (`⇧⌘M`, with a fuzzy folder picker), *Duplicate* (`⌘D`), *New Folder* (`⇧⌘N`), *New Folder with Selection* (`⌃⌘N`), *Move to Trash* (`⌘⌫`), *Delete Immediately…* (`⌥⌘⌫`, for items in the Trash, always asking first), and *Empty Trash…* (`⇧⌘⌫`).
- **Create missing destinations on the fly**: a path that doesn't exist, typed in *Move To* or *Extract To*, is created when you press Return a second time.
- **New File and Templates** (File ▸ New File): create an empty text file, or start from a file in your Templates folder, and name it in place.
  To add a template, right-click a file and choose *Save as Template*; File ▸ New File ▸ Open Templates Folder shows the folder.
- **Drag and drop** inside Browsey and with other apps both ways, by Finder's rules: `⌥` copies, `⌘` moves, and hovering over a folder springs it open.
  Items dropped on an alias or symbolic link to a folder go into that folder.

## Renaming

- **Inline single rename** with Return, as in Finder, or `F2`;
  the edit field grows to fit long names as you type.
- **Batch rename** for several selected items (Return or `F2`): Replace Text, Add Text, Format (counters, custom text, or dates), and Change Case, with a live before-and-after preview of every name.
- **Regular expressions, Date Taken, and presets**: Replace Text supports regular expressions, photos and movies can be named by the date they were taken, and rename rules can be saved as presets.
  An item without a date taken keeps its name, and the preview says why.
- **Collision rules**: when a target name already exists, choose whether to add a number, skip those items, or rename none.

## Archives and images

- **Compress** makes a zip beside the selection that Finder can open, keeping macOS's extended attributes and resource forks.
- **Extract and Extract To**: unpacks zip, tar (plain, gzip, bzip2, or xz), 7z, RAR, xar, and single files compressed with gzip, bzip2, or xz right inside Browsey.
  Opening an archive extracts it in place and shows what came out.
  An archive of one item extracts that item;
  an archive of several extracts into a folder named after it.
- **Encodings and security**: zip file names from Windows in other encodings (such as Japanese or Chinese) are read correctly, and everything extracted keeps the internet download warning.
  For a password-protected archive, Browsey says it can't open it and that Archive Utility can.
- **Convert Images**: convert selected images to JPEG, HEIC, PNG, TIFF, or AVIF, at Actual Size or smaller (by longest side, percentage, or width and height), keeping or removing their metadata and GPS location.
  The new copies go beside the originals or into a folder you choose, and the originals are never changed.
  A transparent image converted to JPEG gets a white background, and an animated image gives its first frame.
- **Cancelable and undoable**: compression, extraction, and image conversion can all be stopped part way and reversed with a single `⌘Z`.

## Views

### File views and folder views

<p align="center">
  <img src="screenshots/folder-view.png" alt="A project folder in List view grouped by Date Modified under Today, Yesterday, Previous 7 Days, and Previous 30 Days, with the Folder View Options popover open" width="900">
</p>

- **Icons** shows Quick Look previews for photos, PDFs, and documents at your chosen size.
  Settings → Previews turns previews on or off by file kind, so code or text files can show plain icons.
- **List** shows Name, Date Modified, Size, and Kind at first, and can add Category, Date Created, Date Added, Date Last Opened, Date Taken, Tags, and Permissions.
  Right-click any header (or open View ▸ Columns) to show or hide columns, and drag headers to reorder them.
- **Compact List** packs large folders into several columns of names.
- **Viewer (`⌘6`)** shows the selected file large over a filmstrip of the folder, as a sixth view: see [The Viewer](#the-viewer).
- **Continuous sizing**: adjust icon size, Compact List column width, or preview size in each pane with the status bar slider or `⌘+`, `⌘−`, and `⌘0`.
- **Per-folder views (`⌘J`)**: give a folder, or a folder and every folder inside it, its own view, sort order, grouping and view options, without writing hidden files into your folders.
  Each View's Options shows one view at a time, picked by its icon, and each line has its own checkbox, so a folder can keep, for example, just the Viewer's background.
  `⌘6` and Space switch the pane to the Viewer without changing the folder's view.
  Edits show at once and are saved only when you choose Save (or Layout ▸ Update Folder View).
  A small status-bar icon shows when a folder has its own view and opens its options;
  Layout ▸ Manage Folder Views… lists, opens, and clears saved folder views.

### Photo browsing: Preview Grid and Preview Rows

<p align="center">
  <img src="screenshots/preview-grid.png" alt="A folder of photos in Preview Grid view, each showing its filename and shutter speed, aperture, and ISO underneath, with one selected" width="900">
</p>

- **Preview Grid (`⌘4`) and Preview Rows (`⌘5`)** show pictures at any size from 64 to 512 pt, set with the slider, `⌘+` / `⌘−`, or a pinch on the trackpad.
  **Preview Grid** puts each item in an even square, for fast picking;
  **Preview Rows** shows every picture uncropped at its own shape, in rows that fill the width.
  Each view keeps its own size, captions, background, and sidecar choice.
- **Captions and badges**: show None, Name, or Details (`1/250 s · f/8 · ISO 100` for photos, or size and page count for PDFs), under each picture or over its foot; the name below is the default.
  With *Show the format on pictures* on in Settings → Previews (off at first), a folder with pictures in more than one format shows each picture's format (RAW, JPG, HEIC).
  Finder tags show as colored dots.
- **Fast loading**: each picture shows its average color at once and fades in over it, and previews are kept on disk, so folders seen before show at once, even after a relaunch.
  Documents, videos, and files in the cloud show Quick Look previews.
- **Background Behind Pictures** (View menu, status-bar options, toolbar view menu): Window, Neutral Gray, or Black for each preview view;
  the Viewer has its own.
- **Sidecar Files** (View menu, status-bar options, toolbar view menu): show editors' sidecars (XMP, Lightroom's ACR, AAE, and others) as separate files, or fold them into their photos.
  Preview Grid, Preview Rows, the Viewer's filmstrip and search results each have their own choice (Fold into Pictures at first).
  Folded photos show an XMP badge and take their sidecars with them when copied, moved, renamed, moved to the Trash, or dragged out to another app.
  With sidecars folded, each picture a search finds brings its sidecars, even though they didn't match.
- **Ratings from Lightroom, Capture One, Bridge and others**: the stars and rejections in a photo's XMP show at each picture's bottom left in Preview Grid and Rows, and in the Viewer.
  Labels, keywords, title, caption, creator and copyright are in the Info panel's Rating & Keywords.
  They are read, never written.
- **Several at once**: select several items and the Viewer shows up to twelve side by side, as large as the room allows; past twelve, the last place says "and N more…" and turns the page.
  The arrows and a click choose the current picture, and `⌫` or the ✕ on a picture takes it out of the selection.
  Tag keys, `⌘⌫` and the menus act on everything selected, and Exposure Warnings, Focus Peaking, the focus point, Scores and `J` apply to every picture.
- **Sync Pictures (`L`)**: with pictures shown together, in Compare or with several selected, zooming or moving one zooms or moves the others too.
  It is on at first; holding `⌥` does the opposite for one click or drag.
- **Zoom to Next Face or Subject (`D` or `⇧Z`) and Previous (`⇧D`)**: zooms to the eyes of each face in turn, and the status bar says "Face 1 of 3".
  A picture with no face goes to its subjects instead, the largest first.
  Faces are found on your Mac.
  In Compare and with several shown, with Sync Pictures on, every picture steps through its own faces together.
- **Focus Peaking (`⌃P`)**: the edges in focus marked in green over the picture, at any zoom.
- **Focus Point (`A`)**: yellow brackets where the camera focused, in Sony's ARWs and JPEGs, Canon's CR2s and JPEGs, and iPhone pictures; the status bar says when a file has none, or comes from a camera whose point isn't read.
  **Zoom to Focus Point (`⇧A`)** zooms there, at the zoom `Z` uses.
- **Scores (`Q`)**: how sharp a picture is where it matters (the eyes of its largest face, else where the camera focused), its faces, with any closed eyes in orange, and its overall quality.
  Scores are worked out on your Mac, only for the pictures on screen.
  They show in a panel at the top right, one line on each picture with several shown, and "Sharper" on the sharper of Compare's two.
- **Pointer tools**, one at a time, set what a click on a picture does; with none, a click only selects and a double-click zooms.
  The **Zoom Tool** zooms with a single click.
  **Select Area (`M`)** draws an area to copy at the file's full resolution with `⌘C`, or to zoom to with `Z` or a double-click inside it.
  **Live Text** selects the text in the picture.
  Each pane keeps its pointer tool, and folder views and tab views can keep it.
- **Live Text (`T`)**: finds the text in the picture and outlines every line, to select with a drag or `⌘A` and copy with `⌘C`.
  Click a date, address, phone number or link for what you can do with it.
  A banner under the Viewer's header says what was found, with Copy All Text and a button that turns Live Text off.
  It works on one picture, not with several shown or in Compare, and nothing leaves the Mac.
- **Other apps' sidecars** are read too: RawTherapee's rating and color label, the app that edited a picture (from a Photos, DxO or ON1 sidecar), and where a drone movie was shot (from its flight log).
- **RAWs rotated in Lightroom or Bridge show rotated** everywhere, and Convert Images makes them rotated too.

### Grouping, sorting and tags

- **Grouping in every view**: group by name, dates (including **Date Taken** by day), size, kind, category, or tag, with items sorted inside each group and an option to reverse group order.
  Search results can group by folder too, and folder views remember grouping.
- **Sorting**: sort by name, Date Modified, Date Created, Date Last Opened, Date Added, Date Taken, size, kind, category, or tags, with optional *Folders First* (also in the toolbar's Sort menu); `⇧⌘.` shows hidden files.
- **The selection stays through a new order**: sorting or grouping another way keeps what is selected, and scrolls to it.
- **Names and dates in your language**: names sort naturally (`file2` before `file10`), document packages (such as Keynote files) show as single items, and recent dates read naturally ("24 min ago", "Yesterday, 6:03 PM").
- **Finder tags**: shown as colored dots, by name in the Tags column, and in the Info panel.
  Assign tag colors from the File or right-click menu, or open **Tags…** to add or remove any tag on your Mac.
- **Tag keys**: `⌃1` to `⌃7` put Red, Orange, Yellow, Green, Blue, Purple and Gray on the selection, and `⌃0` (*Remove All Tags* in the File menu) removes all tags; change the tags and their keys in Settings → Shortcuts → Tags.
  A tag key adds its tag to every selected item that lacks it, never taking it off, in one Undo step, in every view.
  Each tag key and *Remove All Tags* can also have a second key for the Viewer alone, which may be a plain letter.
  *Show Next File After a Tag Key* moves on after each press.

## The Viewer

### A sixth view

- **The Viewer (`⌘6`, View ▸ as Viewer, or the toolbar's view control)** is a way of showing a folder: the selected file large, the folder's items in a filmstrip under it, and one selection, the same in every view.
  Switch to another view (`⌘1`–`⌘5`) and the selection is still there.
  A folder, a tab view or a window view can keep the Viewer, so a shoot's folder opens in it.
  It works over search results too.
- **`Space` opens it** with the file already drawn, as do Return and a double-click when set to Show in Viewer; `Esc` goes back to the view you were in.
  A new tab, window or pane opened from the Viewer starts in it, on the same file.
  Quick Look stays on `⌘Y` (or give `Space` to Quick Look in Settings → Shortcuts).
- **Selecting shows the item**: `→` and `←` select the next and previous item, folders included, and `⇧→` and `⇧←` extend the selection.
  With several selected, they show together and the arrows move among them ("3 of 12 selected").
  `Esc` goes back a step at a time (a find bar, Edit, Compare, then the view before), and Back and Forward go between folders.
- **`⌘A`**: with one file shown, it selects all of its text, or the whole picture; with several shown, or nothing selected, every item in the filmstrip.
- **The filmstrip** shows the list's items in the list's order, with your filters and your hidden-file and sidecar settings applied.
  Drag its inner edge to make its pictures bigger or smaller, and show names under them with View ▸ Captions ▸ Filmstrip (None at first, One Line or Two Lines).
  Each pane keeps its own, and folder views and tab views can keep them too.
- **Clicks in the filmstrip**: click, `⌘`-click and `⇧`-click select.
  A selected folder shows a card with its item count and an Open button, which goes into the folder.
  The Viewer closes there, unless it is set to go with you (below).
  A double-click opens what a list's double-click opens; on a file the Viewer shows, it follows Settings → Files → Opening Files, and `⌥`-double-click does the other action once.
- **The filmstrip at the bottom or on the right**: On Right leaves a wide photo more of its height.
  Choose At Bottom (at first) or On Right under Filmstrip in the status bar's options or the Viewer's `⋯` menu.
- **The Viewer closes in another folder, or goes with you**: going to another folder leaves the Viewer, and the folder shows in its own view, or else the view the pane had before.
  Following the other pane, Open in Other Pane and a link to a file stay in the Viewer.
  To keep the Viewer from folder to folder, turn off Settings → General ▸ Close the Viewer when opening another folder.
  `Esc` shows the folder's view, with the keyboard where it was.
  Search results keep their own Viewer.
- **Commands act on the selection**: Rename (in a dialog), Duplicate, tags, Move to Trash, Copy, Share, Get Info; Paste and New Folder go into the folder shown; Reveal in Folder (`⇧⌘R`) goes back to the view before with the item selected.
  With several shown, and in Compare, they act on everything selected.
- **The status bar**: the selection's count and size on the right; on the left, what the item on screen is (a picture's size and zoom, a PDF's page, a text's line and format).
- **Right-click menus are the list's**: on the filmstrip, for what is selected; on the large area, for the file shown, with Rotate, Compare's commands, and Copy Selected Text, Rows or Area at the top.
  Quick Look and Share open from an item's thumbnail in the filmstrip.
- **`⌘C` copies what is selected in the file shown, or the file**: selected text, a table's or a JSON tree's rows, or a picture's area; with nothing selected, the file itself.
- **Drag and drop**: drag from the filmstrip to move or copy what is selected; drop files on the Viewer to put them in the folder shown, or on a folder in the filmstrip to put them in that folder.
- **Filters in the Viewer**: the Filter Bar (`⇧⌘F`) narrows the filmstrip too, and a name typed in another view shows in the bar, with an ✕ to clear it and + to keep it as a filter.
  Letter keys in the Viewer are tool shortcuts, so typing doesn't filter there.
- **Its own captions, background and sidecars**: View ▸ Captions (under "Several Shown"; names under at first), Background Behind Pictures and Sidecar Files (folded at first) are the Viewer's own, kept with each pane, by folder views and by tab views.

### Two panes: Follow and Open in Other Pane

- **Open in Other Pane (`⌥⌘↓`)** shows the selected file in the other pane's Viewer, opening a second pane if there is only one.
- **Follow**: a Viewer in the other pane, with Follow on in its bar, shows what this pane selects as you move through the list, going to its folder if needed, including while editing (asking before leaving unsaved changes).
  One pane follows the other at a time.
  Tab views and relaunches keep it.

### Code, Markdown, PDFs and documents

<p align="center">
  <img src="screenshots/markdown-pane.png" alt="A project folder on the left with README.md selected, and the right pane rendering the Markdown with headings, bullet points, a table, and numbered steps" width="900">
</p>

- **Syntax-highlighted code and in-place editing**: nearly 80 languages and formats are colored, including scripts and styles inside HTML, Vue, Svelte, and Markdown code blocks.
  Switch between Read and Edit with the bar's button, Return or `Esc`; the next file opens the same way.
  In Read, `⌘↑` and `⌘↓` go to the top and the end.
  `⌘S` saves without freezing the app, even on a slow network share, and Browsey asks before discarding unsaved edits.
  Return keeps the line's indent and continues a list or a `>` quote; Return on an empty item ends the list.
  In code, Return after an opening bracket goes a level deeper.
  Tab and `⇧Tab` indent and outdent the selected lines or nest a list item; `⌥Return` and `⌥Tab` type a plain line break and tab.
  Files in UTF-8, UTF-16, UTF-32 and older Western encodings are read and saved back as they were.
- **Rendered Markdown**: links go to headings, local files and folders; web links open in your browser, and a link that opens any other app asks first.
  Scroll with the arrows, Space or the page keys.
  Press Return to edit at the line you're reading, and `Esc` to go back to reading at the same spot.
  Source or Preview is kept for the pane, so the next Markdown file opens the same way.
  Local images show in the page;
  web images are never fetched, for privacy, and show their description instead.
  HTML in README files shows formatted: bold and italic, keys, superscripts, links, centered headings, sized pictures, `<details>` sections (shown open), `<pre>` blocks and line breaks in table cells.
  Task lists show their ☐ and ☑ boxes.
  HTML comments are hidden.
- **HTML, SVG, CSV and JSON previews**: these also open in Preview, with Source a click away.
  An HTML page shows with its own style sheets, pictures and fonts from beside it, but nothing is fetched from the web and none of its scripts run; its links open local files in the app and web pages in your browser.
  An SVG drawing fits the pane and zooms like a picture (`⌘0` for its own size, `⌘9` to fit).
  CSV and TSV files are tables, with the first row as the column titles; `⌥→` and `⌥←` scroll a wide table a column sideways.
  JSON (and JSONC, JSON5 and JSON Lines) is a tree in the file's order, with `⌥→` and `⌥←` to open and close items; JSON that can't be read says where it goes wrong.
  In a table or a tree, `⌃D` / `⌃U`, Page Up / Page Down, Home and End move the selected row, and Copy copies the selected rows.
  Return edits the source, and `Esc` shows the edits in the Preview before they are saved; `⌘F` finds in the page, the table or the tree.
- **PDFs, Office documents, presentations and media**: ready for the keyboard as soon as they open.
  Use `↑`/`↓` for presentation slides, `⌥←`/`⌥→` to pan a wide page or skip five seconds in audio and video, `Space` to play and pause, Go to Page (`⌥⌘G`), zoom (`⌘+`, `⌘−`, `⌘0`), and Zoom to Fit (`⌘9`).
  `⌘F` finds in text, PDFs, Word, Excel, OpenDocument, RTF, and the Markdown, HTML, CSV and JSON previews.
  Text can be selected and copied from PDFs and Word files, but not from spreadsheets or Keynote documents.
- **Action cards for items with no preview**: apps, installers, disk images, archives, web links, and aliases show their icon, details, the key fact (app version, URL, or alias target), and a button (*Open*, *Mount*, *Extract*, *Show Original*).
  `⌘O` opens the selected file in its default app.
- **Double-click behavior**: double-clicking a picture in Preview Grid or Rows opens it in the Viewer;
  Settings → Files → Opening Files sets double-click and Return for each kind of view, and `⌥`-double-click does the other action once.
- **Viewer bar and menus**: Read/Edit, Save, Follow, a Picture menu for pictures, and a `⋯` menu for Find, zoom, language, Light or Dark appearance with three themes each, text size, line wrapping, and line numbers; right-click the bar to choose its buttons.

### Picture viewer and RAW culling

<p align="center">
  <img src="screenshots/picture-viewer.png" alt="A photo of Milford Sound in the picture viewer on black, with its RGB histogram at the top right, camera, lens, and exposure at the bottom left, and the folder's filmstrip underneath" width="900">
</p>

- **Zero-lag stepping**: `→` and `←` move through a folder's pictures, and the files on either side are made ready in advance.
- **Instant RAWs**: camera RAW files show their embedded JPEG at once, then the RAW itself once it is ready.
  `J` (*Embedded JPEG* in the Picture menu) switches the picture shown between them, and RAW Files in the Picture menu chooses what the pane's RAWs show: *Embedded JPEG, Then RAW*, *Embedded JPEG Only*, or *RAW Only*.
  RAWs from cameras macOS can't yet read still show their embedded JPEG.
- **Saved edits and Auto-Adjust for RAWs**: under RAW Files in the Picture menu, *Use Saved Edits* shows a RAW with an estimate of the edits Lightroom, Camera Raw or Capture One saved for it.
  Under Auto-Adjust, *Auto-Adjust* sets the exposure of a RAW with no saved edits, then applies macOS's automatic adjustment.
  It meters the whole frame, or the faces (*Meter Faces*, falling back to the whole frame with no face), or leaves the exposure alone (*Don't Adjust Exposure*).
  The arrow on the Auto-Adjust button of the viewer's bar opens the same choices, and *Auto-Adjust Settings…*.
  Settings → Previews ▸ Auto-Adjust sets how far it darkens, a compensation, whether faces may be brightened past a white background, whether color and tone are adjusted too, and whether JPEG, HEIC and TIFF pictures are adjusted as well.
  The badge then says *RAW · Edits* with whose edits (*LR*, *ACR* or *C1*), or *RAW · Auto* (*Auto* for a JPEG, HEIC or TIFF), its tooltip saying the exposure and where it was metered from.
  Both are off at first, each pane's own and kept by tab views and folder views, and each has a button on the viewer's bar.
- **Single-key photography tools** (all customizable in Settings → Shortcuts → Viewer):
  - `Z`: switch between fit and the zoom last chosen in the pane (100% at first).
    Double-click a point to zoom there (`⇧`-double-click for 100%) and drag to pan; hold the mouse on the photo for a loupe.
    `⌃Z` (100%), `⌥Z` (50%), and the 25% and 200% zooms in `⋯` switch between that zoom and fit, for pictures, PDFs, and documents.
    Turn on **Settings → Previews ▸ Use actual screen pixels for zoom** (off at first) to make 100% show one photo pixel on each screen pixel of a Retina display.
  - **Navigator**: when zoomed in, an overview at the top left shows the whole picture with the part on screen outlined; drag the box or click in it to jump (hide it from the Picture menu).
  - `H`: RGB histogram with shadow and highlight clipping percentages.
  - `E`: exposure warnings showing blown highlights in red and blocked shadows in blue.
  - `I`: overlay with filename, camera, lens, focal length, exposure, capture time, and tags.
  - `R` / `⇧R`: rotate right or left on screen without changing the file; their buttons are hidden at first.
  - `C`: side-by-side **Compare** keeps your pick (the "select") on the left while you step through candidates on the right.
    The filmstrip marks the select with an "S", and with several pictures selected, the candidate steps through them.
    From any other view, `⌃⌘Y` (View ▸ Compare) switches to the Viewer in Compare.
    `S` makes the candidate the new select and moves on to the next shot, and `⇧S` swaps the two, so a burst is culled to its best in one pass.
  - `L`: **Sync Pictures** (above).
- **Filmstrip, culling and HDR**: `F` hides or shows the filmstrip, and `⌘⌫` moves what is selected to the Trash and shows the next.
  HDR photos show with the display's extra brightness, and the viewer's bar says HDR; turn off *Show HDR photos in HDR* in Settings → Previews (on at first) to show them in standard range.
  Over a Neutral Gray or Black background, the viewer's bars turn dark.
  Each pane remembers its viewer tools with its tab, and new panes take the last set used.

## Sizes and information

- **On-demand folder sizes**: ask for a folder's size and Browsey measures it and every folder inside it in one pass.
  Where a size isn't known, the status bar offers *Calculate size*; a measured size has a refresh button beside it.
  Sorted by Size in List view, each row shows a bar for its size.
  Sizes you ask for go ahead of automatic ones, and measured sizes update in every window.
- **Available space**: the status bar says how much room is left on a disk at its top folder or when the disk is selected, or in every folder with *Show available space in every folder* in Settings → General.
- **Honest measurements**: folders that change while they are read are skipped, and unreadable folders count as empty (as in Finder).
  Changes made by other apps aren't measured until you click Calculate Size or refresh, and folders waiting their turn say "Waiting…".
- **No cost while browsing**: at first, nothing is measured while you browse with the Info panel closed, and a measurement never holds up opening a folder.
  With the Info panel open, selected folders inside your Home folder, the folder you're in with nothing selected, and apps anywhere are measured automatically (*Calculate folder sizes automatically* in Settings → General).
  Set it to *Always* to measure them with the Info panel closed too, or to *Never*.
  Changes made in Browsey update the sizes already measured, and an automatic measurement reuses the sizes inside a folder, so your Home folder's size comes back in moments.
  Calculate Size and the refresh button always measure everything again.
- **Activity indicator**: a ring at the end of the toolbar title fills during copies, moves, deletes, or size calculations.
  Click it to see every running and waiting task with a *Stop* button.
  It spins while a disk image opens, and shows `+N` when more tasks run or wait.
- **The Info panel (`⌘I`)**: docked in the window or in a window of its own (Show Info Panel in Its Own Window) that describes the frontmost Browsey window, with sections that fold and stay folded.
  It shows kind, exact bytes and size on disk, location (with a button to copy the path), tags, dates, permissions, download origin, and details for each kind of file:
  - **Photos**: dimensions, color profile, HDR, camera, lens, focal length (and 35 mm equivalent), exposure, compensation, mode, metering, white balance, flash, date taken, location, and the embedded RAW preview, plus **All Metadata…** listing every EXIF, TIFF, GPS, and IPTC field, each with Copy, and a filter.
  - **Other files**: movie length, PDF page count, app version and signer, disk format, a disk image's format, file system, capacity and encryption without mounting it, and alias or symlink targets.
  - **Several items**: summed up on one line per section.
  - **Copy anything**: each value shows in full on hover, and right-click ▸ Copy copies it whole.
- **Edit permissions in place**: click *Edit…* beside Sharing & Permissions to change owner, group and others access, the numeric mode, and the Locked and Hidden flags, for one or many items, with a single Undo.

## Keyboard and commands

<p align="center">
  <img src="screenshots/settings-shortcuts.png" alt="The Shortcuts section of Browsey Settings showing commands with dual keyboard shortcut slots and a search field" width="560">
</p>

- **Selection helpers**: *Select All* (`⌘A`), *Deselect All* (`⌥⌘A`), and *Invert Selection* act on the visible list (select the few files to skip, then invert to take the rest).
- **Full keyboard navigation**: `Tab` switches between tree and panes, `⌘↑` goes up a folder, `⌘↓` opens the selection, `⌃D` / `⌃U` move the selection half a page, and `⌃↩` opens the right-click menu beside the selected item in every view, the sidebar, and the Viewer.
- **Command Palette (`⇧⌘P`)**: lists every command with its menu location, shortcut, and a short description, with recently used commands first.
- **Two custom shortcuts per command**: give any command up to two shortcuts in Settings → Shortcuts, with a warning before taking a key from another command.
  A shortcut must use `⌘`, `⌃` or `⌥`, and `⌥` with a letter is enough.
  Search the page by name, or click the keyboard button and press keys to see which command has them.
  Only core system shortcuts (`⌘C`, `⌘V`, `⌘Z`, `⌘Q`, and the like) stay fixed.
- **The guide and the Quick Reference**: Help ▸ Browsey Help opens the guide on the web, and the first launch points to it.
  The built-in Quick Reference (Help ▸ Quick Reference) has a short line for each thing in the app, with the keys you set and links to the guide, and filters as you type.
- **What's new after an update**: the first launch of a new minor or major version says so once, and See What's New opens its notes on the guide.
  Browsey still connects to nothing: it only compares its version with the one that ran last.
- **About Browsey**: the version, its commit and the macOS version, with Copy Details for a bug report, and buttons to the website, the source on GitHub and Report an Issue.

## Looks and settings

- **Light, Dark, and Accent Color**: follow macOS or keep Light or Dark, with your System Settings accent or a color of your own.
- **Customizable toolbar**: choose View ▸ Customize Toolbar (or right-click the toolbar) to add, reorder or remove controls.
- **Middle-truncating menus**: long names in menus are shortened in the middle, so menus stay narrow.
- **Settings** has four pages: General, Previews, Files and Shortcuts.
- **Everyday preferences**: choose your text editor and terminal app, and which apps come first in Open With.
  Set what double-click and Return do, separately for the file views and the preview views.
  Choose whether disk images and extracted archives open in a new tab or window, how many items Open and Edit act on at once, and where new windows and tabs open.
  Turn on or off reopening your windows and tabs at start, and the marks on copied and cut items.

## With the rest of the Mac

- **Open With, Edit, Terminal and Copy Path**: open files in your chosen apps or your text editor (`⇧⌘E`), open the current folder in your terminal (`⌥⌘T`), and copy paths (`⌥⌘C`).
- **macOS Share**: share selected files by AirDrop, Mail, Messages, and other share extensions from the File menu, right-click menu, or toolbar.
- **Disk images and volumes**: disk images open in Browsey rather than in a Finder window, and disks eject from the sidebar or with `⌘E`.
- **Show in Finder**: shows the same selected item in Finder.
- **Aliases and symbolic links**: Finder aliases work and sort as in Finder (`⌃⌘A` makes an alias; *Show Original* `⌥⌘R` reveals the target).
  Symbolic links are drawn with a chain where an alias has the arrow.
  *Make Symbolic Link* makes one for Terminal, scripts and git, which don't follow aliases.
  *Make Relative Symbolic Link* makes a symbolic link that finds the item from where the link is, not from the item's full path.
  It keeps working when the link and the item move together: for example, when you rename the folder that holds both, copy it to another disk or zip it.
  A plain symbolic link breaks once the item moves, but an alias finds it again.
  *Make Alias In…*, *Make Symbolic Link In…* and *Make Relative Symbolic Link In…* make them in a folder chosen in the Move To box.
  All six are in File ▸ Aliases and Symbolic Links and the same submenu of an item's right-click menu.
- **Native system icons**: every file and folder shows macOS's own icons.
