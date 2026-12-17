# Tab Views and Window Views

Built 2026-11-21 and 2026-11-22; condensed on 2026-12-16 to what was decided, what is still relied on, and what was not done.
The full plan, with its model, sheets, phases and test plan, is in git history at commit 38f234de, as `docs/plans/tab-and-window-views.md`.

Saved views of a tab and of a window, beside the folder's view Browsey already had.
Workspaces were removed, with no migration, and rebuilt as window views.
The design was worked out with the owner on 2026-11-21, with a mock of the menus, the sheets and the Views window.
How it works today is in [behavior/windows-and-panes.md](../behavior/windows-and-panes.md) ("Saved views") and [behavior/views/folder-views.md](../behavior/views/folder-views.md).

## What it is

- **Folder View** stays as it was: a folder's own settings, laid over the pane while the folder is shown.
- **Tab View**: a named set of a tab's settings, each kept only if checked, applied once to the tab you're in.
  What it doesn't keep carries over from the tab, the folders included.
- **Window View** replaces the workspace: a named window made of tabs, which tab is in front, and, if checked, the window's size, folder tree and Info panel.
- **One menu, Layout,** holds all three, and **one Views window** lists all three, in place of the Folder Views window and Settings → Browsing's list of workspaces.

## Decisions taken (2026-11-21)

These are the plan's numbered decisions; others cite them by number.

1. A tab view keeps only what is checked;
   the rest carries over from the tab it is applied to.
   Nothing is reset to the app's defaults.
2. Each pane's folder is kept only if checked.
   Unchecked, the pane stays on its folder.
3. Each pane of a tab view chooses how folders with a view of their own are treated: the folder's view first, the tab view first, or not used.
   Removed on 2026-11-23 (below).
4. A tab view can be the one new tabs open with, New Window's first tab included.
5. The folder tree and the Info panel are the window's, so only a window view keeps them.
   A tab view doesn't.
6. A window view is built from tab views and doesn't repeat their settings.
   Replaced on 2026-12-14: a window view's tab can keep its own settings, as it is, beside a tab view ([window-view-own-tabs.md](window-view-own-tabs.md)).
7. The Tab View and Window View sheets are consistent with Folder View Options (its words, its groups, its rows and their order, the fifth row that follows the view, Reset and All … Views…), without copying it where it doesn't fit: a tab view needs a name, so it is a sheet, not a popover.
8. Group By, Sort By, Folders First, the columns and the sizes offer exactly what Folder View Options offers, from the same lists in the code.
9. The divider can be kept as even, as the share shown now, as the left pane's width shown now, or as a share typed in.
10. A window view's size can be the size shown now, or a width and height typed in.
11. Keys: ⌥⌘1–⌥⌘5 apply tab views 1–5;
    ⌃⌘1–⌃⌘5 open window views 1–5 in a new window.
    "In This Window" has no default key, and can be given one in Settings → Shortcuts.
    ⇧⌘1–⇧⌘5 were considered and dropped: ⇧⌘3, ⇧⌘4 and ⇧⌘5 are macOS's screenshot keys.
12. Workspaces are removed, not migrated: `workspaces` in `app-state.json` is no longer read, and is dropped at the next write.
13. The menu is **Layout**, after View (the owner, 2026-11-21, after trying Saved Views, its first name).
    Dropped: Views (beside View it reads like a typo), Workspace, Saved Views, Presets ("preset" is batch rename's word, and a folder's view isn't one), Arrange (Finder's old Arrange By).

## Where the build differs from the plan, and why

- **The divider's share is 20% to 80%**, typed or as now: the limits a drag of the divider has (`PaneSplit`), so the two agree.
- **Column visibility and order are the app's**, as the List's header sets them;
  a tab view's columns set them as the header would, and its widths and sizes are the pane's.
- **Tab View Options is a sheet**, not a popover that changes the tab as you go: a tab view has a name and is saved once.
- **Saving under a name another tab view has saves over that one**, which keeps its id, so window views and new tabs that use it use what was saved;
  the Save button reads Replace, with a line saying so, and no question follows.
- **The new-tab view is read as it was saved**: an id that names no tab view does nothing.
  A preference is read on its own, never by the keys beside it, so it can't be checked against the tab views there.
