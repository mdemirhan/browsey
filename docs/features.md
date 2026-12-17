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

- **A real folder tree** beside the file list: expand any folder's disclosure triangle to look inside without leaving where you are, or root the tree to a single folder while you work inside it.
  `⇧⌘H` returns to Home.
- **Type to filter the tree**: it shows the folders whose names match (Fuzzy or Contains; each tab keeps its choice), each with the folders above it, and the path to the folder you're in.
  It also searches the folders behind "N more", but not inside folded rows. Nothing opens until you press Space, Return or `→`, and `Esc` ends the filter and leaves you in the folder on screen.
- **Folder tree options**, toggled independently from the bar at the tree's foot, View ▸ Folder Tree, or the toolbar (the first two are on at first):
  - Fold branches you have left into a single row with a link back to where you were.
  - Shorten folders with many subfolders to the ones near your current path.
  - Keep parent folders pinned at the top as you scroll.
  - Show a pointer back to the current folder when it scrolls out of sight.
  - Expand a folder with a single click.
  - Show Favorites and Locations in their own section above the tree, or at its top.
  - A click or keyboard step in the tree waits to fold or shorten anything until your pointer or keyboard leaves the tree, so rows never jump under the cursor.
- **Favorites** above the tree, reordered by dragging, each with an icon of your choice from the system's symbols (right-click ▸ *Change Icon…*, searchable by name).
- **Locations**: Home, Macintosh HD, external disks and disk images with an Eject button, mounted servers, and the Trash.

### Jumping and history

- **Go To (`⌘K` or `⇧⌘G`)** lists the folders you visit most frequently alongside your Favorites, matching from a few letters, and finds the folders inside the one you're in by name too.
  Start with `/`, `~` or `./` to enter a folder or file path directly, with Tab completion;
  entering a file path opens its containing folder, scrolls to it and selects it.
  `⌘↩`, or a click with `⌘` held, opens the folder in a new tab instead, or for a file its folder with the file selected.
- **The path bar**: click any segment to jump there, click a `›` separator to list sibling folders at that level, or double-click the bar to type a path with live suggestions like Go To, starting from the folders inside the one shown.
- **Back and Forward** keep multi-step history: press and hold either button to pick from the folders it leads to.
- **The Go menu** includes Home, Documents, Desktop, Downloads, Library, Macintosh HD, Applications, and the Trash, matching Finder, with Finder's keys (`⇧⌘H` Home, `⇧⌘O` Documents, `⇧⌘D` Desktop, `⌥⌘L` Downloads, `⇧⌘A` Applications), each customizable in Shortcuts.
- **Live folder updates**: files added, renamed, or removed by other apps appear as they happen.

## Tabs, panes, windows and saved views

<p align="center">
  <img src="screenshots/icon-view-tabs.png" alt="A folder of photos in Icons view with a marquee selection box over ten items, inside a window with three tabs" width="900">
</p>

### Tabs and dual panes

- **Tabs**, up to 25 per window, each keeping its own folder, history, folder tree, view, sort order, and search.
  `⌘T` opens a tab on the folder you're in, with the same items selected and the list scrolled to the same place, and `⌘N` a window the same way; `⇧⌘T` reopens the last closed tab as you left it.
  With *New windows and tabs open in* in Settings → General set to Home, or to a folder you choose with Other…, new tabs and windows open there instead.
