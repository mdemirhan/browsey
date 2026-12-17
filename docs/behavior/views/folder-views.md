# A folder's own view

What a folder's view keeps and when it is saved, Folder View Options, the status bar's symbol, the commands, and `folder-views.json`.

> **Not a decision.** This file describes how the app works today. It binds nothing: update it whenever the app changes. The owner's decisions are only in [docs/decisions.md](../../decisions.md).

## Keeping a view

### A folder can keep its own view

Layout ▸ Remember View for This Folder keeps every setting: the view (with the view the Viewer closes to, where it is the Viewer), the grouping, the order, Folders First, and each view's own options, each line of them a setting of its own ("Each line of a view's options is a setting of its own" [below](#each-line-of-a-views-options-is-a-setting-of-its-own-with-a-checkbox-of-its-own)).
A pane still carries its own settings from folder to folder;
a folder's view is laid over them while the pane shows that folder, and leaving puts back what the pane carried, so a photo folder kept in Previews doesn't bring Previews into Downloads.
A setting the folder's view doesn't keep follows the pane.
Hidden files stay the tab's, and search results keep their own view.
Not built: a default view for every other folder, like Finder's Use as Defaults, as the pane would stop carrying its settings;
remembering every folder visited, as Finder does, since a quick look in Icons would change a folder for good;
hidden files per folder.

### A folder's view is saved only when asked

In a folder with a view, a change of view, sort, Folders First, column or size changes only what is on screen;
Update Folder View (Save in Folder View Options) saves it, Revert to Saved View drops it, and leaving the folder drops it without a question.
Only Remember, Save and Layout ▸ Reset Folder View save.
So a quick look is never a lasting change.
Not built: a question on leaving, as it would add a step to the commonest thing done.

- A pane or tab opened from another (Duplicate Pane, Duplicate Tab, Reopen Closed Tab) shows the folder's view as saved, not unsaved changes of the pane it came from.

### A setting a folder starts to keep is given back to the pane

What is changed in a folder before it is customized is the pane's, and would be carried to every folder after it;
so once the folder keeps a setting, the pane goes back to the value it carried in.
Of the app's columns and sizes, the pane puts back only what it changed itself in that folder, and only where it is still as the pane left it;
a view's size and each line of its options goes back only for the line the folder comes to keep.

### A folder's view can cover the folders inside it, and the nearest view wins whole

With Apply to Subfolders, every folder below without a view of its own uses it.
A folder uses one view only, its own or the nearest covering one above, never settings from several, so what is on screen can always be explained.
A view that keeps nothing and covers the folders inside is how a branch stops using a view from above;
anywhere else that switch is dimmed.
From below, Save gives the folder its own view;
the folder above is changed in it, by Go to.
Not built: settings looked up one at a time across levels, as a folder could take its view from one folder and its order from another;
Update asking which folder to save to, and the folder above's options listing the folders inside (Folder Views lists those instead).

## Folder View Options

### Folder View Options chooses what a folder's view keeps, and saves what is changed

One popover (⌘J, Finder's key for View Options; also from the menus and the status bar's symbol) with a Keep checkbox titled with each setting's name and a control for each, Apply to Subfolders, Reset, All Folder Views…, Revert and Save.
What is changed in it shows at once;
Save keeps it, Revert or leaving the folder drops it, and Reset waits for Save too.
With every box unchecked and Apply to Subfolders off, Save removes the folder's view.
Every value a folder's view keeps has a control.
No control has the keyboard as it opens.
Folders First is a pop-up.

- In a folder that uses a view from above, the popover says whose the settings are, with a Go to button to that folder;
  Save gives this folder a view of its own, and Apply to Subfolders starts off.
  Not built: saving to the folder above from below, and a Customize This Folder button, as two ways to save from a subfolder, where Go to already leads there.

### Two columns: the View and In Every View on the left, Each View's Options on the right

