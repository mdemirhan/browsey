# Folder sizes measured always, not only with the Info panel

Built and landed (2026-12-16); this is its record.

Settings → General ▸ Calculate folder sizes automatically becomes a choice of three: While the Info Panel Is Open (as today, and at first), Always, and Never.
Small and critical (a saved setting changes shape), `design:neon,astra review:neon,fable-medium qa-background`.

## What the owner asked

- "We should change it to three instead of two - when info panel is shown, always, and off."
- Always is option A: "the same folders the Info panel would: the selected folders, or the folder on screen when nothing is selected, which fills its Size column", with the same limit (the home folder, folders in it, apps anywhere).
- "Only the active pane. It is the setting for the whole app."
- "Edit the decisions.md as well."
- "Make sure that the setting text is easy to understand. today it is cryptic and doesnt really tell that it works only when info panel is shown."

## Scenarios

1. Always, the Info panel closed: open `~`. After half a second `~` is measured. The status bar shows the stop ring, then `~`'s size. As the walk stores the sizes of the folders inside, the Size column fills, row by row.
2. Always, panel closed: select `~/Documents`. It is measured; the status bar shows its size, and its row's size fills in.
3. Always, panel closed: select three folders in `~`. Each is measured from the top of the list down; the status bar shows their sum.
4. Always, two panes: only the active pane's folders are measured. Click into the other pane: half a second later its selection, or its folder on screen, is measured, and the first pane's walk, if any, stops (what it stored is kept).
5. Always, panel closed, in `/Applications` with nothing selected: nothing is measured (outside the home folder). Select an app: it is measured.
6. Always: a tab behind another, or a minimized window, measures nothing; a window in back gives way to the front one, as today.
7. While the Info Panel Is Open: exactly as today. Panel closed, nothing is measured by itself.
8. Never: nothing is measured by itself, panel open or not. Calculate Size and the refresh buttons work as before.
9. Always, panel closed, after a paste in `~/z-tmp`, back in `~`: the status bar shows `~`'s last size and the refresh button at once (the kept size), then the new size. The `z-tmp` row keeps its last size until the walk of `~` gives it a new one, rather than "--" meanwhile.
10. Get Info on a folder, then the panel closed, with Always: the selection is measured (what the status bar shows), not Get Info's item, which the closed panel no longer shows.
11. Stop on the folder being measured: nothing more is measured until the selection or the folder changes (Stop means stop).
12. A settings file from 3.3 (`autoCalculateFolderSizes` true or false) opens as While the Info Panel Is Open or Never. A file written with Always, opened by 3.3, measures with the panel open, as 3.3 does; one written with Never, by 3.3, measures nothing.

What stays as it is: when the panel is open, what it measures, in every mode but Never; how sizes are stored, reused and forgotten; Stop; the order sizes come in; a list sorted by Size reordering as sizes arrive.

## Design

### The setting

- `AppPreferences.autoCalculateFolderSizes` (Bool) stays, meaning "measured by itself at all", and a new `autoCalculateFolderSizesAlways` (Bool, false at first) says "with the panel closed too".
  Never is (false, —); While the Info Panel Is Open (true, false); Always (true, true).
  Why two fields and not one three-way value: decisions.md says a file written by a 3.x release is read by every later 3.x, and an older build writes back what it doesn't know as it read it.
  3.3 reads only the first field, so Always means "the panel's" to it and Never "off", and what 3.3 changes in the first field the new build follows.
  A single new value would leave 3.3 reading a stale `autoCalculateFolderSizes` that the new build no longer writes, or need the two kept in step by hand.
- `AutoFolderSizeMode` (`.infoPanel`, `.always`, `.never`) is read from and written to the pair, in one place (`AppPreferences.autoFolderSizeMode`, get and a mutating set that writes both fields).
- Settings: the toggle becomes a pop-up row with the three choices and a description that says what each does (text below). One value for the whole app, as today (the owner: "It is the setting for the whole app").

### What is measured

- `InfoController.updateAutoSize` already works out the folders (`AutoFolderSize.paths`) for the active pane (`host.content`): Get Info's item, else the one selected item, else the folder on screen (with several shown in the Viewer, none of several); several selected, the folders among them from the top down; only the home folder, folders in it, and bundles anywhere.
- It runs at every change the panel follows (folder, selection, panes, preferences, view, history, search, the active pane, the tab in front, minimize), also with the panel closed: `update()` returns early when the panel is closed, after `auto.setPath(nil)`.
  The change: `updateAutoSize` runs before that early return, and measures when the mode is Always, or the mode is While the Info Panel Is Open and the panel is open, decided before anything is looked up.
  With the panel closed, Get Info's item doesn't count (scenario 10): the folders are those of the selection, as the status bar shows. Nor does the folder on screen over search results or a Trash listing other disks, where the status bar shows no size and no Stop.
  A tab not yet read (restored at launch, merged in) measures nothing, as it isn't yet in its tab group when it is made, and a tab going to the back or coming back updates it.
