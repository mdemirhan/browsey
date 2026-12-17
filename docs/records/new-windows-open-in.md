# New windows and tabs open in

Built 2026-12-14; condensed on 2026-12-16. The full record is in git history at commit 38f234de, as `docs/records/new-windows-open-in.md`.

A setting for the folder New Tab and New Window open on, as Finder's "New Finder windows show"; the restart setting reworded; Show notifications taken out.
How it works today is in [behavior/windows-and-panes.md](../behavior/windows-and-panes.md).

## What the owner settled (2026-12-14)

- A setting "like Finder": "New tabs and windows show: Last folder, Home, Other … an app wide value." Worded "New windows and tabs open in: Current Folder / Home / Other…" ("Those are fine").
- "Default for this new option should be current folder." Current Folder: "it should be the folder i was in and cmd+t and cmd+n should work as is now."
- "Reopen previous windows and tabs setting is for app restart and it is an important one. it serves a different purpose." Renamed "Reopen windows and tabs when Browsey starts"; with it off, Browsey starts in Home whatever the new setting says.
- "Let's remove Show notifications. it should always be on." A settings file with `notificationsEnabled: false` loads, and the key goes at the next write (`PreferenceKey.retired`). The capture scenarios keep `notificationsEnabled: false` as a key of their own (`AutomationNotificationPrefs`), so the README's and the guide's pictures stay free of notifications.
- "The four places a new tab or window open should all use a common library, rather than duplicating code."
- A chosen folder that is gone opens Home, in a new tab as in a new window ("Yes, open Home"; QA had found ⌘T opening `/Volumes`, the nearest folder above).

## What was built

- `AppPreferences.newWindowsOpenIn` (`currentFolder`, `home`, `other`) and `newWindowsFolder`, the folder chosen with Other…, kept while another choice is made.
- **One place decides the folder**: `AppPreferences.newWindowsFolderPath(home:)`, nil for Current Folder. Each of the four ways in asks it and nothing else: ⌘T and + (`ExplorerTabGroup.openNewTab`), ⌘N in a window (`openNewWindow(from:path:)`), New Window with a window open but not from one (`ExplorerWindowController.openNewWindowFromFront`), and a window with none open (`openNewWindowFromLastClosed`).
  The first two have a live pane and reuse its rule for a folder opened elsewhere (`viewForNewPane(on:)`); the last two have only a saved tab, to which `OpenTabPreference.opening(_:leavesViewer:)` applies the same rule.
- From the chosen folder itself, ⌘T and ⌘N open as Current Folder does (its selection, scroll and Viewer file along).
- ⌘T on the folder named isn't a visit for the Go To box (`openTab(…, arrives: false)`).
- The last two read the setting once, before the window's record is made: read inside the state store's lock, it hung (found by a stalled test run).

## Left

- The pop-up still names a chosen folder that is gone, as Finder's does.
- The pop-up's description tells of Current Folder whatever is chosen: the owner's wording.
- ⌘T to Home may show the old tree root for a moment, until the folder is read: not checked.
- The capture scenarios' `notificationsEnabled: false` keeps notifications off only in the tab it was set in; no scenario makes a notification in a later tab today.