The left column holds the View, In Every View (Group By, Sort By, Folders First) and Apply to Subfolders;
the right, Each View's Options, so every view's options are easy to find and the popover isn't the height of one column.
The View row has its checkbox over the view's pop-up and, where the view is the Viewer, Closes To over the view it closes to, beside it, in two short columns, as side by side with their names before them they took too much room.
The lines' checkboxes stand where the left column's do, so the two columns read alike;
the lines' controls start 30 pt further right for them, room for a name such as Picture Tools with its dot, the controls narrower rather than the popover wider, and the right column is 20 pt wider.
The panel is as tall whichever view shows (room for the Viewer's eight lines), so the popover is 800 pt wide (room for "Several Shown" changed, whole) and about 430 pt tall, whatever is chosen.
No taller than the room over the status bar up to the top of the screen: past it, the settings scroll and the buttons stay at its foot.

### Each View's Options shows one view at a time, chosen by its icon

A bar of the six views' icons, the toolbar's (Icons, List, Compact List, Preview Grid, Preview Rows, Viewer), each with a check while its options are all kept, a dash while some are, and an orange dot while they are changed and not saved;
under it, the chosen view's checkbox, which keeps all its options or none ("Follows the pane" beside it while none are), and a line for each of its options.
The view on screen's options show until a view is chosen by its icon, which stays chosen while the popover is up.
Only the chosen view's lines are made.

### Each line of a view's options is a setting of its own, with a checkbox of its own

Icons, List and Compact List have one line each: the icon size, the columns, the column width.
A preview view's lines are Size, Captions, Background and Sidecar Files.
The Viewer's are eight: Captions, Filmstrip, Background, Sidecar Files, Read or Edit, Picture Tools, Pointer Tool and RAW Files.
So a folder keeps Preview Grid's grey background without its size, or the Viewer's picture tools without its background, and a tool turned in the Viewer shows as a change to save only where the folder keeps the picture tools.
The view's checkbox over them is on with every line kept, mixed with some, off with none, and clicked keeps every line, or none where all are;
the checkbox over the six views does the same for every line of every view (keeping all is one click, as Remember View does).
A view with one line (Icons, List, Compact List) has no checkbox on it: the view's keeps it.

What stays together under one line:

- the captions, what they show and where (where means nothing without what);
- the List's columns, which show, their order and widths, all set on its header;
- the picture tools, every tool in one pull-down, ticked as the Picture menu ticks them, its title naming those shown;
- how RAW files show, what shows and its two switches in one pull-down.

The pointer tool, which the pane holds with the picture tools, is a pop-up on a line of its own, Pointer Tool, under Picture Tools, and is kept on its own;
the popover, which keeps one height, grows by it, about 28 pt, for every view.
A folder's view or tab view saved while it was kept with the picture tools keeps it with them still.
Tab View Options has the same Picture Tools, Pointer Tool (under its Viewer row) and RAW Files lines.

### A change is unsaved setting by setting, as it shows

Each line of each view's options is a setting apiece, so a change of Preview Grid's background marks that line alone, its dot by the line's checkbox and on Preview Grid's icon (a view with one line has the dot by the view's checkbox);
the View and Closes To are one.
A changed row has an orange dot whose tooltip says what is saved.
A setting changed back by hand is no change, and the List's columns are compared as they show (which are shown, their order and widths; a hidden column's place shows nowhere, as one shown again takes its standard place).
A setting not kept follows the pane: a change of it is the pane's and marks nothing;
checked again, it is kept with the value on screen, unsaved ("Saved: not kept").

### The Viewer's options are kept in every view

The Viewer's lines are kept whatever the folder's view is, so a folder kept in the List can keep a black Viewer, or notes that open to be edited, without the Viewer being its view, and the Viewer shows them however it came ("The Viewer has its own captions, background behind pictures and sidecar choice" in [viewer.md](viewer.md));
its Filmstrip line is the filmstrip's ("The filmstrip", "It has a size and captions of its own" in [viewer.md](viewer.md)).
A Read or Edit, a tool, a pointer tool or a RAW choice made in the Viewer in a folder whose view keeps that line is that view's, unsaved until Save, as its look is, and the pane's where the view doesn't keep it;
one chosen there shows on the text or picture shown, but a text with edits not saved stays as it is.
Follow isn't a folder's: it says how two panes go together, and a tab view keeps it.

### The View is the folder's own where it keeps one, under the pane's Viewer view too

It is the view Save keeps and Esc goes back to, so in a folder kept in Preview Grid the View is Preview Grid while the Viewer shows;
where the folder keeps no view, it is what shows, the Viewer.
A view chosen there shows, the pane's Viewer view giving way to it, the folder's own one too.

## The symbol and the commands

### A folder's view shows as a symbol at the right end of the status bar

In every folder, left of the size slider: accent when the folder has its own view, the label's color when it comes from a folder above, grey when it has none, with an orange dot while something is unsaved;
13.5 pt in an 18 pt place.
A click opens Folder View Options.
It is there in a folder without a view too, as it is a way to the options, and keeps its place whether or not the view has a slider, so an open popover doesn't move.
Search results, and a pane that let go of its folder, have none, and Folder View Options closes with it.
Not built: a pill with words, as it took 130 to 190 pt from the path.

### The Folder View commands: the list's right-click menu, the View Mode Menu and Layout

They are a submenu of the list's right-click menu and of the toolbar's View Mode Menu, and the first group of Layout, with tab views and window views.
An item's right-click menu has none, as "this folder" would be ambiguous there.
The names are whole ("Update Folder View") as the palette, Help and Settings show them alone.
The toolbar button is in Customize Toolbar only.

### Manage Folder Views… lists every customized folder

It opens the Views window on its Folder Views pane, listing every customized folder as a tree, one row a folder: its icon and path, with a Subfolders tag when its view covers the folders inside and Not Found (or Disk Not Connected) when the folder isn't there.
What the view keeps is in Folder View Options, not on the row, as views keep too many lines to show there without running over the paths;
Subfolders stays, as it matters.
Remove forgets the selected folders' customizations, Remove with Subfolders those inside them too;
neither asks, as each says what it does.
Remove All… asks.

## `folder-views.json`

### Folders' views are kept in `folder-views.json`, and found by full path only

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
