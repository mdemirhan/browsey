# New windows and tabs open in

A setting for the folder New Tab and New Window open on, as Finder's "New Finder windows show"; the restart setting reworded; Show notifications taken out.

## What the owner settled (2026-12-14)

- A setting "like Finder": "New tabs and windows show: Last folder, Home, Other … an app wide value."
  Worded as "New windows and tabs open in: Current Folder / Home / Other…" ("Those are fine").
- "Default for this new option should be current folder."
- Current Folder: "it should be the folder i was in and cmd+t and cmd+n should work as is now."
- "Reopen previous windows and tabs setting is for app restart and it is an important one. it serves a different purpose."
  Renamed "Reopen windows and tabs when Browsey starts"; with it off, Browsey starts in Home whatever the new setting says ("wouldnt it be better if this opens home otherwise?").
- "Let's remove Show notifications. it should always be on."
- "The four places a new tab or window open should all use a common library, rather than duplicating code."
- Size and checks: `/change small design:neon review:neon qa-background`.

## Scenarios

1. **Current Folder (the default) changes nothing.** ⌘T and the tab bar's +, ⌘N in a window, New Window from the Dock's menu or while Settings has the keyboard, and a window opened with none open (⌘N, a click on the Dock icon, a second launch) open as they do today.
2. **Home, ⌘T** in a window on `~/Projects`: a new tab right after the current one, on the home folder, with the current pane's view settings, the tab view for new tabs applied once it is read, and the view saved for the home folder winning as for any folder gone to. A pane in the Viewer opens the new tab as Settings ▸ Close the Viewer when opening another folder says for another folder.
3. **Home, ⌘N** in a window: a new window a step down and to the right, with this window's panels and size, one tab on the home folder, as in 2.
4. **Home, no window open** (⌘N, a click on the Dock icon, a second launch): a window at the place and size of the window closed last, with its panels, and one tab on the home folder carrying that window's front tab's view settings.
5. **Other… chosen as `~/Work`**: as 2 to 4, on `~/Work`.
   A chosen folder that is gone (deleted, an unplugged disk, a share not connected) opens the home folder, in a new tab as in a new window (the owner: "Yes, open Home"). Nothing reads the disk before the tab opens.
   From the chosen folder itself, ⌘T and ⌘N open as Current Folder does: its selection, scroll and Viewer file along.
6. **Launch.** "Reopen windows and tabs when Browsey starts" on: the windows and tabs come back, as today. Off: one window in the home folder, whatever the new setting says.
7. **Settings → General ▸ Behavior**: the pop-up "New windows and tabs open in" right under the restart setting, with Current Folder, Home, and once a folder is chosen its name, then Other….
   Other… opens a folder chooser; Cancel leaves the choice as it was.
8. **Notifications are always shown.** The switch is gone. Where turning it off made a message a beep or nothing (the tab limit, windows not merged, a tab view's folders gone, the faces and focus point hints, Paste's hint for an image or text), the message shows.
   A settings file with `notificationsEnabled: false` loads, and the key goes at the next write.
   The capture tool's scenarios keep `notificationsEnabled: false` in their `prefs`, now a key of the scenarios' own (`AutomationNotificationPrefs`), not a setting, so the README's and the guide's pictures stay free of notifications.

What stays as it is: Open in New Tab and Open in New Window on a selected folder, Duplicate Tab, Reopen Closed Tab, Move Tab to New Window, window views, a Go menu place chosen with no window open, an item or folder opened from another app, disk images and archives, and windows at launch.

## Design