- **A window view's tab takes its tab view as it is first shown**, the tab view as it was when the window opened.
- **"In This Window" is a separate item, not an ⌥ alternate**: AppKit pairs only items whose keys differ by ⌥ alone (also in [behavior-not-built.md](behavior-not-built.md)).
- **Either pane of two can show the viewer** (the owner, 2026-11-21, after trying the first build); only one of the two, the left's when both ask.
- **The window's size is typed between 760 × 480, the smallest an explorer window can be, and the screen's room.**
- **The sheet's pane rows are headed by the pane** (Left Pane and Right Pane as a chooser, The Pane, or The Active Pane): "Keep for the Left Pane" read as unclear.
- **A window view's size can be Maximized or Full Screen** (the owner, 2026-11-21), in place of a size.
- **A saved view is chosen by name in the sheet's Name combo box**, and loaded into the sheet or saved over (the owner, 2026-11-21).
- **The viewer of a tab view waits for the list beside it to settle in its folder**, and asks about edits not saved before anything takes its place.
- **At most 20 of each kind** (`SavedViewNames.limit`; the owner set 20 on 2026-11-22), names unique ignoring case and how an accented letter is stored, up to 80 characters, as workspaces had.

## What was removed later, and why

- **The per-pane folder-views choice and the override it left** (decision 3; `FolderViewsChoice`, `TabViewOverride`) were removed on 2026-11-23: a folder with a view of its own shows it over what a tab view gave the pane, as in any pane, as changing the folder's own view covers the case ("A tab view leaves folder views alone" in [behavior/windows-and-panes.md](../behavior/windows-and-panes.md); [behavior-not-built.md](behavior-not-built.md)).
  A choice saved before is passed over when read.
  With it went the status bar's extra state for it, the rules of when an override ends, and the golden's override cases.
- **The tab's last tab view** (`lastTabViewID`), kept only to fill in Save Window View, went on 2026-12-14, when each tab of a new window view starts As It Is Now ([window-view-own-tabs.md](window-view-own-tabs.md)).

## Still relied on

- **One pure rule decides what a pane shows** for each view setting, and where it came from (`PaneViewResolution`), checked against the hand-kept golden `Tests/Golden/view-resolution.json` (bases and changes, as [Tests/Golden/README.md](../../Tests/Golden/README.md) says of goldens).
  `BrowserPane`'s shown settings read through it, so the status bar's symbol, Folder View Options and the List's columns follow one place.
- **Applying a tab view is one pure function** (`TabViews`), tested without windows: panes opened or closed as ⌘\ does (the closed pane returned, so ⌘\ brings it back), the divider held by `PaneSplit`, a kept folder that differs added to Back, the active pane and the keyboard left where they were, a gone folder opening the nearest one above with the workspaces' notice.
- **The tests behind it**:
  `TabViewsTests`, `WindowViewsTests`, `TabViewDraftTests`, `PaneViewResolutionGoldenTests` and `PaneViewResolutionViewerTests` in BrowseyFoundationTests (SavedViews);
  `TabViewTests`, `WindowViewTests`, `SavedViewSheetTests` and `StartupTabsTests` in BrowseyAppKitTests;
  the menu in `ApplicationMenuLayoutTests`, the keys in `shortcut-resolution.json`, the commands in `command-availability.json`, the palette in `CommandPaletteTests`.
- **The workspace code that carried over was moved, not written again**: names, limits, gone folders, a held window, the notice.
  `WorkspaceView` and `WorkspaceSplit…` in `Sources/BrowseyAppKit/Layout/` are the window's own layout, not workspaces, and stay.

## Not done

- **Tests the plan listed that were not written**: the fuzz test of random view steps (`VIEW_FUZZ_CASES`), each step checking that every shown setting has the one source the rule gives;
  the tests of real windows (the sheets' heights with each view and with 1 and 25 tabs, the Views window's panes, ⌥⌘1 and ⌃⌘1 pressed, full screen opening, the name list opened with the mouse, a single click in the Views window's list);
  and in the windowless tests, a held tab beeping, the gone-folder notice on screen, and Back after a tab view's folders in two panes.
  The fuzz test was planned against the override's rules, which are gone; what is left of it is smaller.
- **Still open when planned, and not taken up**:
  "Views" or "Layouts" as the family's word (Views was kept, as Folder View had already shipped and "folder layout" reads as how files are kept on disk);
  a Folder choice "Same as the other pane", opening the right pane on whatever the left shows, for comparing.