- **Two panes** in any tab (`⌘\`), each with its own folder, history, view, filter, and search.
  `⌃⌥C` (or `F5`) copies the selection to the other pane and `⌃⌥M` (or `F6`) moves it;
  `⌃⌘↓` opens the selected folder in a new tab, `⌥⌘↓` opens the selected folder in the other pane (or shows the selected file there in the Viewer), and `⌘U` swaps the two panes.
- **Duplicate Pane**, in View ▸ Panes and available as a toolbar button (with no key to begin with; one can be given in Settings → Shortcuts), opens a copy of the active pane beside it with the same folder, view, history, selection, and scroll, replacing the other pane if two are already open.
- **Working across panes**: `Tab` cycles through the folder tree, left pane, and right pane;
  `⌥`-click a folder in the tree to open it in the other pane;
  drag files straight across;
  right-click for the *Other Pane* submenu (or *Open in Other Pane* in a single-pane tab).
  Showing hidden files applies to both panes of a tab together.
- **Active-pane indicator**: a thin line along the top of the active pane stays bright while the pane has keyboard focus and dims when the sidebar or search field does.
- **Closing panes and tabs**: `⌘W` closes the active pane when a tab has two, or closes the tab when it has one, in every view, the Viewer included;
  `⌥⌘W` closes the entire tab with both panes.
  `⌘\` brings a closed pane back as it was.
- **Windows**, each with its own tabs: break a tab out into its own window, or merge all windows back into one.

### Saved views and session restore

- **Tab views**: save any chosen parts of a tab under a name — for example, two panes with List on the left and Preview Grid on the right, with or without their folders — and apply it to any tab from Layout or `⌥⌘1` to `⌥⌘5`.
  A tab view can also preserve the settings of every view (not only the active one; each view can be included or left out separately) and how search results display. A pane can start in the Viewer; closing the Viewer then shows the view you choose.
  Unchecked attributes stay as the target tab already has them.
  Any tab view can be set as the default for new tabs.
- **Window views**: save a multi-tab window, optionally keeping window size and panels.
  Each tab is kept as it is (its panes, folders, views, filters and divider, saved in the window view alone, with no tab view made for it), opens with a tab view, or opens as a plain new tab.
  Edit… changes what a tab kept as it is keeps, in Tab View Options.
  Layout ▸ Open Window View opens one in a new window, and Layout ▸ Open Window View in This Window in place of the current window;
  the first five can be given keys in Settings → Shortcuts.
  The Views window manages folder views, tab views, and window views in one place to reorder, rename, edit, or delete them.
- **Restore on launch**: optionally reopen your windows, tabs, and panes right where you left off.

## Search and filtering

<p align="center">
  <img src="screenshots/search-groups.png" alt="Search results for trip in a project, grouped under the relative folder each result lives in: app › src › components, app › src › pages, and app › tests" width="900">
</p>

### Disk-walking search

- **Search as you type**, walking the disk directly under the current folder by filename or full path, in plain text, glob, or regular expression mode.
  One click widens the scope to Home, the disk the folder is on, or the whole startup disk.
- **Plain text matching** ignores case and accents: `resume` finds `Résumé`.
- **Search options** (the magnifier's menu, or Options in the results bar), each pane's own: match names or full paths, Plain Text, Glob or Regex, and Search Subfolders and Skip .git Folders (both on at first).
  Hidden files are searched while the list shows them (`⇧⌘.`), or when a condition asks for them (`is:hidden`).
- **Structured conditions** typed directly in the search field, tinted as you type, alongside a filename or on their own (`kind:pdf size:>10mb modified:week`):
  - **Kind & type**: `kind:pdf` (matching the Kind column), `category:code` (broad Category groups), `ext:docx`, `ext:none` (no extension).
  - **Size & dates**: `size:>10mb`, `modified:7d`, `created:`, `added:`, `opened:`.
    A size without `>` or `<` matches a range set by its last digit (`1mb` covers 1 MB up to 2 MB), `>=` and `<=` are inclusive (`size:>=1mb`, `modified:>=2026-03`), `7d` means within the last seven days, and `>7d` means older than seven days.
  - **Tags & attributes**: `tag:red`, `color:red` (tag color regardless of name), `owner:me` (or username/UID), `perm:755` (numeric or symbolic with `?` wildcards like `?5?` or `???r-x???`), `from:github.com` (download origin).
  - **State flags**: `is:` and `not:` accept `file`, `folder`, `alias`, `link`, `hidden`, `locked`, `readonly`, `executable`, `empty`, `tagged`, `cloud` (not downloaded from iCloud or another cloud provider — matching never triggers a download), `downloaded`, and `broken` (broken symlink or alias).
  - **Directory pruning**: `skip:node_modules` excludes matching folders case-insensitively anywhere in the tree.
  - **Logic & quoting**: spaces require all terms, commas give alternatives (`tag:red tag:blue` vs. `tag:red,blue`), `!` negates (`kind:!pdf`, `!draft`), and double quotes preserve spaces (`"annual report"`, `tag:"To Do"`).
- **Suggestions and Advanced Search**: a dropdown under the search field suggests keywords, values, and Syntax Help, and the magnifier menu lists every condition.
  The search field widens to 380 pt while focused, and wider still for long queries.
  **Advanced Search… (`⌥⌘F`)** opens a larger sheet that explains how the query reads and lets you click conditions in.

<p align="center">
  <img src="screenshots/advanced-search.png" alt="The Advanced Search sheet showing a multi-condition query (ext:swift,json modified:30d skip:fixtures) with syntax tinting, a plain-English breakdown, and clickable condition chips" width="900">
</p>

- **Cheap-first evaluation**: metadata not present in a directory listing is read only for items that passed earlier checks, cheapest first, without ever opening file contents.
  Results narrow after a short pause in typing rather than on every keystroke.

### Working with search results

- **Group and sort results** by folder, name, kind, category, date, size, or tag.
  Dates, sizes, and tags are read in the background whenever results are grouped or sorted by them.
- **Results in any view**, keeping their own columns, sizes, and sort order per pane separate from normal folders, plus a built-in filter field to trim results by name or folder without re-searching.
  Search stops at 50,000 results.
- **Independent per-tab searches**: each tab keeps its own search running in the background while you work elsewhere, `⇧⌘R` (File ▸ Reveal in Folder) jumps to the selected result in its folder, and Edit ▸ Show Last Search Results brings back the previous result set.
- **Stable results**: items you move away or delete leave the list, items you rename stay in place, and items a copy or move puts inside the folder searched show a *Search Again* prompt instead of resetting your list unexpectedly; changes made by other apps show when you search again.

### Filtering the current folder

- **Type to filter** right in any file list — no field to click first.
  **Fuzzy** keeps names containing your letters in order with matches highlighted;
  **Contains** keeps names that have exactly what you typed, as one run of letters.
  Backspace edits what you typed, Space still opens the Viewer and `⇧Space` types a space (if you remove Space's shortcut in Settings → Shortcuts, Space types a space), `Esc` restores the full list, and `⌘F` turns your typed filter into a subfolder search.
- **The Filter Bar (`⇧⌘F`, or the toolbar funnel)** narrows the folder by tags, star ratings, category, date and extension, and by names you add to it (to show or to hide). You can choose several values in each menu, and each value shows how many items choosing it would leave.
  - **Rating** lists the exact ratings, from `★★★★★` down to `★`, then Unrated and Rejected, where the folder has pictures.
  - **Date** starts with Today, Yesterday, Previous 7 Days and Previous 30 Days, then lists years, months or days, depending on how many of them the folder's dates fall in. A year opens to its months and a month to its days, by the arrow beside it or the → and ← keys. Uncheck a month inside a checked year to leave it out: "2022 except June".
  - A picker at the top of the Date menu chooses which date it reads: Date Modified, Date Created, Date Last Opened, Date Added or Date Taken. Each pane keeps its own, and a new tab takes it.
  Active filter choices follow you across folders, persist across quits, and are captured by tab views;
  hiding the bar pauses filtering while remembering your selections for when you open it again.

## Copying, moving and undoing

### Cut, copy, gather and paste

- **True cut, copy, and paste** (`⌘X`, `⌘C`, `⌘V`) across tabs and windows.
  Cut and copied items stay visually marked, and a toolbar button counts and lists them.
- **Gather across multiple folders**: *Add to Copied Items* (`⌃⌘C`) and *Add to Cut Items* (`⌃⌘X`) append to the clipboard instead of replacing it.
  A single `⌘V` copies the copied items and moves the cut ones, as one Undo step;
  *Move Items Here* (`⌥⌘V`) moves everything on the clipboard regardless of how it was added.
  The clipboard popover (the toolbar's Clipboard button) separates cuts from copies and switches any item between cut and copied with a click.
  When you add an item with the same name as one already gathered, you choose right away: keep both (the new one pastes under a different name), replace the earlier one, or don't add it. A gathered clipboard replaced by a normal Copy or Cut can be restored.
- **Clipboard hygiene**: a paste that moves items clears everything it pasted (copies included), leaving only skipped or failed items so you can retry.
  Items renamed or moved inside Browsey stay tracked on the clipboard;
  items deleted or moved externally come off with a notice.
- **Works with the Mac's clipboard**: files you copy or cut in Browsey paste in Finder, Mail and any other app, and files copied there paste in Browsey with `⌘V` (`⌥⌘V` moves them, as in Finder).
  Finder can't cut files, so files cut in Browsey paste in Finder as copies. Press `⌥⌘V` in Finder to move them instead.
  When you remove items from the Clipboard list, rename them, paste or clear the clipboard, Browsey also updates what other apps paste, unless something else has been copied since.
  Copying text or a picture never takes your files off Browsey's clipboard; the Clipboard popover then says they paste only in Browsey and offers *Copy Again for Other Apps*.
  A gathered batch replaced by a copy, in Browsey or another app, can be put back, and a red dot on the Clipboard button and on the list's *Put Back* row shows while it can.
  Browsey looks at the Mac's clipboard when you switch to Browsey, open a menu or paste, never in the background, and in a way that doesn't make macOS ask for permission.

### Paste as File and Copy Contents

- **Paste as File (`⇧⌘V`)** saves an image or text copied in another app (such as a screenshot or snippet) as a new file in the folder on screen and opens its name for editing. If you press `⌘V` when the clipboard holds an image or text but no files, Browsey says so and shows the key for Paste as File.
- **Paste as File into a specific folder**: right-click a single folder in the file list, a folder tree row, or a Favorite and choose *Paste Image as File into Folder* or *Paste Text as File into Folder* (under *Paste into Folder*; omitted in search results, the Trash, aliases, and packages).
  If that folder is not shown in a pane, the window stays where it is and a toast reports where the file was saved with a *Show* button;
  `⇧⌘V` always writes into the folder on screen regardless of selection.
- **Format preservation and safety**: Paste as File keeps PNG, JPEG, HEIC, and GIF in their original format (TIFF-only images save as PNG), prefers text when a copy carries both image and text, and prompts before writing content marked private by a password manager.
- **Copy Contents (`⇧⌘C`)** places a selected file's image (up to 100 MB) or text (up to 10 MB) onto the system clipboard for other apps.
  It asks before copying files likely to hold secrets (such as `.env` or private SSH keys) and marks them concealed for clipboard history managers.

### Conflicts, safety and Undo

- **Clear conflict resolution**: before overwriting anything, choose per item (*Skip*, *Keep Both*, *Replace*, or *Merge* for folders) or for all conflicts (*Skip*, *Add Missing* (which pastes only what the destination doesn't have yet), *Keep Both*, *Replace if Newer*, or *Replace All*).
  Each item takes two lines: its name, then what happens to it in a colored word (Adding, Skipping, Keeping both, Merging, Replacing) and the size and date of the one being pasted and of the one already there, whatever you choose, with an arrow after the newer one.
  Where both are kept, the new name follows the name ("notes.txt → notes copy.txt").
  A merged folder says what goes into the folder already there, and a replaced one what goes to the Trash with it.
  The top of the sheet counts how the files of the same name compare, and the footer counts what will go to the Trash, including what is inside folders.
  The sheet grows wider with the window.
  Every replaced item goes to the Trash rather than being destroyed.
  On a disk without a Trash, the sheet says what will be deleted, and you're asked before anything is.
- **Replace if Newer**: updates a backup cleanly by merging matching folders and replacing a file only when the one being copied is newer.
  Offered on APFS, HFS+, exFAT, and SMB (omitted on FAT, whose timestamps can drift by an hour).
- **Safe writes**: cross-disk moves verify each copy and sync to disk before removing the original, and a Replace interrupted by a quit or crash resumes cleanly on next launch.
- **Undo and Redo (`⌘Z`, `⇧⌘Z`)** cover renames, moves, copies, folder merges, tags, Move to Trash, New Folder, New Folder with Selection, Compress, Extract, Convert Images, and Paste as File, one step at a time.
  An optional toolbar button lists the undo stack.
  A step that can't be undone (such as Empty Trash or a move to another disk) doesn't block Undo: Undo says once why that step can't be undone, then goes on to earlier ones.

### Everyday file actions

- **Standard Finder commands**: *Move To* (`⇧⌘M`, with a fuzzy folder picker), *Duplicate* (`⌘D`), *New Folder* (`⇧⌘N`), *New Folder with Selection* (`⌃⌘N`), *Move to Trash* (`⌘⌫`), *Delete Immediately…* (`⌥⌘⌫`, for items in the Trash, always asking first), and *Empty Trash…* (`⇧⌘⌫`).
- **Create missing destinations on the fly**: typing a nonexistent path in *Move To* or *Extract To* creates the folder when you press Return a second time; creating the folder is its own Undo step, separate from the move.
- **New File and Templates**: create an empty text file or start from any file in your Templates folder (to add a template, right-click a file and choose *Save as Template*, also in File ▸ New File; File ▸ New File ▸ Open Templates Folder shows the folder);
  the new file opens inline for naming.
- **Drag and drop** inside Browsey and with Finder or other apps in both directions, following Finder's rules: `⌥` copies, `⌘` moves, and hovering over a folder springs it open. Dropping items on an alias or symbolic link to a folder puts them in the folder it points to, such as the Applications link beside an app on a disk image.

## Renaming

- **Inline single rename** with Return, as in Finder, or `F2` (Settings → Files → Opening Files can make Return show the file in the Viewer instead);
  the edit field expands to fit long filenames as you type.
- **Batch rename** for multiple selected items (Return or `F2` with several selected): Replace Text, Add Text, Format (counters, custom text, or dates), and Change Case, with a live before-and-after preview of every filename.
- **Regular expressions, Date Taken, and presets**: Replace Text supports regular expressions, photos and movies can be named using the date they were taken, and recurring rename rules can be saved as presets. An item without a date taken keeps its name, and the preview says why.
- **Collision rules**: when a target name already exists, choose whether to add a number, skip those items, or rename none.

## Archives and images

- **Compress** creates a Finder-compatible zip beside the selection, preserving macOS extended attributes and resource forks in `__MACOSX`.
- **Extract and Extract To**: unpacks zip, tar (plain, gzip, bzip2, or xz), 7z, RAR, xar, and single files compressed with gzip, bzip2, or xz right inside Browsey.
  Opening an archive extracts it in place and reveals the output without launching another app.
  Single-item archives extract that item directly;
  multi-item archives extract into a folder named after the archive.
- **Encodings and security**: non-UTF-8 zip filenames (such as Windows zips from Japanese, Chinese, Korean, or Western European systems) are decoded automatically, internet quarantine attributes are preserved on everything extracted, and for a password-protected archive, Browsey says it can't open it and that Archive Utility can.
- **Convert Images**: batch-convert selected images to JPEG, HEIC, PNG, TIFF, or AVIF, at Actual Size or scaled down (longest side, percentage, or custom width and height — never upscaled), with options to keep or strip metadata and GPS location.
  Converted copies are saved beside the originals or into another folder you choose (numbered if needed), never modifying the originals;
  transparent images converted to JPEG receive a white background, and animated images export their first frame.
  Several images are converted at once, so a large batch finishes several times sooner.
- **Cancelable and undoable**: compression, extraction, and image conversion can all be stopped mid-way and reversed with a single `⌘Z`.

## Views

### File views and folder views

<p align="center">
  <img src="screenshots/folder-view.png" alt="A project folder in List view grouped by Date Modified under Today, Yesterday, Previous 7 Days, and Previous 30 Days, with the Folder View Options popover open" width="900">
</p>

- **Icons** displays Quick Look previews for photos, PDFs, and documents at your chosen size.
  Settings → Previews toggles previews on or off by file kind so code or text files can show plain icons instead.
- **List** includes Name, Date Modified, Size, and Kind by default, plus optional Category, Date Created, Date Added, Date Last Opened, Date Taken, Tags, and Permissions columns.
  Right-click any header (or open View ▸ Columns) to toggle columns, drag headers to reorder them, and resize widths independently per pane.
- **Compact List** packs large folders into multi-column lists of names.
- **Viewer (`⌘6`)** shows the selected file large over a filmstrip of the folder, as a sixth view: see [The Viewer](#the-viewer).
- **Continuous sizing**: adjust icon size, Compact List column width, or preview scale per pane with the status bar slider or `⌘+`, `⌘−`, and `⌘0`.
- **Per-folder views (`⌘J`)**: give any folder its own view, sort order, grouping, and each view's own options, each kept on its own (the icon size, the List's columns, the Compact List's width, each preview view's size, captions, background and sidecars, and the Viewer's Several Shown captions, filmstrip, background, sidecars, Read or Edit, picture tools, pointer tool and RAW files) — for itself or for all subfolders inside it — without writing hidden files into your folders.
  Each View's Options shows one view at a time, picked by its icon. A check on a view's icon means the folder keeps all of that view's options, and a dash means it keeps some. Each line of a preview view's or the Viewer's options has its own checkbox, so a folder can keep, for example, just the Viewer's background, its picture tools or how RAW files show. A folder that opens in the Viewer says which view closing the Viewer goes to (Icons if none is set), and closing the Viewer doesn't count as an unsaved change. ⌘6 and Space switch the pane to the Viewer without changing the folder's view.
  Edits preview immediately and save only when you choose Save (or Layout ▸ Update Folder View).
  A small status-bar icon indicates when a folder has a custom view and opens its options;
  Layout ▸ Manage Folder Views… lists, opens, and clears saved folder views.

### Photo browsing: Preview Grid and Preview Rows

<p align="center">
  <img src="screenshots/preview-grid.png" alt="A folder of photos in Preview Grid view, each showing its filename and shutter speed, aperture, and ISO underneath, with one selected" width="900">
</p>

- **Preview Grid (`⌘4`) and Preview Rows (`⌘5`)** let you browse pictures at any size from 64 to 512 pt via the slider, `⌘+` / `⌘−`, or trackpad pinch.
  **Preview Grid** places each item in a uniform square with captions for fast picking;
  **Preview Rows** keeps every picture uncropped in its natural aspect ratio, filling edge-to-edge rows; only a panorama wider than 8:1 or a strip taller than 3:1 fills its place with its middle.
  In both, a picture is shown at most twice its size in pixels, or as large as an icon if that is larger, so a small image stays sharp instead of filling a row; it then keeps its name below it.
  A thin picture, such as a panorama in Preview Grid or a one-pixel strip, is selected by clicking on it or near it: its clickable area is at least a third of the row or square thick, and never under 32 pt.
  Movies are laid out at their own shape (portrait phone clips upright) from the start, so rows don't move as their previews come.
  Each mode remembers its own size, captions, background, and sidecar preference.
- **Captions and badges**: show None, Name, or Details (exposure settings `1/250 s · f/8 · ISO 100` for photos, or size and page count for PDFs), placed under or overlaid at the foot of each thumbnail; Preview Grid and Preview Rows both start with the name below each picture.
  With *Show the format on pictures* turned on in Settings → Previews (off at first), in a folder with pictures in more than one format, each picture shows its format (RAW, JPG, HEIC); Finder tags appear as colored dots.
- **Fast loading and disk cache**: each tile displays the picture's average color immediately and fades the image in over it.
  Photos and camera RAWs (via their embedded JPEG) are read directly and cached on disk (1 GB by default, or up to 2 GB with *Use more memory, disk and processor for speed* set to More in Settings → General), so revisited folders appear instantly even after relaunch.
  Documents, videos, and cloud-only files display Quick Look previews.
- **Background Behind Pictures** (View menu, status-bar options, toolbar view menu): choose Window, Neutral Gray (18% gray), or Black per preview mode;
  the Viewer has its own.
- **Sidecar Files** (View menu, status-bar options, toolbar view menu): show editor sidecars (XMP, Lightroom's ACR, AAE, and related formats) as separate files, or fold them into their paired photos. Preview Grid, Preview Rows and the Viewer's filmstrip each have their own choice (Fold into Pictures at first in all three).
  A sidecar you select on its own in the List stays in view when you switch to one of those views: press Space on an XMP to open that XMP in the Viewer.
  It folds away when you leave the view or go to another folder.
  Folded photos display an XMP badge and automatically carry their sidecars when copied, moved, renamed, moved to the Trash, or dragged out to Finder or another app.
  A sidecar shared by a RAW and its JPEG stays with whichever is left: moving or renaming only one of them takes a copy of the sidecar with it, and moving one to the Trash leaves the sidecar with the other.
  Search results have their own Sidecar Files choice. When sidecars are folded, each picture found brings its sidecars with it, even though they didn't match the search.
- **Ratings from Lightroom, Capture One, Bridge and others**: the stars and rejections written in a photo's XMP (its sidecar or its own) show at each picture's bottom left in Preview Grid and Rows, in the viewer's bar, Compare's captions and the info over a picture; labels, keywords, title, caption, creator and copyright are in the Info panel's Rating & Keywords. They are read, never written.
- **Several at once**: select several items and the Viewer shows them side by side, up to twelve, laid out in balanced rows so the smallest picture is as large as it can be; past twelve, the last place says "and N more…" and turns the page. Pictures are drawn, PDFs, documents and movies show their preview, folders and apps their icon. The arrows and a click choose the current picture, `⌫` or the ✕ on a picture takes one out of the selection (the rest slide to fill the room), and the tag keys, `⌘⌫` and the menus act on everything selected. The zoom (`⌘+`, `⌘−`, `⌘0`, `⌘9`, `Z`) zooms them together with Sync Pictures on, and Exposure Warnings, Focus Peaking, the focus point, Scores and `J` apply to every picture.
- **Sync Pictures (`L`)**: when pictures are shown together, in Compare or with several selected, zooming or moving one zooms or moves the others too. It is on at first; turn it off to move each picture alone. Holding `⌥` does the opposite for one click or drag.
- **Zoom to Next Face or Subject (`D` or `⇧Z`) and Previous (`⇧D`)**: the eyes of each face in turn, round and round, at the picture's current zoom (a fitted picture zooms to the zoom last chosen in the pane, 100% at first), found on your Mac by macOS's image analysis, showing a brief floating notice at the bottom right and "Face 1 of 3" in the status bar while zoomed; a picture with no face goes to its subjects instead, the largest first, showing "Subject 1 of 2 · no faces" the same way. In Compare and with several shown, with Sync Pictures on, every picture goes round its own faces in step, one press at a time.
- **Focus Peaking (`⌃P`)**: the edges in focus marked in green over the picture, at any zoom.
- **Focus Point (`A`)**: yellow brackets where the camera focused, as Sony's ARWs and JPEGs, Canon's CR2s and JPEGs and iPhones record it (read from the file's header, never its pixels); the status bar says when a file records none, or comes from a camera whose point isn't read (Nikon, Fuji, Canon's CR3). **Zoom to Focus Point (`⇧A`)** zooms there at the zoom `Z` uses, every picture to its own in Compare and with several shown; with none, a notification says which of the two it is. `D` / `⇧Z` and `⇧A` pressed just after stepping wait for the picture to show, then zoom.
- **Scores (`Q`)**: how sharp a picture is where it matters (across the eyes of its largest face, else where the camera focused), its faces with their quality and the ones with an eye closed in orange, and its overall quality as macOS rates it. Scores are worked out on your Mac, only for the pictures on screen, each once and four at a time. They show as a panel at the top right, one line on each picture with several shown, and "Sharper" on the sharper of Compare's two.
- **Pointer tools, one at a time**: what a click on a picture does. With none, a click only selects and a double-click zooms. The **Zoom Tool** zooms with a single click, as `Z` does. **Select Area (`M`)** draws an area on the picture, with its size in the picture's own pixels shown beside it, to move and resize by its handles; `⌘C` (or Copy Selected Area in its right-click menu) copies that part at the file's full resolution, rotated as shown; a double-click inside the area, `Z` or Zoom to Area zooms so it fills the pane, and that zoom becomes the one `Z` goes to afterwards; `⌘A` switches to Select Area and selects the whole picture. **Live Text** selects the text in the picture. Each pane keeps its pointer tool, and Folder View Options and Tab View Options have a Pointer Tool line.
- **Live Text (`T`)**: the text in the picture shown is found on the Mac, every line outlined, to select with a drag, or all of it with ⌘A, and copy with ⌘C or Copy Selected Text at the top of its right-click menu; click a date, address, phone number or link in it for what you can do with it. While on, an accent banner under the Viewer's header shows whether Live Text is scanning, found text (with a one-click Copy All Text link) or found none, with a close button to turn it off even if its toolbar button is hidden. Nothing leaves the Mac: no Look Up, no Translate. It works on a single picture, not with several shown or in Compare; nothing is analyzed while it is off.
- **Other apps' sidecars** are read too: RawTherapee's rating and color label show with the other ratings, and the Info panel names the app that edited a picture (from a Photos, DxO or ON1 sidecar) and where a drone movie was shot (from its flight log).
- **RAWs rotated in Lightroom or Bridge show rotated** everywhere: the rotation their sidecar records replaces the camera's, in the previews, the viewer, the Icons view and the filmstrip, and in the images Convert Images makes from them.

### Grouping, sorting and tags

- **Grouping in every view**: group by name, dates (including **Date Taken** by day with item counts, and No Date Taken for items without one), size, kind, category, or tag, with items sorted inside each group and an option to reverse group order.
  Search results can group by folder too, and folder views remember grouping.
- **Sorting**: sort by name, Date Modified, Date Created, Date Last Opened, Date Added, Date Taken, size, kind, category, or tags, with optional *Folders First* (also in the toolbar's Sort menu) and hidden files toggled on `⇧⌘.` (or from the toolbar's view menu).
- **The selection stays through a new order**: sorting or grouping another way keeps what is selected, and scrolls to it in its new place.
- **Locale-aware names and dates**: names sort naturally according to your language (`file2` before `file10`), macOS document packages (such as Keynote files) appear as single items, and recent dates read naturally ("24 min ago", "Yesterday, 6:03 PM").
- **Finder tags**: shown as colored dots, by name in the Tags column, in tooltips, and in the Info panel.
  Assign tag colors from the File or right-click menu, or open **Tags…** to apply or remove any named tag on your Mac (with mixed-state dashes across multi-selections).
- **Tag keys**: `⌃1` to `⌃7` put Red, Orange, Yellow, Green, Blue, Purple and Gray on the selection from the start, and `⌃0` removes all tags; change the seven tags and their keys in Settings → Shortcuts → Tags, where *Tags…* and *Remove All Tags* take their keys too.
  Pressing a tag key adds that tag to any selected item that lacks it (never un-tagging) in one Undo step, in every view, including the Viewer, with one item shown or several.
  *Remove All Tags* in the File menu clears tags the same way with its own shortcut.
  Each tag key and *Remove All Tags* can also have a second key that works only in the Viewer, which may be a plain letter, and *Show Next File After a Tag Key* advances automatically after each press.

## The Viewer

### A sixth view

- **The Viewer (`⌘6`, View ▸ as Viewer, or the toolbar's view control)** is a way of showing a folder: the selected file large, the folder's items in a filmstrip under it, and one selection, the same in every view.
  Switch to another view (`⌘1`–`⌘5`) and the selection is still there; a folder, a tab view or a window view can keep the Viewer, so a shoot's folder opens in it.
  It works over search results too.
- **`Space` opens it**: `Space` (Open in Viewer), and Return or a double-click when set to Show in Viewer, switch the pane to the Viewer with the file already drawn; `Esc` goes back to the view you were in. However you open it, the Viewer is the pane's view: Remember View, a folder's Keep box and Save Tab View keep it, and a new tab, window or pane opened from it starts in it, on the same file.
  Quick Look stays on `⌘Y` (or give `Space` to Quick Look in Settings → Shortcuts).
- **Selecting shows the item**: `→` and `←` select the next and previous item of any kind, including folders; `⇧→` and `⇧←` extend the selection, even while a text file is shown; with several selected, they show together and the arrows move among them ("3 of 12 selected"). With nothing selected the Viewer says so, and `→` shows the first item.
  `Esc` goes back a step at a time (a find bar, Edit, Compare, then the view before: the folder's own view where it has one, otherwise the view the pane was in, or Icons), and Back and Forward go between folders. `⌘W` closes the pane.
- **`⌘A`**: with one file shown, it selects all of its text, a PDF's, a document's, the text Live Text found in a picture, or the whole picture as Select Area's area, ready for `⌘C`; with several shown together, or nothing selected, every item in the filmstrip. Over a movie, a sound or a folder's card there is nothing to select.
- **The filmstrip** shows the list's items in the list's order, with your filters and your hidden-file and sidecar settings applied, and the selection ringed.
- **Size and names in the filmstrip**: drag the filmstrip's inner edge (its top edge when it's at the bottom) to make its pictures bigger or smaller, the size shown in the status bar as you drag, and show each item's name below it: View ▸ Captions ▸ Filmstrip ▸ None (at first), One Line or Two Lines, also in the status bar's options and the toolbar's view menu, selected items' names on the accent color; hover over a picture for its full name. Each pane keeps its own, and a folder's view or a tab view can keep them too.
  Click, `⌘`-click and `⇧`-click select (a click on one of several selected selects it alone); folders are in it too, and a selected folder shows a card with its item count and an Open button, which goes into the folder and stays in the Viewer.
  A double-click in the filmstrip opens what a list's double-click opens (a folder goes in, an app launches, an installer, a disk image, an archive or a script opens); on a picture or any other file the Viewer shows, it follows the Preview Grid and Rows setting in Settings → Files → Opening Files: with Show in Viewer (the default) it does nothing, since the file is already shown; with Open with Its App it opens the file in its app. `⌥`-double-click does the other action once. Return on any card does what its button does. Items cut or copied show their mark in the filmstrip.
- **The filmstrip at the bottom or on the right**: run it down the Viewer's right side rather than along the bottom, which leaves a wide photo more of its height and puts names under the pictures without making the strip any wider: At Bottom (at first) or On Right under Filmstrip in the status bar's options and the toolbar's view menu, Filmstrip at Bottom and Filmstrip on Right in the Viewer's `⋯` menu and the command palette. Its left edge then sizes it. Each pane keeps its own, and a folder's view or a tab view keeps it on its Filmstrip line.
- **The Viewer closes in another folder, or goes with you**: going to another folder in any way (the tree, the path bar, a folder's card, Return on a folder, Enclosing Folder, Back and Forward, a favorite) leaves the Viewer. The new folder shows in its own saved view if it has one (which may be the Viewer), or else in the view the pane had before the Viewer. Following the other pane, Open in Other Pane and a link to a file stay in the Viewer. To keep the Viewer as you go from folder to folder instead, turn off Settings → General ▸ Close the Viewer when opening another folder: it then goes on into every folder, except one whose own saved view is another, which shows that view (`⌘6` or `Space` brings the Viewer back there). `Esc` in the Viewer shows the folder's view, with the keyboard where it was, in the list or the folder tree (if you typed a filter in the tree, `Esc` ends that first). Search results remember their Viewer separately: a folder opened from results in the Viewer shows in its own view, Back brings the results back in the Viewer, and clearing the search brings the folder back in the view it had before the search. Reveal in Folder on a search result opens its folder in the view you were in, without changing the view search results use.
- **Commands act on the selection**: Rename (in a dialog), Duplicate, tags, Move to Trash, Copy, Share, Get Info; Paste and New Folder go into the folder shown; Sort By, Hidden Files and folder views work; Reveal in Folder (`⇧⌘R`) goes back to the view before with the item selected.
  With several shown, and in Compare, they act on everything selected.
- **The status bar**: the selection's count and size on the right; on the left, what the item on screen is (a picture's size and zoom, a PDF's page, a text's line and format).
- **Right-click menus are the list's**: on the filmstrip, for what is selected (or the item right-clicked, selected first), and the folder's menu on its empty part; on the large area, for the file shown, with Rotate and Compare's commands above them, and Copy Selected Text, Rows or Area at the top over what is selected in the file shown, the file's own Copy named Copy File beside it, and the folder's menu where no item shows. Quick Look and Share open from the item's thumbnail in the filmstrip.
- **`⌘C` copies what is selected in the file shown, or the file**: the text selected in a text, a page, a PDF, a document or a picture (Live Text), a table's or a JSON tree's rows, or a picture's area; with nothing selected, the file itself.
- **Drag and drop**: drag from the filmstrip to move or copy what is selected; drop files on the Viewer to put them in the folder shown, or on a folder in the filmstrip or a folder's card to put them in that folder.
- **Filters in the Viewer**: the Filter Bar (`⇧⌘F`) narrows the filmstrip too, and a name typed in another view shows in the bar, with an ✕ to clear it and + to keep it as a filter.
  Letter keys in the Viewer are tool shortcuts, so typing doesn't filter there.
- **Its own captions, background and sidecars**: View ▸ Captions (under several items shown together, headed "Several Shown": none, the name, or the name with the details, under each or over its foot; names under at first), Background Behind Pictures (Window, Neutral Gray, Black) and Sidecar Files (folded into their pictures at first) are the Viewer's own, kept with each pane, by a folder's view (the Viewer's options in Folder View Options, in any view, which keeps the filmstrip, Read or Edit, the picture tools, the pointer tool and how RAW files show too, each line on its own) and by a tab view (the Viewer's options in Tab View Options). The status bar's options button has them too. The folder view's symbol stays at the right of the status bar in the Viewer, with its dot when a change made there waits for Save.

### Two panes: Follow and Open in Other Pane

- **Open in Other Pane (`⌥⌘↓`)** shows the selected file in the other pane's Viewer, opening a second pane if there is only one.
- **Follow**: a Viewer in the other pane, with Follow on in its bar, shows what this pane selects as you move through the list, going to its folder if needed, including while editing (asking before leaving unsaved changes).
  One pane follows the other at a time.
  Tab views and relaunches keep it.

### Code, Markdown, PDFs and documents

<p align="center">
  <img src="screenshots/markdown-pane.png" alt="A project folder on the left with README.md selected, and the right pane rendering the Markdown with headings, bullet points, a table, and numbered steps" width="900">
</p>

- **Syntax-highlighted code and in-place editing**: highlights nearly 80 languages and formats, including embedded scripts/styles inside HTML, Vue, Svelte, and Markdown code blocks. A line longer than 20,000 characters, as in a minified file, is shown without colors and gets no automatic indent after a bracket, so typing in it stays quick.
  Switch between Read and Edit with the bar's button, Return or `Esc`; the next file opens in the same mode. `⌘S` saves in the background, so a slow or stalled network share never freezes the app (the bar says *Saving…* while it takes long). Read mode scrolls smoothly with the arrow keys, `⌘↑` and `⌘↓` go to the top and the end, and Browsey asks before discarding unsaved edits.
  In Edit, the line with the caret is shaded from where its text starts, and its line number is drawn brighter than the others in a dark theme and darker in a light one.
  Editing keeps your place: Return keeps the line's indent and continues a list (`-`, `*`, `+`, `•`, numbers counting up and `- [ ]` checkboxes, in Markdown, plain text, logs, reStructuredText, AsciiDoc, Org and Typst, and `>` quotes in Markdown, plain text and logs).
  Return on an empty item ends the list, or takes a nested one a level out.
  In code (and CSS, YAML and TOML), Return after `{`, `[` or `(` (or `:` in Python and YAML) goes a level deeper, between a bracket and its closer puts the closer on its own line, and a closing bracket typed alone on a line lines up with the line that opened it; brackets inside strings and comments are left alone.
  Tab and `⇧Tab` indent and outdent the selected lines or nest a list item, and Tab types spaces in a file indented with spaces.
  Backspace takes back a level of those spaces, or the list marker just before the caret.
  `⌥Return` and `⌥Tab` type a plain line break and tab.
  Files are read as UTF-8, UTF-16 or UTF-32 by their byte-order mark, and older Western files as Windows Latin 1, saved back the same way.
- **Rendered Markdown**: links go to headings, local files (selected in the Viewer) and folders; web links open in your browser and email links in your mail app; a link that opens any other app asks first.
  Scroll with arrows, Space, or page keys;
  press Return to jump into Edit mode at your reading line, and `Esc` to go back to reading at the same spot.
  The Source or Preview choice belongs to the pane: the next Markdown file opens the same way, kept with the pane in a saved tab.
  Local images render inline;
  remote web images are never fetched for privacy and display their alt description instead.
  Even a very large Markdown file is laid out in the background, so the window never waits for it.
- **HTML, SVG, CSV and JSON previews**: these also open in Preview, with Source a click away and the same Source or Preview choice as Markdown.
  An HTML page shows as a browser draws it, with its own style sheets, pictures and fonts from beside it, but nothing is fetched from the web and none of its scripts run; links open local files in the app and web pages in your browser.
  An SVG drawing is fitted to the pane on the background behind pictures and zooms like a picture (`⌘+`, `⌘−`, `⌘0` for its own size, `⌘9` to fit).
  CSV and TSV files are tables, the first row as the columns' titles, numbers aligned right; semicolon-separated files from European spreadsheets are recognized, and Copy copies the selected rows as tab-separated text. `⌥→` and `⌥←` scroll a wide table a column sideways, and a table of hundreds of columns scrolls as smoothly as a narrow one.
  JSON (and JSONC, JSON5 and JSON Lines) is a tree that keeps the file's order, with `⌥→` and `⌥←` to open and close items, and Copy copies the selected rows as JSON with their names; JSON that can't be read says the line and column where it goes wrong.
  In a table or a tree, `⌃D` / `⌃U`, Page Up / Page Down, Home and End move the selected row; with nothing selected they scroll.
  Return edits the source, and `Esc` shows the edits in the Preview before they are saved; `⌘F` finds in the page, the table's cells or the tree's names and values.
- **PDFs, Office documents, presentations and media**: keyboard-ready immediately on open, with smooth scrolling, `↑`/`↓` for presentation slides, `⌥←`/`⌥→` for panning wide pages or seeking five seconds in audio/video, `Space` to play/pause media (muting one movie or sound keeps the next ones muted while the Viewer is open), Go to Page (`⌥⌘G`), zoom (`⌘+`, `⌘−`, `⌘0`), and Zoom to Fit (`⌘9`, kept as you step to the next file).
  `⌘F` searches with highlighted matches in text, PDFs, Word, Excel, OpenDocument, RTF (rendered formatted), and the Markdown, HTML, CSV and JSON previews, and text can be selected and copied from PDFs and Word files; spreadsheets and Keynote documents can be read but not selected or copied from.
- **Action cards for non-previewable items**: apps, installers, disk images, archives, web links, and aliases show their icon, metadata, key detail (app version, URL, or alias target), and a primary action button (*Open*, *Mount*, *Extract*, *Show Original*).
  `⌘O` opens the selected file in its default app.
- **Double-click behavior**: double-clicking a picture in Preview Grid or Rows opens it in the Viewer;
  Settings → Files → Opening Files configures double-click and Return per view kind, and `⌥`-double-click triggers the alternate action once.
- **Viewer bar and menus**: Read/Edit toggle, Save, Follow, a Picture menu for pictures, and a `⋯` menu for Find, zoom, language override, independent Light/Dark appearance with three themes each, text size, line wrapping, and line numbers (each pane keeps its own text size, wrapping and line numbers); right-click the bar to choose its buttons.

### Picture viewer and RAW culling

<p align="center">
  <img src="screenshots/picture-viewer.png" alt="A photo of Milford Sound in the picture viewer on black, with its RGB histogram at the top right, camera, lens, and exposure at the bottom left, and the folder's filmstrip underneath" width="900">
</p>

- **Zero-lag stepping and preloading**: `→` and `←` move through a folder's pictures (respecting active filters) while adjacent files prepare in advance on either side.
- **Instant RAW pipeline**: camera RAW files show their embedded JPEG immediately, then swap in the Core Image RAW render once ready;
  `J` (*Embedded JPEG* in the Picture menu, ticked while it shows) switches the picture shown between them, and RAW Files in the Picture menu chooses what the pane's RAWs show: *Embedded JPEG, Then RAW*, *Embedded JPEG Only*, or *RAW Only*.
  RAWs from cameras macOS does not yet decode still display their embedded JPEG.
- **Saved edits and Auto-Adjust for RAWs**: under RAW Files in the Picture menu, *Use Saved Edits* renders a RAW with the edits Lightroom, Camera Raw or Capture One saved for it (a Capture One session's settings file first, else an XMP sidecar or a DNG's own settings), an estimate of its look in that app: exposure, white balance, tone, curves, color, texture and clarity, sharpening and noise reduction, vignette, but no crop, straightening or local adjustments.
  *Auto-Adjust* renders a RAW with no saved edits applied with Core Image's automatic adjustment.
  Both are off at first, each pane's own, kept by tab views and folder views; the badge says *RAW · Edits* with whose edits in short (*LR* for Lightroom, *ACR* for Camera Raw in Photoshop or Bridge, *C1* for Capture One, by the app the XMP names as having saved them), or *RAW · Auto*, and the picture changes once, from its embedded JPEG to the adjusted RAW.
  Each has a button on the viewer's bar, after the picture tools, shown at first; to remove it, untick it under Show in Toolbar (right-click the bar, or ⋯ ▸ Toolbar).
- **Single-key photography tools** (all customizable in Settings → Shortcuts → Viewer):
  - `Z`: toggle between fit and the zoom last chosen in the pane (100% until another is chosen), or the area drawn with Select Area, at the place last zoomed to (the middle at first); double-click a point to zoom there (Shift-double-click for 100%) and drag to pan; hold the mouse on the photo for a loupe at that zoom that follows the pointer and springs back when let go; `⌃Z` (100%), `⌥Z` (50%), and the 25% and 200% zoom presets in `⋯` and Settings → Shortcuts toggle between that percentage and fit across pictures, PDFs, and documents. In **Settings → Previews ▸ Use actual screen pixels for zoom**, turn it on to make 100% show one photo pixel on each screen pixel of a Retina display; when it's off, 100% shows each photo pixel as 2×2 screen pixels.
  - **Navigator**: when zoomed past the pane, a top-left overview shows the full frame with the visible region outlined — drag the box or click anywhere in it to jump (can be hidden from the Picture menu); with several pictures shown, every zoomed picture has one, all the same size.
  - `H`: RGB histogram with shadow and highlight clipping percentages.
  - `E`: exposure warnings highlighting blown highlights in red and blocked shadows in blue.
  - `I`: overlay with filename, camera, lens, focal length, exposure, capture time, and tags.
  - `R` / `⇧R`: rotate right or left on screen without modifying the file; their buttons are hidden at first; tick them under Show in Toolbar.
  - `C`: side-by-side **Compare** keeps your pick (the "select") on the left while you step through candidates on the right, zoomed and moved together with Sync Pictures on;
    the filmstrip marks the select with an "S".
    With several pictures selected, the candidate steps through them; from one, through the folder.
    From any other view, `⌃⌘Y` (View ▸ Compare) switches to the Viewer in Compare.
    `S` makes the candidate the new select and moves on to the next shot (at the last shot, it stays there as the candidate), and `⇧S` swaps the two, so a burst is culled to its best in one pass.
  - `L`: **Sync Pictures** (above).
- **Filmstrip, culling and HDR**: a filmstrip runs along the bottom, or down the right side, for jumping directly to any shot (`F` hides or shows it). `⌘⌫` moves what is selected to the Trash and shows the next. HDR photos (with a gain map, or ProRAW) show with the display's extra brightness, and the viewer's bar says HDR; *Show HDR photos in HDR* in Settings → Previews shows them in standard range instead. The background can be Window, Neutral Gray or Black; over gray and black, the viewer's bars and status bar turn dark so the photo isn't framed in glare.
  Each pane remembers its active viewer tools with its tab, and new panes inherit the last used set.

## Sizes and information

- **On-demand folder sizes**: request a folder's size and Browsey measures it — along with every subfolder inside it — in a single pass.
  Where a size isn't known, the status bar offers *Calculate size* in its place; a measured size has a refresh button beside it, which turns into a small stop ring while it is measured again, the size staying in place.
  Sorted by Size in List view, each row displays a proportional bar.
  Manual size requests queue ahead of automatic reads without canceling each other, and measured sizes update across all open windows.
- **Available space**: the status bar says how much room is left on a disk at its top folder with nothing selected, or when the disk itself is selected, or in every folder with *Show available space in every folder* in Settings → General.
- **Honest measurements**: folders that change mid-read are skipped, unreadable folders count as empty (matching Finder), changes made by other apps aren't measured until you click Calculate Size or refresh, and queued folders display "Waiting…".
- **Zero browsing overhead**: at first, nothing is measured automatically while you browse with the Info panel closed, so large folders open instantaneously, and a measurement never holds up opening a folder.
  When the Info panel is visible, selected folders inside your Home directory, or the folder you're in with nothing selected, and apps anywhere, measure automatically (*Calculate folder sizes automatically* in Settings → General).
  Set it to *Always* to measure them with the Info panel closed too, so the status bar and the Size column show their sizes, or to *Never* to turn it off.
  Deleting, renaming, or making a new folder or file in Browsey updates the sizes already measured, so they stay shown with nothing measured again.
  An automatic measurement uses the sizes already measured inside the folder, so after you change something else in Browsey, your Home folder's size comes back in moments instead of after a walk through all of it.
  Until it does, the size it had before stays shown.
  Calculate Size and the refresh button always measure everything again.
- **Activity indicator**: a progress ring at the end of the toolbar title fills during copies, moves, deletes, or size calculations, and spins while a disk image is being opened (with `+N` when additional tasks run or wait).
  Click it to inspect every active and queued task with a *Stop* button;
  finished rows stay dimmed in place while the popover is open so *Stop* never shifts under your pointer.
- **The Info panel (`⌘I`)**: docked in the window or in a window of its own (Show Info Panel in Its Own Window) that describes the frontmost Browsey window, with foldable sections that remember their state.
  Shows kind, exact bytes and on-disk size, location (with a one-click path copy button), tags, dates, permissions, download origin, and format-specific details:
  - **Photos**: dimensions, color profile, HDR (gain map or ProRAW), camera, lens, focal length (and 35 mm equivalent), exposure, compensation, mode, metering, white balance, flash, date taken, location, embedded RAW preview details, plus **All Metadata…** listing every EXIF, TIFF, GPS, and IPTC field with per-row Copy and a filter that finds a field by its name or value.
  - **Other files**: movie length, PDF page count, app version and code-signing identity, disk format, disk image format/file system/capacity/encryption without mounting, and alias or symlink targets.
  - **Multi-item selection**: summarized cleanly on one line per section.
  - **Copy anything**: every value stays on one line, reveals in full on hover, and copies whole via right-click Copy (exact byte counts, full download URLs).
- **Edit permissions in place**: click *Edit…* beside Sharing & Permissions to modify owner/group/others access, numeric mode, Locked, and Hidden flags for one or many items, applied immediately with a single Undo.

## Keyboard and commands

<p align="center">
  <img src="screenshots/settings-shortcuts.png" alt="The Shortcuts section of Browsey Settings showing commands with dual keyboard shortcut slots and a search field" width="560">
</p>

- **Selection helpers**: *Select All* (`⌘A`), *Deselect All* (`⌥⌘A`), and *Invert Selection* act on the currently visible list (select the few files to skip, then invert to grab the rest).
- **Full keyboard navigation**: `Tab` switches between tree and panes, `⌘↑` goes up a folder, `⌘↓` opens the selection, `⌃D` / `⌃U` move the selection half a page, and `⌃↩` opens the context menu beside the selected item in every view, the sidebar, and the Viewer.
- **Command Palette (`⇧⌘P`)**: lists every command with its menu location, active shortcut, and a short description, ranking recently used commands first.
- **Two custom shortcuts per command**: assign up to two shortcuts to any command in Settings → Shortcuts, with conflict warnings before reassigning an existing key.
  A shortcut must use `⌘`, `⌃` or `⌥`, and `⌥` with a letter is enough.
  Search the page by name, or click the keyboard button and press keys to see which command has them, or that they're free.
  Only core system shortcuts (`⌘C`, `⌘V`, `⌘Z`, `⌘Q`, and the like) stay fixed.
- **The guide and the Quick Reference**: Help ▸ Browsey Help opens the guide on the web, with screenshots of each part of the app, and the first launch points to it; the built-in Quick Reference (Help ▸ Quick Reference) has a short line for each thing in the app, the keys you set, and links to the guide's sections, and filters as you type.
- **What's new after an update**: the first launch of a new minor or major version (3.1, 4.0) says so once, and See What's New opens its notes on the guide.
  Browsey still connects to nothing: it only compares its version with the one that ran last.
- **About Browsey**: the version, its commit and the macOS version, with Copy Details for a bug report, and buttons to the website, the source on GitHub and Report an Issue.

## Looks and settings

- **Light, Dark, and Accent Color**: follow macOS or lock Light or Dark mode, using Finder's native Dark Mode palette and either your System Settings accent or a custom color.
- **Customizable toolbar**: choose View ▸ Customize Toolbar (or right-click the toolbar) to drag controls in, reorder them, or remove them.
- **Middle-truncating menus**: long names in menus truncate in the middle so menus stay compact and readable.
- **Settings** has four pages: General, Previews, Files and Shortcuts.
- **Everyday preferences**: choose your preferred text editor and terminal app, prioritize apps in Open With, configure double-click (Open with Its App or Show in Viewer) and Return (Rename or Show in Viewer) separately for the file views and the preview views, choose whether mounted disk images and extracted archives open in a new tab or window, limit how many items Open and Edit act on at once, choose where new windows and tabs open (the folder you're in, Home or a folder you choose), and turn reopening your windows and tabs at start and the marks on copied and cut items on or off.

## With the rest of the Mac

- **Open With, Edit, Terminal and Copy Path**: launch in your chosen apps, open in your external editor (`⇧⌘E`), open the current folder in your terminal (`⌥⌘T`), and copy paths (`⌥⌘C`) to the system clipboard.
- **macOS Share**: share selected files via AirDrop, Mail, Messages, and system extensions from the File menu, right-click menu, or toolbar.
- **Disk images and volumes**: disk images open directly in Browsey rather than spawning a Finder window, and volumes eject from the sidebar or with `⌘E`.
- **Show in Finder**: jump straight to the same selected item in Finder whenever needed.
- **Aliases and symbolic links**: Finder aliases resolve and sort as in Finder (`⌃⌘A` makes an alias; *Show Original* `⌥⌘R` reveals the target), while symbolic links are clearly labeled as symbolic links, and drawn with a chain where an alias has the arrow, so the two are told apart at a glance. *Make Symbolic Link*, under Make Alias in the File menu and the right-click menu, makes a symbolic link instead, for the Terminal, scripts and git, which don't follow aliases.
- **Native system icons**: every file and folder renders with macOS's own icons.