- **The setting** is the app's, one value everywhere (owner: "an app wide value"): `AppPreferences.newWindowsOpenIn` (`NewWindowsOpenIn`: `currentFolder`, `home`, `other`; Current Folder at first) and `newWindowsFolder`, the folder chosen with Other…, kept while another choice is made. Both are read like the other keys; an unknown value is Current Folder.
- **One place decides the folder**: `AppPreferences.newWindowsFolderPath(home:) -> String?`, the folder a new tab or window opens on, or nil for the folder it would open on today (Current Folder, or Other with no folder chosen). Each of the four ways in asks it and nothing else:
  1. ⌘T and + (`ExplorerTabGroup.openNewTab`): with a folder, the tab opens through `openTab(path:from:)`, the code Open in New Tab uses on a folder, and then takes the tab view for new tabs as a new tab does.
  2. ⌘N in a window (`ExplorerTabGroup.openNewWindow(from:path: nil)`): with a folder, the window's tab is built as for a folder opened in a new window (`path`), and still takes the tab view for new tabs (`newTab: true`).
  3. New Window with a window open but not from one (`ExplorerWindowController.openNewWindowFromFront`): the front window's tab, one pane, moved to the folder by `OpenTabPreference.opening(_:leavesViewer:)`.
  4. A window with none open (`ExplorerWindowController.openNewWindowFromLastClosed`): the last closed window's front tab, moved the same way.

  1 and 2 have a live pane, so they reuse the pane's own rule for a folder opened elsewhere (`viewForNewPane(on:)`), and a folder that is the pane's own is no folder at all (`ExplorerTabGroup.newWindowsFolder(from:)`), so they copy the pane as Current Folder does; 3 and 4 have only a saved tab, so `opening` applies the same rule to it: the same folder keeps the tab as it is; another clears the favorite, and a Viewer (the tab's own, or its folder's view's, a `viewer` beside another view) becomes the view it goes back to with Close the Viewer on, or a Viewer with no file with it off. Its tree root is kept, and `StartupTabs.persistedRoot` settles it against the new folder as at launch.
  3 and 4 read the setting once, before the window's record is made (`newWindowsPlace`): the record's change runs inside the state store's lock. 4 with no window closed yet opens one tab on the folder, not the app's saved tabs.
  ⌘T on the folder named isn't a visit for the Go To box (`openTab(…, arrives: false)`), as ⌘T on the folder you're in isn't.
- **Launch**: `StartupTabs.resolve` is unchanged; with reopening off it already opens the home folder.
- **Show notifications** goes: the field, its key (now in `PreferenceKey.retired`), the switch, its automation key, and every branch that read it.
- **Settings**: a pop-up of folders (Current Folder, Home, the chosen folder's name, a separator, Other…) beside the restart setting, which is renamed and described "The windows and tabs that were open when you quit come back. Otherwise one window opens in Home."

## Tests

- Reading: the new keys, an unknown value, `notificationsEnabled` dropped (`Tests/Golden/prefs-sanitize.json`, `AppStateReaderTests`, `PreferenceKeyTests`).
- `newWindowsFolderPath` for each choice, and `opening` for the same folder, another folder, the Viewer both ways.
- Each of the four ways in with Home: the folder of the tab opened, and with Current Folder the folder as today (`ExplorerWindowControllerTests`, the tab group's tests).
- Settings: the pop-up's items and the reworded switch (`SettingsWindowTests`); the notifications tests that turned them off go.

## Review findings

### Design, Neon (gemini-4-neon-high, the newest listed)

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | `opening` missed a folder's own Viewer view (`viewer` set, `viewMode` another): the new window would go back to the file's folder | read | fixed: `opening` treats `viewer != nil` as in the Viewer; test | real |
| 2 | Removing the key breaks the 52 capture scenarios that set `notificationsEnabled: false` | read | already handled before the review: a scenario-only key | real |
| 3 | A gone Other… folder: ⌘T opens the nearest folder above, ⌘N the home folder, no message, unlike scenario 5's first wording | read; to be checked by QA | scenario 5 and the behavior page say what happens; left as for any gone folder | real, as worded |
| 4 | From the chosen folder itself, ⌘T and ⌘N opened an empty Viewer and dropped the selection | read | already handled: the pane's own folder is Current Folder | real |
| 5 | With no window closed yet, entry 4 ignored the folder and could reopen the app's saved tabs | read | fixed: one tab on the folder; test | real |
| 6 | The pop-up: Other with no folder showed blank, "/" had no name, the choice after Cancel | read | already: Current Folder shown; Cancel keeps it; fixed: names as the tab strip does | real (the "/" name) |
| 7 | ⌘T to Home flashes the old tree root first | read | left: can wait; the tree settles once the folder is read | not checked |
| 8 | ⌘T to Home counted as a Go To visit | read | fixed: `arrives: false` | real |
| 9 | Dead code after the removal; the 3.0.0 file tests need entries | read | done | real |

### Code, Neon (gemini-4-neon-high, the newest listed)

No blockers.

| # | Finding | Checked | Done | Real? |
|---|---|---|---|---|
| 1 | With the switch gone, the indices in `savesEditsAndShowsTheOnesMadeElsewhere` moved, so its check of a change from another window passed without testing it | read, then confirmed in the test | fixed: it changes a switch not clicked and checks it | real |
| 2 | "/" chosen with Other… was named with the default startup disk name, not the disk's own | read | fixed: `StartupDisk.shared.name`, as the tab strip | real, rare |
| 3 | The capture scenarios' `notificationsEnabled: false` keeps notifications off in the tab it was set in only, not a tab or window opened later | read | left (rare): no scenario now makes a notification in a later tab; revisit when one does | real, no case today |
| 4 | The pop-up compared the folder as text, not byte for byte | read | fixed: `DiskPath` | real, harmless |
| 5 | A controller test changed the window behind, not the one in front | read | fixed | real (test only) |

### QA agent (claude-opus-5-5, background runs only)

32 runs in the debug app, each with its own settings and a scratch home; all passed but these findings. Runs and pictures: `build/checks/new-windows-open-in/`.

| # | Finding | Reproduced | Done |
|---|---|---|---|
| 1 | Other… on a disk that is not connected: ⌘T opens `/Volumes`, the nearest folder above, with the tree at the startup disk; ⌘N opens Home | yes | fixed on the owner's yes ("Yes, open Home"): New Tab's first folder gives way to Home as a new window's does (`firstFolderGivesWayToHome`); test |
| 2 | The pop-up still names a chosen folder that is gone | yes | left (harmless): as Finder's "New Finder windows show" |
| 3 | `tools/capture/elements.json` had no entry for the pop-up | yes | fixed: `settings folder popup` |
| 4 | The pop-up's description tells of Current Folder whatever is chosen | yes | left: the owner's wording |

Not run, needing the front: the pop-up's active look and open menu, a screen picture of a Home tab as it opens (the tree root before it settles), the keyboard's place after ⌘T, a Dock click with no window open. Not run, as the steps can't drive them: a window opened with none open (covered by `ExplorerWindowControllerTests`), the folder chooser and its Cancel (covered by `SettingsWindowTests` with a stand-in picker).

Found by the tests, not the review: entry 4 read the preferences inside the state store's lock and hung (a run stalled on it; stopped by the lock watch). Fixed by reading them first.

## Checked

- The suites the change reaches (`scripts/ci.sh --affected`): 7009 tests, all lints clean.
- The full `scripts/ci.sh` on the change rebased on `main`: all but `BrowseyOperationsTests`, whose trash tests on disk images failed as the Mac had run out of volume references ("the File Manager knows no volume for the disk (-1401): if the Mac mounted some 32,700 disks since it started, restart it"). The change touches no trash or file operation; the run is to be made again after a restart before it lands.
- The QA agent's 32 background runs, above.
- After the owner's "Yes, open Home": `newTabOnAGoneFolderOpensHome`, which failed without the fix.
- The full `scripts/ci.sh` again before landing: the same `BrowseyOperationsTests` failures (12 issues in `NativeTrashTests` and `UndoRealDiskTests`, "the File Manager knows no volume for the disk (-1401)"), and the same 12 on `main` alone, built in a scratch worktree: the Mac's state, cleared by a restart, not the change. Landed on the owner's "once done land in main".