- The same folders in another order are no change to `AutoFolderSizeController`: a Stop stays and nothing waits again.
- With the panel closed the folder on screen's kind is a folder's (no properties are read), so a bundle opened as a folder outside the home folder isn't measured until the panel opens. Rare; left.

### The size kept while it is measured (scenario 9)

- Designed first: an out-of-date folder inside one being measured keeps its last size until that folder's measurement ends, so the `z-tmp` row of `~` wouldn't read "--" for the moment the walk takes.
  Left out after the design reviews (both found it needs more: a repaint when the folders measured change, for the folders inside them; the last folder inside flashing "--" as its parent's walk ends before its own size is looked up). The smaller change was taken, as decided while the owner was away: the row reads "--" for that moment, as with the panel open today. Scenario 9's row part is not built.

### Text

Settings → General ▸ Behavior:

> **Calculate folder sizes automatically** [While the Info Panel Is Open ▾ | Always | Never]
>
> Browsey calculates the size of the selected folders, or of the folder you’re in when nothing is selected. With Always, it does this even when the Info panel is closed, and the sizes show in the status bar and the Size column. This covers your home folder and the folders in it, and apps anywhere. For other folders, choose File ▸ Calculate Size.

### decisions.md (waits for the owner's yes to the words)

Changed (it said "measured when asked", which Always no longer is):

> - **Folder sizes are best effort, and not kept live by watching for changes**: what can't be measured is left out and the rest shown, and a size changed outside the app stays as measured until measured again.
>   Watching every folder under a measured one would cost far more than a size now and then out of date.
>   (2026-12-16: it said "measured when asked", before the app could measure folders by itself with the Info panel closed.)

New, a trade-off:

> - **What the app measures by itself is what the active pane points at, never every folder it lists** (2026-12-16): the selected folders, or the folder on screen, whose walk gives the folders in it their sizes too, in the home folder and apps anywhere.
>   Measuring each row on its own would walk far more for sizes the folder's walk already gives, and the other pane waits until it is the active one, so a window walks one folder at a time.

## What was checked

- Tests: full `scripts/ci.sh` on the final code, 8,536 passing, none failing, 66 skipped (release-only, large-file, real-window). New: the choice read from and written to its two keys (the four pairs a file can hold, through `EditedPreferences`); the Settings pop-up; `AutoFolderSizeWindowTests` (each choice with the panel open and closed, the active pane, Get Info's item with the panel closed, search results, a tab not yet read); `AutoFolderSizeControllerTests` (the same folders in another order); the double-click (`KeysAndPressesTests`: a second press on another item, a third press after it, a second press alone). Each fails without its fix (run so). `StateFilesFrom300Tests` and the preferences golden name the new key.
- QA agent (**claude-opus-5-5**, effort low), in the background only (`qa-background`), on the debug build in a scratch home: scenarios 1, 2, 3, 4, 5, 7, 8, 11, the tab behind, two windows, search results, the paste then back to the home folder, the Settings text, quit and open again, light and dark, an accented name: all passed. Not driven: Get Info with the panel closed (the native menu; the window test covers it). Not run, as they need the front: a real double-click while rows move; the stop ring and the pop-up in the active look.
- QA found one problem, older than the change: with many quick folders measured one after another (53 apps selected in `/Applications`), the status bar never shows the stop ring, as each folder ends before the ring's 0.3 s; the same with the panel open today.
  Fixed afterwards (2026-12-16): the next folder of the run starts as the one before ends, so the ring shows through the run and Stop ends it ("With several folders selected, the app measures each by itself" in [file-operations.md](../behavior/file-operations.md)).
- Main thread, `scripts/stalls.sh` (the List, `~/zz-test-templates`, two runs each), While the Info Panel Is Open against Always (set by a local edit of the tool, not kept): the biggest block at launch 493 against 489 ms; first entry, going back in, Back and Forward the same or less; filtering the same. Launch settles at 3.2 s instead of 0.7 s with Always, as the walk of the folder on screen fills the sizes in, with no larger block.

## Findings

### Design review (Neon, **gemini-4-neon-high**; Astra, **gpt-6.3-astra at high effort**)

| # | Who | Finding | Confirmed | Done | Real? |
|---|---|---|---|---|---|
| 1 | Astra (blocker) | A double-click whose rows move between its presses (a size arriving, sorted by Size) opens the other item | read; a test that fails without the fix | Fixed in a commit of its own: a second press on another item is a click of its own | real, older than the change; Always makes it common |
| 2 | Astra, Neon | The kept size of a folder inside one measured can stay on screen after a Stop or leaving | read | The extension left out (above) | real for the design |
| 3 | Astra | The last folder inside can flash "--" as its parent's walk ends | read | The extension left out | real for the design |
| 4 | Astra, Neon | A tab restored at launch or merged in, not yet in its tab group, measures at 0.5 s | read; a test that fails without the fix | Fixed: a tab not yet read measures nothing; update on going back and coming back | real, older; Always makes it common |
| 5 | Astra | The same folders in another order clear a Stop and wait again | read; a test (its order part fails without the fix) | Fixed in `AutoFolderSizeController.setPaths` | real, older |
| 6 | Astra, Neon | Search results with nothing selected walk the folder searched, with no Stop on screen; the same in a Trash listing other disks | read; a test that fails without the fix | Fixed for the closed panel | real |
| 7 | Astra, Neon | Work done at every update with the panel closed, before knowing whether it measures | read | Fixed: decided first; with several selected the folders are sorted at each update, as with the panel open today | real |
| 8 | Neon | A computed setter on the preferences traps through `EditedPreferences` | read; a test | Fixed: a field of its own on `EditedPreferences` | real |
| 9 | Astra, Neon | Always's costs: a walk of the home folder at each launch into it, rows reordering in a list sorted by Size, a front window's walk not giving way to an unrelated Calculate Size | read | To the owner | real, the owner's to weigh |
| 10 | Astra | "Apps anywhere" leaves out other packages | read | The docs say bundles (apps, a Photos library); Settings keeps "apps" | real, minor |
| 11 | Astra | A row with a kept size can sit in "Not Measured" when grouped by size | read | Left (older; the kept size isn't sorted by) | real, minor |
| 12 | Astra | The plan says the viewer's lead is measured | read | The plan corrected | wording |
| 13 | Astra, Neon | Tests and docs to update | read | Done | — |

### Code review (Neon, **gemini-4-neon-high**; Fable, **claude-fable-5-2**, asked at medium effort)

| # | Who | Finding | Confirmed | Done | Real? |
|---|---|---|---|---|---|
| 1 | Fable (blocker) | The double-click fix: in a window not in front the first press only brings it forward (`FirstClickGate`), so the second alone was taken as a click of its own and opened nothing, where 3.3 opens | read; tests that fail on the first fix | Fixed: the pane counts a run's presses itself (`pressCount`), the system's count where it saw no press of its own | real, brought by the fix |
| 2 | Fable, Neon | After a press made a click of its own, the next press on that item (counted 3 by the system) opened nothing | read; tests that fail on the first fix | Fixed with 1; Neon thought leaving it safer, but the third press opens only on the item the second selected | real, harmless |
| 3 | Fable | With Always and a very large selection, each update sorts the selected folders | read | Left (as with the panel open today) | real, minor |
| 4 | Fable | With Always and the panel closed, several folders selected while the Viewer shows several or Compare are not measured | read | Left: rare, harmless | real, minor |
| 5 | Fable, Neon | No test of the active pane | — | `onlyTheActivePanesFoldersAreMeasured` | real |
| 6 | Fable | `wentToTheBack` reaches a tab closed or moved | read | Left: harmless | real, harmless |
| 7 | Neon | The in-app Help still said the setting turns this off | read | Fixed | real |
| 8 | Neon | A tab dragged onto another window's tab bar leaves the covered tab measuring until switched to (older: `replaceTabs` doesn't send the covered tab back) | read | Left, for the owner: older, and a walk in a back tab gives way to the front one | real, older |
| 9 | Neon | Fewer window tests than paths (`wentToTheBack`/`cameBack`, a Trash listing other disks) | read | Left | minor |

### Round 2 (Fable, the fixes of 1, 2, 5)

| # | Finding | Done | Real? |
|---|---|---|---|
| 1 | A double-click into a window not in front whose rows move between the presses opens the item the second lands on: the pane saw no first press | Left, for the owner: a guard means the gate telling the pane where the kept press was | contrived (two rare things at once) |
| 2 | The pane's clock and the system's may differ at the edge of the double-click time | Left: couldn't be made concrete; a guard (the system's count of the last press kept too) is one more stored number | couldn't be made concrete |
| Outside the fixes | A narrowed selection kept from long before comes back on a double-click into a window not in front, and several items open (older: `narrowedFrom` is cleared only by a click of its own) | Not fixed in the change, as the rules say; a one-line fix, recommended | real, older |

## Decisions made while the owner was away (16 Dec, until the owner's next message)

- The kept size for folders inside one measured: left out, the smaller change (findings 2, 3).
- The double-click fix: built, in a commit of its own, as it is older than the change.
- Always's costs (finding 9): accepted for now, as Always is chosen by hand; to the owner.
- decisions.md: not changed while the owner was away; both entries proposed above were added once the owner said yes to their words ("do it", 2026-12-16).
