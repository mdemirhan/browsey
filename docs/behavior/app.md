# The app as a whole: how it works

The name, the look, the accent, dates and sizes, what is read in the background, the clipboard, the state file and the log.

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../decisions.md).

## The name

### The app is called Browsey

Its identifier is `app.browsey.mac`.
It was called File Trail until 2.3.1, and before that its bundle id was `com.filetrail.native`; its earliest release is v0.8.0.
Its guide is at https://browsey.app/ and its code is `mdemirhan/browsey`.
Nothing carries over from File Trail on a Mac (its settings, its files in Application Support, the permissions macOS gave it), and nothing reads files only the earlier app wrote.
Past releases keep the name they went out under, in their notes and on What's New.

## The look

### The system's look

Tabs and toolbars use Liquid Glass.
Commands use SF Symbols, Finder's where Finder has the command.
Sheets, the Info panel and Settings use the system's checkboxes, pop-up buttons, switches, number fields and tables.

### Controls in the content are rounded rectangles; capsules are the toolbar's

On macOS 26 the system draws a control's shape by its size: small and regular are rounded rectangles, large and extra large capsules.
Segmented controls, buttons, pop-ups and fields in the panes' bars and in sheets are the regular size, 24 pt, so a row of them shares one shape and one height: the search scopes, the Rename sheet's modes and the paste review's "For all conflicts" are regular segmented controls, the results filter's Fuzzy/Contains chip has the small radius inside the field's corners, and the search bar's Done and Stop and the Trash bar's Empty are 24 pt.
The selected segment keeps the accent.
The toolbar's groups and search field stay capsules, as Finder's are.

### Scroll bars are the system's, and follow its setting while the app runs

Every scroll view shows the scroll bars System Settings ▸ Appearance ▸ Show scroll bars asks for: over the content while it scrolls, or always beside it.
A change of the setting, or a mouse plugged in or out with "Automatically", reaches every open view at once, with nothing reopened.
A scroll bar beside the content takes its width from it, and the content is laid out again in what is left: the List's columns, the sidebar's rows, the grids, the Viewer's filmstrip (which grows by the bar while its pictures don't all fit), the popovers, sheets and suggestion lists.
Previews in Rows, whose rows would be shorter without the bar, keep it rather than show and hide it in turn.

### Font sizes and row heights are the app's own, not Finder's

Sidebar 14 pt, icon labels 13, list 14, path bar 12.
There is no choice of them: keeping every size twice, once for each choice, in the panes, folder views, tab views and the state file cost more than the few points it changed.
From Finder the app takes the Favorites and Locations icons as system symbols, the Locations icon color, the unfocused selected fill and the toolbar's sizes.
Favorites icons use the accent.

### The search field is 200 pt wide, and 380 pt while it has the keyboard

It widens so a long search shows as it is typed.
It widens and narrows in one step, not eased, so the items the system moves to and from the » menu go and come back at once.
In a full toolbar it grows as the system lays it out, taking the items after it first.
Not built: growing to the left first, which needs a layout of the app's own ([records/behavior-not-built.md](../records/behavior-not-built.md)).

### The accent is the system's unless one is chosen

By default the app uses the accent chosen in System Settings, and follows it when it changes;
with Multicolor chosen there, that is blue.
Settings → General's swatches and a custom color set an accent of the app's own instead;
the first swatch, System, filled with the system's accent and marked with a gear, goes back to it.
A color saved before stays as it was, as a saved Blue can't be told from one picked.
Tests and scripted runs (`--automation`, `--snapshot`) paint System as the app's blue, so they look the same on every Mac.

### Folder icons follow the system's accent, whatever accent the app uses

macOS draws them in the system's accent.
Half a second after System Settings' colors change, the icons drawn in it (plain folders, the home folder's special folders, anything drawn from its own path) are drawn again, the plain folders first so most rows go straight to the new color;
a folder with a tag, a document's and an app's icon are kept.

### Dark mode uses Finder's colors

The content's background is the system's content material, so it takes the desktop's tint as Finder's does.
The path bar is 3.3% white lighter and the sidebar's gray selection is 13.5% white, both measured from Finder.

### Glass goes on brief surfaces only

Toasts, the progress card and plain alerts (a title, a message and buttons) are glass, and keep their edge and shadow so they read over a white pane.
Go To and Move To, the paste review, the Rename sheet, the path bar's suggestion list, and alerts with a list or a field stay opaque, as the system's own sheet is: glass behind lists and fields lets colorful content smear behind the text.

### The Info panel is a plain split item

It is not the system's inspector item.
The toolbar lays its material over plain items only;
as an inspector the panel's own color showed through the toolbar in dark mode.

## Dates and sizes

### Dates, times, sizes and counts follow the Mac's region

They follow it as Finder's do: a UK or German Mac gets its own date order, 24-hour time, decimal mark and digit grouping, read once at launch (`FormatLocale.current`, which is `Locale.current`).
The app's words stay English, month names too.
What a machine reads (file names the app writes, JSON, logs, `AppClock`) stays fixed, and test processes and the README screenshots format as en_US so their text is the same on any Mac.

## Reading in the background

### What the folder on screen needs is read for it, ahead of the scroll

