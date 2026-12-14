# A window view's tabs kept as they are

A window view can keep a tab as it is now, with all of its settings, inside the window view itself, beside a tab opened with a tab view or as a plain new tab.
Saving a window you set up by hand then keeps its tabs, with no tab view made for each.

Asked for on 2026-12-14: Save Window View… offered only a tab view or None for each tab, so a window's own tabs couldn't be saved ("it doesnt offer saving my current tabs - is this a bug?").
The owner then settled:

- "can we have both? offer user to pick up a tab view or save the current tab with all of its options, starting folder, each pane and each panes current state, etc?"
- "should we simplify and offer as it is now, by default and list of all tab views in the drop down instead?": every tab starts as it is now, and the tab view last applied to a tab is no longer remembered for this.
- Where a kept tab is changed: "Edit… opens Tab View Options", over Window View Options, with no Name, its button Done; "it doesnt offer a save to a name, but lands its changes here".

This replaces "A window view is built from tab views and doesn't repeat their settings" ([tab-and-window-views.md](../plans/tab-and-window-views.md), decision 6 of 2026-11-21, a record, not an entry of [decisions.md](../decisions.md)).

## Scenarios

1. A window has three tabs set up by hand. Save Window View…: each tab's pop-up shows As It Is Now. Save, close the window, open the window view: three tabs, each with its panes, folders, views, order, grouping, columns, sizes, filters, viewer, divider and hidden files as they were, the same tab in front.
2. A tab had a tab view applied and was changed by hand afterwards. Saved as it is now, it opens as it was when saved, not as the tab view.
3. A tab's pop-up set to a tab view: the tab opens with that tab view, as before, and a change to the tab view shows in the window view.
4. Tab 1 is As It Is Now. Edit… opens Tab View Options over Window View Options: no Name, Cancel and Done, every row checked. Uncheck the left pane's Folder, Done: the pop-up reads Its Own Settings. Save. Opened, the tab's left pane stays on the folder the window opens from, the rest as kept.
5. Edit…, change something, Cancel: nothing changed.
6. After Edit… and Done, As It Is Now in the pop-up takes the tab as it is now again; Its Own Settings goes back to what was edited.
7. Number of Tabs raised past the window's tabs: the new tabs are None. Edit… is dimmed for None and a tab view.
8. A window view edited from the Views window (Edit…): a kept tab shows Its Own Settings; As It Is Now is offered for each tab the window it is edited over has, and takes that tab.
9. Nothing is added to the Tab Views list. The Views window's What It Keeps names a kept tab by its folders ("1: Pictures, Desktop").
10. A kept tab's folder that is gone opens the nearest folder above it, and the notice says so, as for a tab view.
11. Quit and open again: the window views are as saved.
12. Duplicate a window view: its kept tabs are copied. Remove a tab view a window view uses: it asks, as before; kept tabs are untouched.
13. The file opened by an earlier 3.x release: a kept tab opens as a plain new tab there, and what it keeps is written back as it was read, so it is all there again in this one.

## What stays as it is

- A tab opened with a tab view or as a plain new tab, and how a window view opens (new window, or with ⌥ in this one; size, folder tree, Info panel).
- Tab View Options when opened from Save Tab View… or the Views window.
- Every `app-state.json` a 3.x release wrote is read; a file this one writes is read by 3.1 and 3.2 without losing anything ([decisions.md](../decisions.md): "A file written by a 3.x release is read by every later 3.x release", "The app's own files never lose what they hold").

## Design

### The model

- `WindowView.tabs` is `[WindowView.Tab]`: `.plain`, `.tabView(id)` or `.own(TabViewKeeps)`. An own tab that keeps nothing is plain.
- In memory, and wherever the app encodes preferences for itself, an own tab is `{"keeps": {…}}` in `tabs`, beside a tab view's id and `null`.
- In `app-state.json`, own tabs are moved out of `tabs` (left `null`) into a preference of their own, `windowViewTabs`: `{"<window view id>": [null, {"keeps": {…}}, …]}`, one place per tab.
  Writing the file moves them out (`AppStateJSON.serialize`); reading it moves them back in before the preferences are read (`AppStateReader.read`), each only where that window view's tab is `null` still.
  Why: 3.1 and 3.2 read a window view's tabs as ids, an object as `null`, and write it back so; a preference they don't know they write back as it was read (`AppState.unknownPreferences`). So an older release shows a kept tab as a plain new tab and loses nothing.
  `windowViewTabs` isn't a `PreferenceKey`: it is known to this version, so it is never kept as unknown, and one left by an older release for a window view gone or a tab changed there is dropped at the next write.
