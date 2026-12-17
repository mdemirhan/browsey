# A window view's tabs kept as they are

Built 2026-12-14; condensed on 2026-12-16. The full record is in git history at commit 38f234de, as `docs/records/window-view-own-tabs.md`.

A window view can keep a tab as it is now, with all of its settings, inside the window view itself, beside a tab opened with a tab view or as a plain new tab.
How it works today is in [behavior/windows-and-panes.md](../behavior/windows-and-panes.md) ("Saved views: tab views and window views").

## What was asked

On 2026-12-14 Save Window View… offered only a tab view or None for each tab, so a window's own tabs couldn't be saved ("it doesnt offer saving my current tabs - is this a bug?").
The owner then settled:

- "can we have both? offer user to pick up a tab view or save the current tab with all of its options, starting folder, each pane and each panes current state, etc?"
- "should we simplify and offer as it is now, by default and list of all tab views in the drop down instead?": every tab starts As It Is Now, and the tab view last applied to a tab is no longer remembered for this (`lastTabViewID` went).
- "Edit… opens Tab View Options", over Window View Options, with no Name, its button Done; "it doesnt offer a save to a name, but lands its changes here".

This replaced "A window view is built from tab views and doesn't repeat their settings" ([tab-and-window-views.md](tab-and-window-views.md), decision 6 of 2026-11-21, a record, not an entry of [decisions.md](../decisions.md)).

At the checkpoint ("Yes, all four"): the pop-up's words are As It Is Now, Its Own Settings, None and Edit…; a tab that sends a pane to a folder and opens the Viewer there keeps the Viewer in that folder; which of two panes was active isn't kept; no GUI suite is run, as none drives these sheets.

## What was built

- `WindowView.tabs` is `[WindowView.Tab]`: `.plain`, `.tabView(id)` or `.own(TabViewKeeps)`. As It Is Now is `TabViewDraft.keepingEverything().keeps` of the tab: every row checked.
- **In `app-state.json` own tabs are kept apart**, under the preference `windowViewTabs` (`{"<window view id>": [null, {"keeps": {…}}, …]}`), the tab left `null` in `tabs`. Writing moves them out (`AppStateJSON.serialize`); reading moves them back in (`AppStateReader.read`), only where that tab is still `null`.
  Why: 3.1 and 3.2 read a window view's tabs as ids, an object as `null`, and write back a preference they don't know as it was read (`AppState.unknownPreferences`). So an older release opens a kept tab as a plain new tab and loses nothing ("A file written by a 3.x release is read by every later 3.x release", "The app's own files never lose what they hold" in decisions.md).
  `windowViewTabs` isn't a `PreferenceKey`, so one left by an older release for a window view gone is dropped at the next write.
- Opening applies a tab's own settings as a tab view's are (`apply(_ keeps:notice:)`, shared), a gone folder opening the nearest above with the notice.

## The quit case

A window view's tabs not clicked before quitting came back as plain tabs, as what they waited to take was in memory alone.
Reading every tab with the window view (C) was weighed and left: it would make a state no tab has today (read, never shown), which every part that checks whether a tab is on screen (watches, visits, dates, the Viewer's work) would have to handle.
The owner chose B, "now go ahead and implement this", and on older releases: "dont worry about opening something in an older version. that is not something a user would hit."
A tab's saved state keeps what it waits to take (`OpenTabPreference.keepsWaiting`), written at every save while it waits and gone once it has taken it.

## Left

- Which of two panes was active isn't kept (the owner, at the checkpoint).
- An older release saving another window view over one by its name, then this one reading the old own tabs back: contrived, and unavoidable, as the older release can't read the preference.
- Older than the change and harmless: Save Tab View… loading a tab view by name says "As this pane has them now" for its columns; Edit…'s unchecked Folder and View notes say "the tab's folder" and "as the pane has them"; a restored waiting tab says "The tab's folder is gone" though it waited for a tab view.
- Older than the change: a disk ejected while the app runs closes a waiting tab started on it; a window view's window is kept alive after it closes by its `readyToShow` closure; `forgetsSecondPane` isn't in the keys' order.
- Tests don't cover end to end the launch's own restore path, ⌥ in place, Merge and Duplicate with waiting tabs: each path is covered where it reads or writes `keepsWaiting`.