While a folder or search results are on screen, what their view shows as it is scrolled may be read and prepared ahead, off the main thread and at low priority: the details the view shows (dates, sizes, tags, Date Last Opened), previews, icons and the layout of names, for the whole folder or for the screens around the one shown.
In the Icons and Previews views the previews of the items on screen are asked of Quick Look first: an item made just off screen (AppKit makes a page or so either side as it scrolls) waits behind them with the page ahead, and moves up as it comes on screen, so the page a run of Page Downs lands on isn't held up by the pages passed.
The Icons view lays out the folder's names ahead only once it has been still for a quarter of a second, never while it scrolls.
Reading ahead stops when the folder is left, or its tab or window is hidden, and what was read is kept only while it may be shown again.
A field the view doesn't show (a column hidden, an order or groups not chosen) is read only once something asks for it: an order or groups by it read it for every item, only while chosen, and only the one field.
What the folder read gives with each item (a file's size, its dates and permissions) is kept, in every view, whatever the order.
Search results order and group by name, folder and category from what the search gives, and by any other field through a read of that field, the kind the system calls each result among them.
It reads ahead, and not only for the rows on screen, as rows waited for their details and previews as they came on screen.

### Every read of the Info panel goes through one `LatestRead`

The item's properties, its tags, its details, an app's signing, its disk's space and the apps it opens with are each asked through one: asking again replaces what waits and tells a read already running that its answer is no longer wanted (checked between its steps);
only the answer to the latest ask is shown, so at most one read of each kind waits or runs for the item on screen.
When it starts is the ask's: the quick reads of another item at once, as the panel waits for them ("It changes once, whole, and in place" in [views/info-and-status.md](views/info-and-status.md#it-changes-once-whole-and-in-place));
a folder read again, the tags of several items and an app's signing after `InfoMetrics.fetchDelay`, so a change or a selection grown item by item reads only where it stops.

## The clipboard

### File Copy, Cut and Paste go through the system's clipboard, and the app keeps its own beside it

Why is in [records/system-clipboard.md](../records/system-clipboard.md).
The app's own, the one the toolbar's clipboard button lists, keeps what the system's can't: each item's mark of copy or cut, gathering from several folders, its items followed as they are moved and renamed ("Each item on the clipboard keeps what it was put there for" in [file-operations.md](file-operations.md)), and Put Back.
What is done to put files on it is written on the system's clipboard as Finder writes a copy, so other apps paste it;
files another app copied take its place as copies;
text or a picture copied anywhere leaves it as it is.
The button always shows what ⌘V pastes.
How the two are kept in step is "The system's clipboard keeps in step with the app's" in [file-operations.md](file-operations.md).
Copy Path puts text on the system's clipboard, and Copy Contents a file's image or text.

## Following what moves

### What Browsey itself renames or moves is followed everywhere, on every disk

It is followed by what the write says of where each item went: tabs and panes, their Back and Forward, the folders' views, the clipboard's list, the selection, search results, and the file a viewer shows.
What another app renames or moves is followed only where the disk itself tells which file is which: APFS and Mac OS Extended keep an id for each file, and the system finds the file by it.
A disk that keeps none (exFAT, FAT32) is not followed: nothing is paired up from names, sizes or dates, and the file numbers macOS makes up for such disks are not relied on.
There, what went is said to be no longer there, not deleted, as which it is isn't known.

## Accessibility

### Accessibility identifiers stay on the views

The tests and the screenshot tool find and press views through them.
The app has no VoiceOver-only code of its own; what AppKit's own controls give VoiceOver is kept.

## Windows

### A window holds at most 25 tabs

What happens at the limit is in "A tab dropped into a window that already has 25 goes back out" in [windows-and-panes.md](windows-and-panes.md).

## The state file and the log

### A newer version's settings survive a save by an older one

A preference or a top-level part of `app-state.json` this version doesn't know is written back as it was read, after the ones it writes, never in place of one.
A preference the app retired (`PreferenceKey.retired`) still goes at the next write.
A name once retired is never used again for something new, as a version that retired it would drop the new setting.
Inside a setting this version knows, a field it doesn't know is not kept: that setting is read and written whole.

### A power cut leaves each state file whole, as it was saved or as it was before

Each of the app's own files (`app-state.json`, `folder-views.json`, the visited folders, the folders chosen in Move To and Extract To, the recent commands) is written beside itself, written out to its drive (`F_FULLFSYNC`; plain `fsync` where a disk has none) and then renamed into place: a drive that fails to write it out leaves the one before, and the next save tries again.
A save is made in the background while the app runs, at most one every 30 s, and once more at quit.
What a save costs is in [records/behavior-measurements.md](../records/behavior-measurements.md).

### A state file that can't be read is set aside, never written over

`app-state.json` that is there and can't be read (not JSON, or not readable) gives the defaults, and is renamed to `app-state.json.unreadable` just before the first write would put them over every setting, favorite and saved view in it, as `folder-views.json` is ("A view's parts are read one by one" in [views/folder-views.md](views/folder-views.md#folders-views-are-kept-in-folder-viewsjson-and-found-by-full-path-only)).
Nothing is said in the app: the file is there to be mended by hand.

### The log's lines are private in the unified log

They hold paths in the home folder, and the unified log can leave the Mac in a sysdiagnose.
`app.log`, in the app's own Library folder, keeps the same lines in full.

### The log's start line names the build

It names its full version ("1.5.2+dev.12": macOS's own number shows only the release before), the commit it was built from and where the app ran from, beside the data folder.
A setting lost or changed can then be traced to the build that wrote the file.