- `TabViewDraft.keepingEverything()`: a new tab view's draft for a tab with every row checked: the panes, the divider as it is now (two panes), hidden files, and in each pane the folder, every setting and every line of every view, Follow, Text, search results and filters.
  As It Is Now is `keepingEverything().keeps` of the tab.
- `WindowViewDraft` holds `[WindowView.Tab]`, the window's tabs as they are now (`tabsNow`, a `TabViewKeeps` each), and the own settings each tab last had in the sheet (from the window view edited, or from Edit…).
  A new one from a window starts every tab As It Is Now.
- `WindowViews.using` and `forgetting` look at tab views only. `SavedViewText.parts` says a kept tab by its folders, "its own settings" when it keeps none.
- `MainWindowController.lastTabViewID` goes: it was kept only to fill in Save Window View….

### Opening

`ExplorerWindows.openWindowView`: each tab takes its tab view's keeps or its own, applied once its first folder is read, with gone folders replaced and the notice, as a tab view is (`apply(_ keeps:notice:)` shared by both).

### The sheet

- Each tab's pop-up: As It Is Now (where the window has that tab), Its Own Settings (where the tab has edited or saved own settings that differ from it as it is now), None (a plain new tab), a separator, then the tab views.
  Its items change with the draft, so it is filled again on each refresh (`Self.show(popup, titles:selected:)`, as Front Tab is).
- Edit… beside each tab's pop-up, dimmed unless the tab is kept as it is.
  It opens Tab View Options over the sheet for that tab: the draft is `TabViewDraft(tab:, editing: TabView(id: "", name: "", keeps: own))`, the tab being the window's tab at that place (the tab in front where there is none).
  In this mode Tab View Options has no Name and no All Tab Views…; its button is Done, dimmed while it keeps nothing; Done gives the keeps back to Window View Options, Cancel gives nothing.
  A dialog over a dialog already works (the Too Many Tab Views notice goes over the sheet).

## Parts

1. The model: `WindowView.Tab`, reading and writing, `windowViewTabs` in the file, `keepingEverything`, `WindowViewDraft`, the text. Foundation tests.
2. Opening and saving from a window; `lastTabViewID` gone. AppKit tests.
3. The sheet: the pop-ups, Edit…, Tab View Options without a Name. Sheet tests.
4. Docs: [behavior/windows-and-panes.md](../behavior/windows-and-panes.md), [features.md](../features.md), the guide's page, Help, and [tab-and-window-views.md](../plans/tab-and-window-views.md).

## Checks

- Tests: reading and writing own tabs; the file's split and join both ways, an older release's file and one it wrote back; `keepingEverything` keeps every row; the draft's pop-up states (scenarios 4 to 8); opening a window view with own tabs in a real window (scenarios 1, 2, 10); the sheet's Edit… and Done.
- Hand checks in `build/checks/window-view-own-tabs/`: scenarios 1, 4, 6, 8 in the built app.
- GUI suites: none drive Window View Options.

## The owner's answers

The answers of 2026-12-14 are quoted at the top. The checkpoint's questions, and their answers, follow here.

The checkpoint (2026-12-14), answered "Yes, all four":

1. The pop-up's words stay As It Is Now, Its Own Settings, None (a plain new tab), and Edit….
2. A tab view, or a window view's tab, that sends a pane to a folder and opens the Viewer there keeps the Viewer in that folder, whatever the folder's own view keeps and with Close the Viewer when opening another folder on.
3. Which of two panes was active isn't kept: left as it is.
4. No GUI suite is run for this change: none drives these sheets.

The quit case (2026-12-14): a window view's tabs not clicked before quitting came back as plain tabs, as what they waited to take was in memory alone.
C, reading every tab with the window view, was weighed and left: it would make a state no tab has today (read, never shown), which every part that checks whether it is on screen (watches, visits, dates, the Viewer's work on pictures) would have to be shown to handle.
The owner chose B: "now go ahead and implement this. ensure neon reviews this and ensure that we have very good code coverage", and on older releases: "dont worry about opening something in an older version. that is not something a user would hit."
A tab's saved state keeps what it waits to take (`OpenTabPreference.keepsWaiting`), written at every save while it waits and gone once it has taken it.

## Review findings

### Design review: gemini-4-neon-high

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | Blocker: a kept pane in the Viewer with a folder left the Viewer on arriving there, with Close the Viewer when opening another folder on (the default) | Reproduced (`aTabViewOpeningTheViewerInAFolderOfItsOwnShowsItThere`, from Icons and from the Viewer) | The pane is sent there as one sent to show a file is (`showingFileIn`), so the Viewer stays; older than the change for tab views keeping both, which were rare | Real |
| 2 | Blocker: a window view's tab not shown yet was saved as the new tab it is until then, losing what it was to take | Reproduced (`aTabNotShownYetIsSavedAsItWillBe`) | The tab holds what it waits to take (`keepsWaiting`); As It Is Now and Edit… read it with that applied (`tabViewStateAsItWillBe`) | Real |
| 3 | Tab View Options without a Name: focus, Done, its title, All Tab Views…, Choose Folder… | Read | Built so already: the sidebar takes the keyboard, Done enabled by what it keeps, no All Tab Views…, Choose Folder… wired | Real, already handled |
| 3.6 | Edit… showed the divider's share twice, As Now and Saved | Read | Saved is offered only where it isn't the share now | Real |
| 4 | Edit… past the row's edge; the separator rebuilding the menu; Load Settings losing As It Is Now | Read | Built so already: pop-up 190 pt, separator titled "" so the titles match, `tabsNow` passed to `load` | Real, already handled |
| 5 | `windowViewTabs` written empty; its place among the keys; reading a tab at a time; split and join in one module | Read | Built so already, but the place: now after `windowViews` | Real, one fixed |
| 6 | Edit… of a tab never laid out offered "Left pane 1 pt" | Read | Edit… uses the width of the tab shown | Real |
| — | Every row kept: no Second pane forgotten, Folder kept only where there is one | Read | Built so already | — |
| — | An older release saving another window view over one by its name, then this one reading the old own tabs back | Read | Left: needs going back to an older release and saving over by name; unavoidable, as the older release can't read the preference | Contrived |
| — | Which of two panes was active isn't kept | Read | Left for the owner (checkpoint) | Real, small |
| — | The gone-folder notice said "tab view" for a tab's own settings | Read | Says "The tab's folder is gone" for those | Real |

### Code review, round 1: gemini-4-neon-high

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | Blocker (from the design review's fix): a tab not shown yet lost its filters, search results' view, picture tools, pointer tool, RAW files and text look when saved, as `TabViews.applying` gave a pane only its folder, view and sizes | Reproduced (`aTabAsItIsAppliedToAnotherIsThatTabAgain`) | `applying` gives every pane setting a tab view keeps | Real |
| 2 | Blocker (same): a tab not shown yet, opened from a pane in the Viewer, was saved as opening the Viewer, as `applying` left it in place on its own selection | Reproduced (the same test, from the Viewer) | A view of a folder kept takes the pane out of the Viewer in place too | Real |
| 3 | A tab not shown yet measured its divider kept as a width in no room, 50% / 50% | Couldn't reproduce windowless: the tab there is laid out | Guard of one line: the tab in front's room where a tab has none (`paneRoom`) | Couldn't be made concrete; guard costs nothing |
| 4 | Edit…'s Tab View Options said "the tab view" and "as saved" | Read | Says "the window view", "the tab" and "as kept" there | Real, harmless |
| 5 | Edit… offered a divider kept as a width twice | Read | Saved is left out where it is As Now's share or width, which stands for it | Real, harmless |
| — | Simpler: the opening loop zips the tabs with what they keep | Read | Done | — |
| — | Simpler: default `saved` and `load` for Tab View Options | Read | Left: one call passes them, the other two always do | — |

### Code review, round 2: gemini-4-neon-high

No blockers. Its findings, all rare or harmless, each cost a line or two and were fixed:

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | Edit… of a tab not shown yet that opens the Viewer, its own settings keeping no view, showed the view under the Viewer | Reproduced (`aPaneLeftInTheViewerShowsInItWhenItsSettingsAreEdited`) | Tab View Options reads a pane left in the Viewer as in it | Real, rare |
| 2 | `paneRoom` took a tab's own width, out of date after the window changed while it was in the background | Read | The tab in front's room first | Real, rare |
| 3 | The divider's "Saved:" in Edit… | Read | "Kept:" there | Harmless |
| — | Outside the fixes: Save Tab View… loading a tab view by name says "As this pane has them now" for its columns; Edit…'s unchecked Folder and View notes say "the tab's folder" and "as the pane has them" | Read | Left: older than the change, harmless, in the report | — |

### QA agent: claude-opus-5-5, in the background only

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | A kept tab opened on another folder than the one the window started on listed it in the order the pane started with, though the pane had taken the kept order (older than the change: any tab view keeping a folder and an order) | Reproduced (`aFolderKeptWithAnOrderIsListedInIt`), and 5 times by the QA agent | The list takes the pane's order before the pane goes to the kept folder (`BrowserPane.showOrder`) | Real |
| 2 | Quitting before a window view's other tabs are shown saves them as the new tabs they are until then: opened again, they are plain tabs (older than the change: tab views' tabs alike) | Reproduced by the QA agent twice | Left for the owner: the window view keeps them, and opening it again brings them back | Real |
| — | Text typed in the filter field isn't kept; the filter bar is, as Tab View Options' Filters says | Seen | Left: as designed | — |
| — | A kept Viewer opens on nothing selected | Seen | Left: a window view's tabs start with nothing selected, as documented | — |
| — | Long names shortened in the middle in the tab pop-up; a folder pop-up's long title cut in Edit… | Seen | Left: older than the change, as every saved view's menu | — |

### Code review of the quit change (16fac47d): gemini-4-neon-high

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | Blocker: what the tabs waited for was set in memory once the window showed, and nothing saved the session then: a quit lost it | Reproduced (`theSavedSessionHoldsWhatTheTabsWaitForUntilTheyTakeIt`, reading the store) | Each tab is given it as the window is made, and the session saved at once | Real |
| 2 | Blocker: a waiting tab whose starting folder (not its own) was gone by the next launch was dropped | Reproduced (`aTabNotShownYetWhoseFolderIsGoneWaitsAtHome`) | It waits at Home; one that takes no folders of its own is let go as before | Real |
| 3 | The launch folder picked a waiting tab that started there | Reproduced (`theLaunchFolderIsntATabNotShownYet`) | A waiting tab isn't picked | Real |
| 4 | Reopen Closed Tab lost what a tab waited for | Reproduced (`aTabNotShownClosedAndReopenedStillWaits`) | The tab's snapshot keeps it; a new tab from it doesn't | Real |
| 5 | The window closed last kept its front tab waiting, which a window opened for a Go place would take | Reproduced (`theWindowClosedLastKeepsItsFrontTabWaitingForNothing`) | Its front tab waits for nothing | Real, rare |
| 6 | The keys inside `keepsWaiting` weren't in order | Read | Ordered as `keeps` | Harmless |
| — | A restored waiting tab says "The tab's folder is gone" though it waited for a tab view | Read | Left: keeping which would need a second field | Harmless |
| — | Found while fixing 4: the window view gave its tabs their settings by place once shown, so tabs closed or moved before then took another's | Reproduced (the same test) | Each tab is given its own as it is made | Real, from this change |
| — | Outside: a disk ejected while the app runs closes a waiting tab started on it | Read | Left: older than the change | — |

### Code review, follow-up round of the quit change: gemini-4-neon-high

No blockers.

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | A window view opened from a window whose folder was gone lost its other tabs (older), and the front tab then took another tab's settings (from this change) | Reproduced (`aWindowViewOpenedFromAGoneFolderOpensEveryTab`) | The tabs start at Home when that folder is gone | Real, uncommon |
| 2 | A waiting tab moved to Home lost the view its Viewer goes back to | Reproduced (`aTabNotShownYetWhoseFolderIsGoneWaitsAtHome`) | Kept, with no file | Real, harmless |
| — | Gaps in the tests: the launch's own restore path, ⌥ in place, Merge and Duplicate end to end, the key order as written | Read | Left: each path is covered where it reads or writes the field; in the report | — |
| — | Outside: a window view's window kept alive after it closes, by its `readyToShow` closure; `forgetsSecondPane` not in the key order | Read | Left: older than the change, in the report | — |

## What was checked

- Tests, each fix's test failing without it: the model and the file (own tabs read back, kept apart for older releases and put back, what an older release changed in between, every row kept, a tab as it is applied to another, the pop-up's choices, saved tabs and window sessions keeping what they wait for); the sheets (Edit… without a Name, Done and Cancel, Tab order); opening (a kept tab as it was, the Viewer in its folder, a kept order listed, a gone folder, a window view from a gone folder); waiting tabs (saved from the start, as they will be, four quits and launches then the first click, with its panes watching their folders and the tab it replaced watching none, by its own settings and by a tab view; Reopen Closed Tab, Move Tab to New Window, Merge, the launch folder, a starting folder gone, the window closed last).
- `scripts/ci.sh` in full on the last tested tree: everything the change reaches passed; 12 trash and undo tests on disk images failed for this Mac (the File Manager knew no volume for its disks after some 32,700 mounts since it started), and 2 `HdiutilProcessTests` timed out starting a shell script at a load of 10. Neither touches the change; landed on the owner's word.
- QA agent in the built app, in the background only: scenarios 1 to 13, light and dark, accents, 25 tabs; the sort order rechecked after its fix. Not run, needing the front: the pop-up's menu as drawn, the Tab order's focus rings, scrolling 25 tab rows, the stacked sheets and the Layout menu from the screen.
